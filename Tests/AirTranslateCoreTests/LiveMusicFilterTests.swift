import AVFoundation
import Testing
@testable import AirTranslate

struct LiveMusicFilterTests {
    @Test func musicAndSingingRequireHighConfidenceAndNoSpeech() {
        #expect(LiveMusicClassification.isMusicOnly([("music", 0.9), ("speech", 0.02)]))
        #expect(LiveMusicClassification.isMusicOnly([("singing", 0.92)]))
        #expect(!LiveMusicClassification.isMusicOnly([("music", 0.96), ("speech", 0.21)]))
        #expect(!LiveMusicClassification.isMusicOnly([("singing", 0.96), ("conversation", 0.12)]))
        #expect(!LiveMusicClassification.isMusicOnly([("music", 0.71), ("speech", 0.01)]))
        #expect(!LiveMusicClassification.isMusicOnly([("wind", 0.93)]))
    }

    @Test func agreeingWindowsMutePureMusicAndPreserveUncertainBoundaries() {
        let confirmed = [
            LiveMusicClassification.Window(frames: 0..<100, musicOnly: true),
            .init(frames: 50..<150, musicOnly: true),
            .init(frames: 100..<200, musicOnly: false),
        ]
        #expect(LiveMusicClassification.shouldMute(0..<20, windows: confirmed))
        #expect(LiveMusicClassification.shouldMute(60..<80, windows: confirmed))
        #expect(!LiveMusicClassification.shouldMute(95..<105, windows: confirmed))
        #expect(!LiveMusicClassification.shouldMute(150..<180, windows: confirmed))
        #expect(!LiveMusicClassification.shouldMute(0..<20, windows: Array(confirmed.prefix(1))))

        let mixed = [
            LiveMusicClassification.Window(frames: 0..<100, musicOnly: true),
            .init(frames: 50..<150, musicOnly: false),
            .init(frames: 100..<200, musicOnly: true),
        ]
        #expect(!LiveMusicClassification.shouldMute(51..<75, windows: mixed))
        #expect(!LiveMusicClassification.shouldMute(0..<20, windows: mixed))
    }

    @Test func silencePreservesStereoFormatAndTimingWithoutChangingInput() throws {
        let source = try makeSample(start: 320)
        let silence = try #require(LiveMusicFilter.silence(replacing: source))
        #expect(CMSampleBufferGetFormatDescription(silence) == CMSampleBufferGetFormatDescription(source))
        #expect(CMSampleBufferGetNumSamples(silence) == CMSampleBufferGetNumSamples(source))
        #expect(CMSampleBufferGetPresentationTimeStamp(silence) == CMSampleBufferGetPresentationTimeStamp(source))
        #expect(CMSampleBufferGetDuration(silence) == CMSampleBufferGetDuration(source))
        #expect(try firstSample(in: silence) == [0, 0])
        #expect(try firstSample(in: source) == [0.5, -0.25])
    }

    @Test func finishingReturnsUndecidedSamplesOnceAndCanStartASecondStream() throws {
        let filter = LiveMusicFilter()
        let first = try makeSample(start: 0)
        let second = try makeSample(start: 32)
        let output = filter.append(first) + filter.append(second) + filter.finish()
        #expect(output.count == 2)
        #expect(output.first === first)
        #expect(output.last === second)
        #expect(filter.finish().isEmpty)

        let resumed = filter.append(second) + filter.finish()
        #expect(resumed.count == 1)
        #expect(resumed.first === second)
    }

    private func makeSample(start: Int64) throws -> CMSampleBuffer {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000,
                                                channels: 2, interleaved: false))
        let pcm = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32))
        pcm.frameLength = 32
        let samples = try #require(pcm.floatChannelData)
        samples[0].initialize(repeating: 0.5, count: 32)
        samples[1].initialize(repeating: -0.25, count: 32)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 16_000),
                                       presentationTimeStamp: CMTime(value: start, timescale: 16_000),
                                       decodeTimeStamp: .invalid)
        var created: CMSampleBuffer?
        #expect(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
                    makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription,
                    sampleCount: 32, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                    sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &created) == noErr)
        let sample = try #require(created)
        #expect(CMSampleBufferSetDataBufferFromAudioBufferList(sample, blockBufferAllocator: kCFAllocatorDefault,
                    blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: pcm.audioBufferList) == noErr)
        #expect(CMSampleBufferSetDataReady(sample) == noErr)
        return sample
    }

    private func firstSample(in sample: CMSampleBuffer) throws -> [Float] {
        let description = try #require(CMSampleBufferGetFormatDescription(sample))
        let stream = try #require(CMAudioFormatDescriptionGetStreamBasicDescription(description))
        let format = try #require(AVAudioFormat(streamDescription: stream))
        let pcm = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32))
        pcm.frameLength = 32
        #expect(CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: 32,
                    into: pcm.mutableAudioBufferList) == noErr)
        let data = try #require(pcm.floatChannelData)
        return [data[0][0], data[1][0]]
    }
}
