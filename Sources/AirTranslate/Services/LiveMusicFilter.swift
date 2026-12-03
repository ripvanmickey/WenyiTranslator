import AVFoundation
import SoundAnalysis

enum LiveMusicClassification {
    struct Window {
        let frames: Range<Int64>
        let musicOnly: Bool
    }

    static let speechLabels: Set<String> = [
        "speech", "conversation", "narration", "whispering", "shout",
        "male_speech", "female_speech", "child_speech",
    ]

    static let musicLabels: Set<String> = ["music", "singing", "choir_singing", "humming"]

    static func isMusicOnly(_ scores: [(label: String, confidence: Double)]) -> Bool {
        let music = scores.lazy.filter { musicLabels.contains($0.label) }.map(\.confidence).max() ?? 0
        let speech = scores.lazy.filter { speechLabels.contains($0.label) }.map(\.confidence).max() ?? 0
        return music >= 0.8 && speech < 0.1
    }

    static func shouldMute(_ frames: Range<Int64>, windows: [Window]) -> Bool {
        // Later windows can overlap the same sample and detect speech that an earlier window missed.
        guard !frames.isEmpty, let latest = windows.last, latest.frames.lowerBound >= frames.upperBound else {
            return false
        }
        let overlapping = windows.filter { $0.frames.overlaps(frames) }
        guard !overlapping.isEmpty, overlapping.allSatisfy(\.musicOnly) else { return false }

        return zip(windows, windows.dropFirst()).contains { previous, next in
            previous.musicOnly && next.musicOnly && previous.frames.overlaps(next.frames)
                && previous.frames.lowerBound <= frames.lowerBound && next.frames.upperBound >= frames.upperBound
        }
    }
}

/// The capture pipeline serializes append and finish. Only inference runs on the worker queue.
final class LiveMusicFilter {
    private static let lookahead: TimeInterval = 1.8
    private static let maximumPendingBuffers = 512

    private struct Sample {
        let buffer: CMSampleBuffer
        let frames: Range<Int64>
    }

    private final class Stream {
        let format: CMFormatDescription
        let lookaheadFrames: Int64
        let worker: SoundWorker
        var nextFrame: Int64 = 0
        var pending: [Sample] = []

        init(format: CMFormatDescription, sampleRate: Double) {
            self.format = format
            lookaheadFrames = Int64((sampleRate * LiveMusicFilter.lookahead).rounded(.up))
            worker = SoundWorker(sampleRate: sampleRate, frameLimit: lookaheadFrames)
        }
    }

    private var stream: Stream?

    func append(_ buffer: CMSampleBuffer) -> [CMSampleBuffer] {
        let frameCount = CMSampleBufferGetNumSamples(buffer)
        guard frameCount > 0, frameCount <= Int(Int32.max),
              let format = CMSampleBufferGetFormatDescription(buffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              description.mFormatID == kAudioFormatLinearPCM,
              description.mSampleRate.isFinite, (1...768_000).contains(description.mSampleRate) else {
            return finish() + [buffer]
        }

        var ready: [CMSampleBuffer] = []
        if stream?.format != format {
            ready = finish()
            stream = Stream(format: format, sampleRate: description.mSampleRate)
        }
        guard let stream else { return ready + [buffer] }
        guard stream.pending.count < Self.maximumPendingBuffers else {
            return ready + finish() + [buffer]
        }
        let start = stream.nextFrame
        let end = start + Int64(frameCount)
        let lookahead = stream.lookaheadFrames
        let evidence = stream.worker.submit(buffer, at: start, frameCount: Int64(frameCount))
        guard let evidence else {
            // Preserve audio order when the classifier cannot keep up or cannot analyze this format.
            ready.append(contentsOf: stream.pending.map(\.buffer))
            stream.pending.removeAll(keepingCapacity: true)
            ready.append(buffer)
            return ready
        }

        stream.nextFrame = end
        stream.pending.append(.init(buffer: buffer, frames: start..<end))
        let due = stream.pending.prefix { $0.frames.upperBound <= end - lookahead }
        ready.append(contentsOf: due.map { Self.filtered($0, windows: evidence) })
        stream.pending.removeFirst(due.count)
        return ready
    }

    func finish() -> [CMSampleBuffer] {
        let previous = stream
        stream = nil
        guard let previous else { return [] }
        let evidence = previous.worker.evidence()
        return previous.pending.map { Self.filtered($0, windows: evidence) }
    }

    private static func filtered(_ sample: Sample, windows: [LiveMusicClassification.Window]) -> CMSampleBuffer {
        guard LiveMusicClassification.shouldMute(sample.frames, windows: windows) else { return sample.buffer }
        return silence(replacing: sample.buffer) ?? sample.buffer
    }

    static func silence(replacing original: CMSampleBuffer) -> CMSampleBuffer? {
        let frames = CMSampleBufferGetNumSamples(original)
        guard frames > 0, frames <= Int(Int32.max),
              let description = CMSampleBufferGetFormatDescription(original),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              let format = AVAudioFormat(streamDescription: streamDescription),
              let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            return nil
        }
        silence.frameLength = AVAudioFrameCount(frames)
        for buffer in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) {
            guard let data = buffer.mData else { return nil }
            memset(data, 0, Int(buffer.mDataByteSize))
        }

