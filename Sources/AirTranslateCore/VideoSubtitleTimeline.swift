import Foundation
import NaturalLanguage

public struct YouTubeVideoReference: Equatable, Sendable {
    public let id: String
    public var url: URL { URL(string: "https://www.youtube.com/watch?v=\(id)")! }

    public init(_ text: String) throws {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, let host = parts.host?.lowercased() else { throw VideoSubtitleError.invalidVideo }
        let path = parts.path.split(separator: "/").map(String.init)
        let candidate: String?
        if ["youtu.be", "www.youtu.be"].contains(host) {
            candidate = path.count == 1 ? path.first : nil
        } else if ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(host) {
            if parts.path == "/watch" {
                candidate = parts.queryItems?.first(where: { $0.name == "v" })?.value
            } else if path.count == 2, ["shorts", "live", "embed"].contains(path[0]) {
                candidate = path[1]
            } else { candidate = nil }
        } else { candidate = nil }
        guard let candidate, candidate.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else {
            throw VideoSubtitleError.invalidVideo
        }
        id = candidate
    }
}

public enum VideoSubtitleError: Error, Sendable {
    case invalidVideo, invalidSubtitles, noSubtitles, invalidPlayback, invalidAudio
}

public struct VideoSubtitleCue: Codable, Identifiable, Equatable, Sendable {
    public let id: Int
    public var start: Double
    public var end: Double
    public var source: String
    public var translation: String
    public init(id: Int, start: Double, end: Double, source: String, translation: String = "") {
        self.id = id; self.start = start; self.end = end
        self.source = source; self.translation = translation
    }
}

public struct VideoSubtitleDocument: Codable, Sendable {
    public var videoID: String
    public var title: String
    public var sourceLanguage: String
    public var targetLanguage: String
    public var provider: String
    public var input: String
    public var cues: [VideoSubtitleCue]
    public var completed: Bool
    public var audioProgress: VideoAudioPreparationProgress?
    public var reviewProgress: VideoSubtitleReviewProgress?
    public var updatedAt: Date
    public init(videoID: String, title: String, sourceLanguage: String, targetLanguage: String,
                provider: String, input: String, cues: [VideoSubtitleCue], completed: Bool = false,
                audioProgress: VideoAudioPreparationProgress? = nil, reviewProgress: VideoSubtitleReviewProgress? = nil) {
        self.videoID = videoID; self.title = title; self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage; self.provider = provider; self.input = input
        self.cues = cues; self.completed = completed; self.audioProgress = audioProgress
        self.reviewProgress = reviewProgress; updatedAt = Date()
    }
}

public enum VideoSubtitleTimeline {
    /// Display is driven by media time. Seeking backwards or forwards requires no state reset.
    public static func activeCue(in cues: [VideoSubtitleCue], at time: Double) -> VideoSubtitleCue? {
        guard let cue = mostRecentCue(in: cues, at: time) else { return nil }
        return time < cue.end ? cue : nil
    }

    /// Display the same short cues and timing used for SRT export.
    public static func floatingText(for cue: VideoSubtitleCue, at time: Double,
                                    showsSource: Bool = true, showsTranslation: Bool = true)
        -> (source: String, translation: String) {
        let parts = playbackParts(for: cue, showsSource: showsSource, showsTranslation: showsTranslation)
        let current = parts.first { time < $0.end } ?? parts[parts.count - 1]
        return (current.source, current.translation)
    }

    private struct CaptionBoundary {
        let end: String.Index
        let fraction: Double
        let endsSentence: Bool
    }

    private struct CaptionCut {
        let source: CaptionBoundary?
        let translation: CaptionBoundary?

        var fraction: Double { source?.fraction ?? translation?.fraction ?? 0 }

        func distance(from target: Double) -> Double {
            max(abs((source?.fraction ?? target) - target), abs((translation?.fraction ?? target) - target))
        }
    }

    private static func playbackParts(for cue: VideoSubtitleCue, showsSource: Bool = true,
                                      showsTranslation: Bool = true) -> [VideoSubtitleCue] {
        var visible = cue
        if !showsSource { visible.source = "" }
        if !showsTranslation { visible.translation = "" }
        let source = visible.source.trimmingCharacters(in: .whitespacesAndNewlines)
        let translation = visible.translation.trimmingCharacters(in: .whitespacesAndNewlines)
        let duration = cue.end - cue.start
        guard duration.isFinite, duration >= 2, max(captionWidth(source), captionWidth(translation)) > 60 else { return [visible] }

        let sourceBoundaries = source.isEmpty ? nil : captionBoundaries(in: source)
        let translationBoundaries = translation.isEmpty ? nil : captionBoundaries(in: translation)
        // Try thirds first and keep at least a second for each part. Keep the cue intact if
        // either visible language lacks a safe cut, even when the result is longer.
        for count in [3, 2] where duration >= Double(count) {
            let sentenceCuts = alignedCuts(source: sourceBoundaries?.filter(\.endsSentence),
                                           translation: translationBoundaries?.filter(\.endsSentence), count: count)
            guard let cuts = sentenceCuts ?? alignedCuts(source: sourceBoundaries, translation: translationBoundaries, count: count)
            else { continue }

            let sourceParts = captionParts(source, at: cuts.map { $0.source })
            let translationParts = captionParts(translation, at: cuts.map { $0.translation })
            var times = [cue.start]
            for (index, cut) in cuts.enumerated() {
                let earliest = times[times.count - 1] + 1
                let latest = cue.end - Double(count - index - 1)
                times.append(min(latest, max(earliest, cue.start + duration * cut.fraction)))
            }
            times.append(cue.end)
            return (0..<count).map { index in
                VideoSubtitleCue(id: cue.id, start: times[index], end: times[index + 1],
                                 source: sourceParts[index], translation: translationParts[index])
            }
        }
        return [visible]
    }

