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

    private struct CaptionBoundary {
        let end: String.Index
        let endsSentence: Bool
    }

    /// Derive display and export timing without changing the saved recognition intervals.
    public static func playbackParts(for cue: VideoSubtitleCue) -> [VideoSubtitleCue] {
        let duration = cue.end - cue.start
        guard duration.isFinite, duration > 0 else { return [cue] }
        let source = playbackRanges(in: cue.source)
        let translation = playbackRanges(in: cue.translation)
        let fewer = min(source.count, translation.count)
        let more = max(source.count, translation.count)
        // Pair one sentence from each language when possible. Group at most two on the
        // longer side. When the boundaries differ substantially, allow single-language
        // parts instead of cutting a sentence or repeating it to fill an empty slot.
        let count = fewer == 0 ? more : max(fewer, (more + 1) / 2)
        guard count > 1, duration >= Double(count) / 1_000 else { return [cue] }
        let originals = groupedParts(cue.source, ranges: source, count: count)
        let translations = groupedParts(cue.translation, ranges: translation, count: count)
        let timingText = source.count >= count ? originals : translations
        let weights = timingText.map { Double(captionWidth($0)) }
        let total = weights.reduce(0, +)
        let minimum = max(0.001, min(0.65, duration / Double(count) / 2))
        var elapsedWeight = 0.0, start = cue.start
        return (0..<count).map { index in
            elapsedWeight += weights[index]
            let estimatedEnd = cue.start + duration * elapsedWeight / total
            let remaining = count - index - 1
            let end = remaining == 0 ? cue.end
                : min(cue.end - Double(remaining) * minimum, max(start + minimum, estimatedEnd))
            defer { start = end }
            return VideoSubtitleCue(id: cue.id, start: start, end: end,
                                    source: originals[index], translation: translations[index])
        }
    }

    private static func captionWidth(_ text: String) -> Int {
        text.reduce(0) { width, character in width + (character.isASCII ? 1 : 2) }
    }

    static func sentenceRanges(in text: String) -> [Range<String.Index>] {
        textRanges(in: text, boundaries: captionBoundaries(in: text).filter(\.endsSentence))
    }

    private static func playbackRanges(in text: String) -> [Range<String.Index>] {
        let boundaries = captionBoundaries(in: text)
        let sentences = textRanges(in: text, boundaries: boundaries.filter(\.endsSentence))
        var clauses = boundaries.lazy.filter { !$0.endsSentence }.makeIterator()
        var clause = clauses.next()
        return sentences.flatMap { sentence -> [Range<String.Index>] in
            var cuts: [CaptionBoundary] = []
            while let next = clause, next.end < sentence.upperBound {
                if next.end > sentence.lowerBound { cuts.append(next) }
                clause = clauses.next()
            }
            guard !cuts.isEmpty, captionWidth(String(text[sentence])) > 96 else { return [sentence] }
            return textRanges(in: text, within: sentence, boundaries: cuts)
        }
    }

    private static func textRanges(in text: String, within range: Range<String.Index>? = nil,
                                   boundaries: [CaptionBoundary]) -> [Range<String.Index>] {
        let range = range ?? text.startIndex..<text.endIndex
        let positions = [range.lowerBound] + boundaries.map(\.end) + [range.upperBound]
        return zip(positions, positions.dropFirst()).compactMap { start, end in
            let span = text[start..<end]
            guard let first = span.firstIndex(where: { !$0.isWhitespace }),
                  let last = span.lastIndex(where: { !$0.isWhitespace }) else { return nil }
            return first..<text.index(after: last)
        }
    }

    private static func groupedParts(_ text: String, ranges: [Range<String.Index>], count: Int) -> [String] {
        var start = 0
        return (1...count).map { slot in
            let end = (slot * ranges.count + count / 2) / count
            defer { start = end }
            guard start < end else { return "" }
            return String(text[ranges[start].lowerBound..<ranges[end - 1].upperBound])
        }
    }

    private static let pairedPunctuation: [Character: Character] = [
        "(": ")", "[": "]", "{": "}", "（": "）", "【": "】", "《": "》", "〈": "〉", "「": "」", "『": "』",
        "\"": "\"", "“": "”", "‘": "’", "„": "“", "«": "»"
    ]
    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "st", "jr", "sr", "vs", "no", "fig", "etc", "inc", "ltd", "approx"
    ]

    private static func captionBoundaries(in text: String) -> [CaptionBoundary] {
        let strongStops = "!?。！？؟۔।॥"
        let continuingStops = strongStops + ".…"
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let sentenceEnds = Set(tokenizer.tokens(for: text.startIndex..<text.endIndex).compactMap {
            text[$0].lastIndex(where: { !$0.isWhitespace })
        })
        var closingMarks: [Character] = []
        var boundaries: [CaptionBoundary] = []
        for index in text.indices {
            let character = text[index]
            let end = text.index(after: index)
            if character == closingMarks.last {
                // A curly apostrophe within a word is not the end of a quotation.
                if character == "’", index > text.startIndex, end < text.endIndex,
                   text[text.index(before: index)].isLetter, text[end].isLetter { continue }
                closingMarks.removeLast()
                continue
            }
            if let closing = pairedPunctuation[character] {
                closingMarks.append(closing)
                continue
            }
            guard closingMarks.isEmpty else { continue }
            guard end < text.endIndex else { continue }
            let endsSentence = (strongStops.contains(character) && !continuingStops.contains(text[end])
                && (!character.isASCII || !text[end].isASCII || text[end].isWhitespace || sentenceEnds.contains(index)))
                || (character == "." && sentenceEnds.contains(index) && isFullStop(in: text, at: index))
            guard endsSentence || isClauseBoundary(in: text, at: index, after: end) else { continue }
            boundaries.append(.init(end: end, endsSentence: endsSentence))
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
        for cue in cues.lazy.flatMap({ playbackParts(for: $0) }) {
            guard cue.start >= 0,
                  let start = Int64(exactly: (cue.start * 1_000).rounded()),
                  let end = Int64(exactly: (cue.end * 1_000).rounded()), end > start else { continue }
            let text = srtText(bilingual ? cue.source + "\n" + cue.translation : cue.source)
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