        var timingCount: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(original, entryCount: 0, arrayToFill: nil,
                                                    entriesNeededOut: &timingCount) == noErr else { return nil }
        var timings = [CMSampleTimingInfo](repeating: .invalid, count: timingCount)
        guard CMSampleBufferGetSampleTimingInfoArray(original, entryCount: timingCount, arrayToFill: &timings,
                                                    entriesNeededOut: nil) == noErr else { return nil }
        var replacement: CMSampleBuffer?
        guard CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
                                   makeDataReadyCallback: nil, refcon: nil, formatDescription: description,
                                   sampleCount: frames, sampleTimingEntryCount: timingCount, sampleTimingArray: &timings,
                                   sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &replacement) == noErr,
              let replacement,
              CMSampleBufferSetDataBufferFromAudioBufferList(replacement, blockBufferAllocator: kCFAllocatorDefault,
                  blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: silence.audioBufferList) == noErr,
              CMSampleBufferSetDataReady(replacement) == noErr else { return nil }
        return replacement
    }
}

private final class SoundWorker: NSObject, SNResultsObserving, @unchecked Sendable {
    private struct AudioSample: @unchecked Sendable {
        let buffer: CMSampleBuffer
    }

    private let queue = DispatchQueue(label: "dev.appcaster.Wenyi.LiveMusicAnalysis", qos: .userInitiated)
    private let lock = NSLock()
    private let frameLimit: Int64
    private let sampleRate: Double
    private var failed = false
    private var inFlightFrames: Int64 = 0
    private var inFlightSamples = 0
    private var windows: [LiveMusicClassification.Window] = []
    // Accessed only on queue. The analyzer holds its observer weakly.
    private var analyzer: SNAudioStreamAnalyzer?

    init(sampleRate: Double, frameLimit: Int64) {
        self.sampleRate = sampleRate
        self.frameLimit = frameLimit
    }

