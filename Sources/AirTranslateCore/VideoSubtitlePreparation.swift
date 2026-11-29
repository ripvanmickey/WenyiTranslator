import Foundation

public struct VideoAudioRange: Codable, Equatable, Sendable {
    public let start: Double
    public let end: Double
    public init(start: Double, end: Double) { self.start = start; self.end = end }
}

/// A recognized word or token. Providers return clip-relative times; saved cues use video times.
public struct VideoSubtitleWord: Codable, Equatable, Sendable {
    public let text: String
    public let start: Double
    public let end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

public struct VideoAudioRecognition: Sendable {
    public let text: String
    public let words: [VideoSubtitleWord]

    public init(text: String, words: [VideoSubtitleWord] = []) {
        self.text = text
        self.words = words
    }

    func cue(id: Int, range: VideoAudioRange) -> VideoSubtitleCue? {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        let fallback = VideoSubtitleCue(id: id, start: range.start, end: range.end, source: source)
        let duration = range.end - range.start
        var aligned: [VideoSubtitleWord] = []
        for word in words where word.text.contains(where: { $0.isLetter || $0.isNumber || $0.isSymbol }) {
            guard word.start.isFinite, word.end.isFinite, word.start >= 0,
                  word.end >= word.start, word.end <= duration + 0.1 else { return fallback }
            let start = range.start + word.start
            let end = min(range.end, range.start + word.end)
            guard end >= start else { return fallback }
            if let last = aligned.last {
                // Nemo may emit several tokens in the same acoustic frame.
                if abs(last.start - start) < 0.001 {
                    aligned[aligned.count - 1] = .init(text: last.text + word.text,
                        start: last.start, end: max(last.end, end))
                    continue
                }
                guard start >= last.start, end >= last.end else { return fallback }
            }
            aligned.append(.init(text: word.text, start: start, end: end))
        }
        guard let first = aligned.first, let last = aligned.last, last.end > first.start,
              VideoSubtitleTimeline.timingLexical(aligned.map(\.text).joined()) == VideoSubtitleTimeline.timingLexical(source)
        else { return fallback }
        return .init(id: id, start: first.start, end: last.end, source: source, speechWords: aligned)
    }
}

/// A checkpoint covers audio requests, including ranges that returned no speech.
/// Nil on a document means the source was fully recognized by an older version.
public struct VideoAudioPreparationProgress: Codable, Sendable {
    public var ranges: [VideoAudioRange]
    public var nextRange: Int
    public var usedVoiceDetection: Bool?
    public var isRecognitionComplete: Bool { nextRange == ranges.count }
    public init(ranges: [VideoAudioRange], nextRange: Int = 0, usedVoiceDetection: Bool? = nil) {
        self.ranges = ranges; self.nextRange = nextRange; self.usedVoiceDetection = usedVoiceDetection
    }
}

public enum VideoSubtitleProgressivePipeline {
    /// Deliver and await each whole phrase before requesting the next one. The consumer
    /// can persist and translate it while the rest of the audio is still unrecognized.
    public static func run(
        ranges: [VideoAudioRange], from startIndex: Int,
        isolation: isolated (any Actor)? = #isolation,
        recognize: (Int, VideoAudioRange) async throws -> String,
        consume: (VideoSubtitleCue?, Int, Int) async throws -> Void
    ) async throws {
        try await runTimed(ranges: ranges, from: startIndex, isolation: isolation) { index, range in
            .init(text: try await recognize(index, range))
        } consume: { cue, done, total in
            try await consume(cue, done, total)
        }
    }

    public static func runTimed(
        ranges: [VideoAudioRange], from startIndex: Int,
        isolation: isolated (any Actor)? = #isolation,
        recognize: (Int, VideoAudioRange) async throws -> VideoAudioRecognition,
        consume: (VideoSubtitleCue?, Int, Int) async throws -> Void
    ) async throws {
        guard (0...ranges.count).contains(startIndex) else { throw VideoSubtitleError.invalidAudio }
        for index in startIndex..<ranges.count {
            try Task.checkCancellation()
            let range = ranges[index]
            let recognition = try await recognize(index, range)
            try Task.checkCancellation()
            try await consume(recognition.cue(id: index, range: range), index + 1, ranges.count)
        }
    }
}