    private static func captionWidth(_ text: String) -> Int {
        text.reduce(0) { width, character in width + (character.isASCII ? 1 : 2) }
    }

    private static let pairedPunctuation: [Character: Character] = [
        "(": ")", "[": "]", "{": "}", "（": "）", "【": "】", "《": "》", "〈": "〉", "「": "」", "『": "』",
        "\"": "\"", "“": "”", "‘": "’", "„": "“", "«": "»"
    ]
    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "st", "jr", "sr", "vs", "no", "fig", "etc", "inc", "ltd", "approx"
    ]

    private static func captionBoundaries(in text: String) -> [CaptionBoundary] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let sentenceEnds = Set(tokenizer.tokens(for: text.startIndex..<text.endIndex).compactMap {
            text[$0].lastIndex(where: { !$0.isWhitespace })
        })
        let totalWidth = Double(captionWidth(text))
        var width = 0
        var closingMarks: [Character] = []
        var boundaries: [CaptionBoundary] = []
        for index in text.indices {
            let character = text[index]
            width += character.isASCII ? 1 : 2
            if character == closingMarks.last {
                closingMarks.removeLast()
                continue
            }
            if let closing = pairedPunctuation[character] {
                closingMarks.append(closing)
                continue
            }
            guard closingMarks.isEmpty else { continue }
            let end = text.index(after: index)
            guard end < text.endIndex else { continue }
            // Tokenizer can treat line wrapping or abbreviations as sentence ends.
            let endsSentence = sentenceEnds.contains(index) && ".!?。！？".contains(character)
                && (character != "." || isFullStop(in: text, at: index))
            guard endsSentence || isClauseBoundary(in: text, at: index, after: end) else { continue }
            boundaries.append(.init(end: end, fraction: Double(width) / totalWidth, endsSentence: endsSentence))
        }
        return boundaries
    }

    private static func isFullStop(in text: String, at index: String.Index) -> Bool {
        let next = text.index(after: index)
        guard next == text.endIndex || text[next].isWhitespace, text[..<index].last != "." else { return false }
        let precedingWord = String(text[..<index].reversed().prefix(while: \.isLetter).reversed()).lowercased()
        return !(precedingWord.count == 1 && precedingWord.first?.isASCII == true) && !abbreviations.contains(precedingWord)
    }

    private static func isClauseBoundary(in text: String, at index: String.Index, after end: String.Index) -> Bool {
        if ";；".contains(text[index]) { return true }
        guard "，、,".contains(text[index]) else { return false }
        let left = text[..<index]
        let right = text[end...].drop(while: \.isWhitespace)
        // Ordinary commas may be list separators or wrap an insertion inside a sentence.
        return ["ですが", "ますが", "でしたが", "ましたが", "けれども", "けれど", "けど", "ので", "のに", "ていて", "ており"]
            .contains(where: left.hasSuffix)
            || ["但是", "不过", "不過", "所以", "因此", "然后", "然後", "而且", "然而", "同时", "同時", "接下来", "接下來"]
            .contains(where: right.hasPrefix)
    }

    private static func alignedCuts(source: [CaptionBoundary]?, translation: [CaptionBoundary]?, count: Int) -> [CaptionCut]? {
        let ordinalPairs: [CaptionCut]?
        if let source, let translation, source.count == translation.count {
            ordinalPairs = zip(source, translation).map { CaptionCut(source: $0, translation: $1) }
        } else {
            ordinalPairs = nil
        }
        let tolerance = 0.36 / Double(count)
        var cuts: [CaptionCut] = []
        for slot in 1..<count {
            let target = Double(slot) / Double(count)
            let cut: CaptionCut
            if let ordinalPairs {
                guard let closest = ordinalPairs.min(by: { $0.distance(from: target) < $1.distance(from: target) }) else { return nil }
                cut = closest
            } else {
                func nearest(_ candidates: [CaptionBoundary]?) -> CaptionBoundary? {
                    candidates?.min(by: { abs($0.fraction - target) < abs($1.fraction - target) })
                }
                let sourceCut = nearest(source), translationCut = nearest(translation)
                guard (source == nil || sourceCut != nil), (translation == nil || translationCut != nil) else { return nil }
                if let sourceCut, let translationCut, abs(sourceCut.fraction - translationCut.fraction) > tolerance { return nil }
                cut = CaptionCut(source: sourceCut, translation: translationCut)
            }
            guard cut.distance(from: target) <= tolerance else { return nil }
            cuts.append(cut)
        }
        return cuts
    }

    private static func captionParts(_ text: String, at cuts: [CaptionBoundary?]) -> [String] {
        guard !text.isEmpty else { return Array(repeating: "", count: cuts.count + 1) }
        let positions = [text.startIndex] + cuts.compactMap { $0?.end } + [text.endIndex]
        return zip(positions, positions.dropFirst()).map { text[$0..<$1].trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Main-window reading context remains visible in gaps; overlays use activeCue.
    public static func mostRecentCue(in cues: [VideoSubtitleCue], at time: Double) -> VideoSubtitleCue? {
        guard time.isFinite, time >= 0, !cues.isEmpty else { return nil }
        var low = 0, high = cues.count
        while low < high {
            let middle = (low + high) / 2
            if cues[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return nil }
        return cues[low - 1]
    }

    public static func parse(_ data: Data) throws -> [VideoSubtitleCue] {
        guard data.count <= 20_000_000, let raw = String(data: data, encoding: .utf8) else {
            throw VideoSubtitleError.invalidSubtitles
        }
        var cues: [VideoSubtitleCue] = []
        let wordTimingPattern = "<[0-9]{2}:[0-9]{2}:[0-9]{2}\\.[0-9]{3}>"
        let hasWordTiming = raw.range(of: wordTimingPattern, options: .regularExpression) != nil
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            let times = lines[index].components(separatedBy: "-->")
            index += 1
            guard times.count == 2, let start = timestamp(times[0]), let end = timestamp(times[1]),
                  end > start else { continue }
            var content: [String] = []
            while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                content.append(lines[index]); index += 1
            }
            let timedLines = content.filter { $0.range(of: wordTimingPattern, options: .regularExpression) != nil }
            if hasWordTiming && timedLines.isEmpty && end - start < 0.1 { continue }
            let text = clean((timedLines.isEmpty ? content : timedLines).joined(separator: "\n"))
            if !text.isEmpty { cues.append(.init(id: cues.count, start: start, end: end, source: text)) }
        }
        let result = normalized(cues)
        guard !result.isEmpty else { throw VideoSubtitleError.noSubtitles }
        return result
    }

    public static func normalized(_ values: [VideoSubtitleCue]) -> [VideoSubtitleCue] {
        let sorted = values.filter { $0.start.isFinite && $0.end.isFinite && $0.start >= 0 && $0.end > $0.start && !$0.source.isEmpty }
            .sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        var result: [VideoSubtitleCue] = []
        for cue in sorted {
            if let last = result.last, last.source == cue.source, cue.start <= last.end + 0.05 {
                result[result.count - 1].end = max(last.end, cue.end)
                continue
            }
            if let last = result.last, cue.start < last.end {
                if cue.start <= last.start { result.removeLast() }
                else { result[result.count - 1].end = cue.start }
            }
            result.append(.init(id: result.count, start: cue.start, end: cue.end, source: cue.source, translation: cue.translation))
        }
        return result
    }

    private static func timestamp(_ text: String) -> Double? {
        guard let token = text.trimmingCharacters(in: .whitespaces).split(separator: " ").first else { return nil }
        let pieces = token.replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard (2...3).contains(pieces.count) else { return nil }
        var value = 0.0
        for piece in pieces {
            guard let number = Double(piece), number.isFinite, number >= 0 else { return nil }
            value = value * 60 + number
        }
        return value
    }

    private static func clean(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func srt(_ cues: [VideoSubtitleCue], bilingual: Bool = true) -> String {
        var blocks: [String] = []
        blocks.reserveCapacity(cues.count)
        for cue in cues.lazy.flatMap({ playbackParts(for: $0, showsTranslation: bilingual) }) {
            guard cue.start >= 0,
                  let start = Int64(exactly: (cue.start * 1_000).rounded()),
                  let end = Int64(exactly: (cue.end * 1_000).rounded()), end > start else { continue }
            let text = srtText(cue.source + "\n" + cue.translation)
            guard !text.isEmpty else { continue }
            blocks.append("\(blocks.count + 1)\n\(srtTime(start)) --> \(srtTime(end))\n\(text)\n")
        }
        return blocks.joined(separator: "\n")
    }

    private static func srtText(_ text: String) -> String {
        // A blank line separates cues in SRT, even when a translator returns paragraphs.
        text.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: "\n")
    }

    private static func srtTime(_ ms: Int64) -> String {
        String(format: "%02lld:%02lld:%02lld,%03lld", ms / 3_600_000, ms / 60_000 % 60, ms / 1_000 % 60, ms % 1_000)
    }
}