    func submit(_ buffer: CMSampleBuffer, at position: Int64, frameCount: Int64) -> [LiveMusicClassification.Window]? {
        let evidence: [LiveMusicClassification.Window]? = lock.withLock {
            guard !failed else { return nil }
            guard inFlightFrames + frameCount <= frameLimit, inFlightSamples < 512 else {
                failed = true
                return nil
            }
            inFlightFrames += frameCount
            inFlightSamples += 1
            return windows
        }
        guard let evidence else { return nil }
        let sample = AudioSample(buffer: buffer)
        queue.async { [weak self] in
            guard let self else { return }
            defer {
                self.lock.withLock {
                    self.inFlightFrames -= frameCount
                    self.inFlightSamples -= 1
                }
            }
            guard !self.lock.withLock({ self.failed }) else { return }
            do {
                guard let mono = Self.copyMono(sample.buffer) else {
                    self.markFailed()
                    return
                }
                if self.analyzer == nil {
                    let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
                    guard request.knownClassifications.contains("speech"),
                          request.knownClassifications.contains(where: LiveMusicClassification.musicLabels.contains) else {
                        self.markFailed()
                        return
                    }
                    request.windowDuration = CMTime(seconds: 1, preferredTimescale: 1_000)
                    request.overlapFactor = 0.5
                    let analyzer = SNAudioStreamAnalyzer(format: mono.format)
                    try analyzer.add(request, withObserver: self)
                    self.analyzer = analyzer
                }
                self.analyzer?.analyze(mono, atAudioFramePosition: position)
            } catch {
                self.markFailed()
            }
        }
        return evidence
    }

    func evidence() -> [LiveMusicClassification.Window] {
        lock.withLock { failed ? [] : windows }
    }

    func request(_ request: any SNRequest, didProduce result: any SNResult) {
        guard let classification = result as? SNClassificationResult else { return }
        let start = classification.timeRange.start.seconds * sampleRate
        let end = classification.timeRange.end.seconds * sampleRate
        guard start.isFinite, end.isFinite, start >= 0, start < end, end < Double(Int64.max) else { return }
        let frames = Int64(start.rounded())..<Int64(end.rounded())
        let scores = classification.classifications.map { (label: $0.identifier, confidence: $0.confidence) }
        let window = LiveMusicClassification.Window(frames: frames, musicOnly: LiveMusicClassification.isMusicOnly(scores))
        lock.withLock {
            guard !failed, !frames.isEmpty,
                  windows.last.map({ $0.frames.lowerBound < frames.lowerBound }) ?? true else { return }
            windows.append(window)
            if windows.count > 16 { windows.removeFirst(windows.count - 16) }
        }
    }

    func request(_ request: any SNRequest, didFailWithError error: any Error) {
        markFailed()
    }

    private func markFailed() {
        lock.withLock { failed = true }
    }

    private static func copyMono(_ sample: CMSampleBuffer) -> AVAudioPCMBuffer? {
        let count = CMSampleBufferGetNumSamples(sample)
        guard let description = CMSampleBufferGetFormatDescription(sample),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              let format = AVAudioFormat(streamDescription: streamDescription),
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let monoFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate,
                                             channels: 1, interleaved: false),
              let mono = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: AVAudioFrameCount(count)),
              let output = mono.floatChannelData?[0] else { return nil }
        input.frameLength = AVAudioFrameCount(count)
        mono.frameLength = AVAudioFrameCount(count)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count),
                                                          into: input.mutableAudioBufferList) == noErr else { return nil }

        // Sound Analysis normally reads the first channel only. Mix the channels so speech
        // on the other channel can protect a segment that also contains music.
        let channels = Int(format.channelCount)
        guard channels > 0 else { return nil }
        output.initialize(repeating: 0, count: count)
        for channel in 0..<channels {
            let inputChannel = format.isInterleaved ? 0 : channel
            let offset = format.isInterleaved ? channel : 0
            if let samples = input.floatChannelData?[inputChannel] {
                for frame in 0..<count { output[frame] += samples[frame * input.stride + offset] }
            } else if let samples = input.int16ChannelData?[inputChannel] {
                for frame in 0..<count {
                    output[frame] += Float(samples[frame * input.stride + offset]) / 32_768
                }
            } else if let samples = input.int32ChannelData?[inputChannel] {
                for frame in 0..<count {
                    output[frame] += Float(samples[frame * input.stride + offset]) / 2_147_483_648
                }
            } else {
                return nil
            }
        }
        if channels > 1 {
            for frame in 0..<count { output[frame] /= Float(channels) }
        }
        return mono
    }
}
