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
    public var speechWords: [VideoSubtitleWord]?
    public init(id: Int, start: Double, end: Double, source: String, translation: String = "",
                speechWords: [VideoSubtitleWord]? = nil) {
        self.id = id; self.start = start; self.end = end
        self.source = source; self.translation = translation
        self.speechWords = speechWords
    }
}

public struct VideoSubtitleReviewTiming: Codable, Sendable {
    public let mode: VideoSubtitleReviewMode
    public let reviewerID: String?
    public let elapsedSeconds: Double

    public init(mode: VideoSubtitleReviewMode, reviewerID: String?, elapsedSeconds: Double) {
        self.mode = mode
        self.reviewerID = reviewerID
        self.elapsedSeconds = elapsedSeconds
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
    public var videoContext: VideoTranscriptionContext?
    public var completed: Bool
    public var audioProgress: VideoAudioPreparationProgress?
    public var reviewProgress: VideoSubtitleReviewProgress?
    public var reviewTiming: VideoSubtitleReviewTiming?
    public var updatedAt: Date
    public init(videoID: String, title: String, sourceLanguage: String, targetLanguage: String,
                provider: String, input: String, cues: [VideoSubtitleCue], videoContext: VideoTranscriptionContext? = nil,
                completed: Bool = false,
                audioProgress: VideoAudioPreparationProgress? = nil, reviewProgress: VideoSubtitleReviewProgress? = nil) {
        self.videoID = videoID; self.title = title; self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage; self.provider = provider; self.input = input
        self.cues = cues; self.videoContext = videoContext; self.completed = completed; self.audioProgress = audioProgress
        self.reviewProgress = reviewProgress; updatedAt = Date()
    }
}

public enum VideoSubtitleTimeline {
    /// Display is driven by media time. Seeking backwards or forwards requires no state reset.
    public static func activeCue(in cues: [VideoSubtitleCue], at time: Double) -> VideoSubtitleCue? {
        guard let cue = mostRecentCue(in: cues, at: time) else { return nil }
        return time < cue.end ? cue : nil
    }

    private enum BreakKind { case sentence, clause, comma }

    private struct CaptionBoundary {
        let end: String.Index
        let width: Int
        let kind: BreakKind
    }

    private struct CaptionCut {
        let end: String.Index
        let fraction: Double
        let cost: Double
        let isComma: Bool
    }

    private typealias CaptionText = (source: String, translation: String)
    private static let preferredCaptionWidth = 72

    /// Derive display and export timing without changing the saved recognition intervals.
    public static func playbackParts(for cue: VideoSubtitleCue) -> [VideoSubtitleCue] {
        let originalDuration = cue.end - cue.start
        guard originalDuration.isFinite, originalDuration > 0 else { return [cue] }
        let speech = speechEnvelope(for: cue)
        let alignment = speech.flatMap { speechAlignment(for: cue.source, words: $0) }
        let source = sentenceRanges(in: cue.source)
        let translation = sentenceRanges(in: cue.translation)
        let fewer = min(source.count, translation.count)
        let more = max(source.count, translation.count)
        // A translation may add sentence breaks where speech has none. Group its
        // sentences with the source before shortening them for display.
        let groupCount = fewer == 0 ? more : fewer
        guard groupCount > 0 else { return [cue] }
        let originals = groupedParts(cue.source, ranges: source, count: groupCount)
        let translations = groupedParts(cue.translation, ranges: translation, count: groupCount)
        // Shorten after pairing sentences, so a naturally shorter translation cannot
        // cause already identified clauses in a long source to be merged again.
        let phrases = zip(originals, translations).flatMap { source, translation in
            shorten((source, translation))
        }
        var sourceOffset = 0
        let pairedParts = phrases.flatMap { phrase in
            defer { sourceOffset += timingLexical(phrase.source).count }
            return captionBudgetParts(phrase, speechStarts: alignment?.starts, sourceOffset: sourceOffset)
        }
        // A particularly short clause can still leave one language stranded.
        // Rebalance within the original cue when the clause split cannot stay paired.
        let captions = if fewer > 0 && pairedParts.contains(where: { $0.source.isEmpty || $0.translation.isEmpty }) {
            captionBudgetParts((cue.source, cue.translation), speechStarts: alignment?.starts, sourceOffset: 0)
        } else {
            pairedParts
        }
        if let alignment, let anchored = anchoredParts(captions, cueID: cue.id, alignment: alignment) {
            return anchored
        }
        let firstStart = speech?.first?.start ?? cue.start
        let lastEnd = speech?.last?.end ?? cue.end
        let duration = lastEnd - firstStart
        let count = captions.count
        guard count > 0, duration >= Double(count) / 1_000 else {
            var whole = cue
            whole.start = firstStart
            whole.end = lastEnd
            return [whole]
        }
        if count == 1 {
            var whole = cue
            whole.start = firstStart
            whole.end = lastEnd
            return [whole]
        }
        let useSourceTiming = captions.allSatisfy { !$0.source.isEmpty }
        let weights = captions.map { Double(max(1, captionWidth(useSourceTiming ? $0.source : $0.translation))) }
        let total = weights.reduce(0, +)
        let minimum = max(0.001, min(0.65, duration / Double(count) / 2))
        var elapsedWeight = 0.0, start = firstStart
        return (0..<count).map { index in
            elapsedWeight += weights[index]
            let estimatedEnd = firstStart + duration * elapsedWeight / total
            let remaining = count - index - 1
            let end = remaining == 0 ? lastEnd
                : min(lastEnd - Double(remaining) * minimum, max(start + minimum, estimatedEnd))
            defer { start = end }
            return VideoSubtitleCue(id: cue.id, start: start, end: end,
                                    source: captions[index].source, translation: captions[index].translation)
        }
    }

    private static func isSpokenCharacter(_ character: Character) -> Bool {
        !character.isWhitespace && !character.isPunctuation
    }

    static func timingLexical(_ text: String) -> String {
        text.filter(isSpokenCharacter)
    }

    private static func speechEnvelope(for cue: VideoSubtitleCue) -> [VideoSubtitleWord]? {
        guard let words = cue.speechWords else { return nil }
        let spoken = words.filter { $0.text.contains(where: isSpokenCharacter) }
        guard let first = spoken.first, let last = spoken.last, last.end > first.start else { return nil }
        var lastStart = cue.start, lastEnd = cue.start
        for word in spoken {
            guard word.start.isFinite, word.end.isFinite, word.start >= lastStart,
                  word.end >= lastEnd, word.end >= word.start, word.end <= cue.end else { return nil }
            lastStart = word.start
            lastEnd = word.end
        }
        return spoken
    }

    private struct SpeechAlignment {
        var starts: [Int: Double] = [:]
        var ends: [Int: Double] = [:]
    }

    private static func speechAlignment(for source: String, words: [VideoSubtitleWord]) -> SpeechAlignment? {
        let sourceCharacters = Array(timingLexical(source))
        var alignment = SpeechAlignment()
        var offset = 0
        for word in words {
            let text = timingLexical(word.text)
            guard sourceCharacters[offset...].starts(with: text) else { return nil }
            alignment.starts[offset] = word.start
            offset += text.count
            alignment.ends[offset] = word.end
        }
        return offset == sourceCharacters.count ? alignment : nil
    }

    private static func anchoredParts(_ captions: [CaptionText], cueID: Int,
                                      alignment: SpeechAlignment) -> [VideoSubtitleCue]? {
        var parts: [VideoSubtitleCue] = []
        var offset = 0
        for caption in captions {
            let nextOffset = offset + timingLexical(caption.source).count
            guard nextOffset > offset, let start = alignment.starts[offset],
                  let spokenEnd = alignment.ends[nextOffset] else { return nil }
            let end = min(spokenEnd, alignment.starts[nextOffset] ?? spokenEnd)
            guard (end * 1_000).rounded() > (start * 1_000).rounded() else { return nil }
            parts.append(.init(id: cueID, start: start, end: end, source: caption.source, translation: caption.translation))
            offset = nextOffset
        }
        return parts.isEmpty ? nil : parts
    }

    private static func captionBudgetParts(_ caption: CaptionText, speechStarts: [Int: Double]?,
                                           sourceOffset: Int) -> [CaptionText] {
        let limit = chineseJapaneseLineLimit
        let source = Array(caption.source), translation = Array(caption.translation)
        guard source.count + translation.count > limit,
              containsChineseOrJapanese(caption.source) || containsChineseOrJapanese(caption.translation) else {
            return [caption]
        }
        let sourceCosts = readingBreakCosts(caption.source), translationCosts = readingBreakCosts(caption.translation)
        var lexicalOffsets = [sourceOffset]
        if speechStarts != nil {
            for character in source {
                lexicalOffsets.append(lexicalOffsets[lexicalOffsets.count - 1] + (isSpokenCharacter(character) ? 1 : 0))
            }
        }
        var parts: [CaptionText] = []
        var sourceStart = 0, translationStart = 0
        while true {
            let sourceLeft = source.count - sourceStart, translationLeft = translation.count - translationStart
            let remaining = sourceLeft + translationLeft
            guard remaining > limit else {
                parts.append((String(source[sourceStart...]), String(translation[translationStart...])))
                return parts
            }
            let screens = (remaining + limit - 1) / limit
            let target = (remaining + screens - 1) / screens
            let minimum = remaining - (screens - 1) * limit
            // Leave at least one character from each language for each remaining screen.
            let canPairEveryScreen = min(sourceLeft, translationLeft) >= screens
            let reserved = canPairEveryScreen ? screens - 1 : 0
            var best = (source: 0, translation: 0, anchored: false, cost: Double.infinity)
            for sourceCount in (canPairEveryScreen ? 1 : 0)...min(limit, sourceLeft - reserved) {
                let sourceEnd = sourceStart + sourceCount
                let anchored = speechStarts.map { starts in
                    lexicalOffsets[sourceEnd] > lexicalOffsets[sourceStart] && starts[lexicalOffsets[sourceEnd]] != nil
                        && sourceEnd < source.count
                } ?? true
                let sourceFraction = Double(sourceEnd) / Double(max(1, source.count))
                let translationMaximum = min(limit - sourceCount, translationLeft - reserved)
                let translationMinimum = canPairEveryScreen ? max(1, minimum - sourceCount) : 0
                guard translationMinimum <= translationMaximum else { continue }
                for translationCount in translationMinimum...translationMaximum {
                    let count = sourceCount + translationCount
                    guard count > 0 else { continue }
                    let translationEnd = translationStart + translationCount
                    let translationFraction = Double(translationEnd) / Double(max(1, translation.count))
                    let drift = source.isEmpty || translation.isEmpty ? 0 : abs(sourceFraction - translationFraction) * 18
                    let missingSide = sourceLeft > 0 && translationLeft > 0 && (sourceCount == 0 || translationCount == 0)
                    let cost = Double(sourceCosts[sourceEnd] + translationCosts[translationEnd] + abs(count - target)
                        + (count < minimum ? limit : 0) + (missingSide ? 18 : 0)) + drift
                    if (anchored && !best.anchored) || (anchored == best.anchored && cost < best.cost) {
                        best = (sourceCount, translationCount, anchored, cost)
                    }
                }
            }
            let sourceEnd = sourceStart + best.source, translationEnd = translationStart + best.translation
            parts.append((String(source[sourceStart..<sourceEnd]), String(translation[translationStart..<translationEnd])))
            sourceStart = sourceEnd
            translationStart = translationEnd
        }
    }

    private static func readingBreakCosts(_ text: String) -> [Int] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        let wordEnds = Set(tokenizer.tokens(for: text.startIndex..<text.endIndex).map(\.upperBound))
        return [0] + text.indices.map { index in
            let end = text.index(after: index)
            guard end < text.endIndex else { return 0 }
            let character = text[index], next = text[end]
            let insideASCIIWord = character.isASCII && next.isASCII
                && (character.isLetter || character.isNumber) && (next.isLetter || next.isNumber)
            if insideASCIIWord || openingLineMarks.contains(character) || closingLineMarks.contains(next) { return 24 }
            if lineBreakMarks.contains(character), !(character.isASCII && next.isNumber) { return 0 }
            return wordEnds.contains(end) || character.isWhitespace ? 4 : 10
        }
    }

    private static func containsChineseOrJapanese(_ text: String) -> Bool {
        text.range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil
    }

    private static func captionWidth(_ text: String) -> Int {
        text.reduce(0) { $0 + captionWidth(of: $1) }
    }

    private static func captionWidth(of character: Character) -> Int {
        character.isASCII ? 1 : 2
    }

    /// Insert reading breaks after cue timing and bilingual alignment have been determined.
    public static func wrapSubtitleLines(_ text: String) -> String {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { wrapChineseOrJapaneseLine(String($0)) }
            .joined(separator: "\n")
    }

    private static let chineseJapaneseLineLimit = 26
    private static let lineBreakMarks = Set("。！？；：，、!?;:,")
    private static let openingLineMarks = Set("（［｛【《「『〈〔“‘([{")
    private static let closingLineMarks = Set("。！？；：，、…％）］｝】》」』〉〕”’!?;:,.%)]}ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶー")

    private static func wrapChineseOrJapaneseLine(_ line: String) -> String {
        let limit = chineseJapaneseLineLimit
        // Count Swift characters so punctuation, spaces and small kana each consume one position.
        var remaining = line.count
        guard remaining > limit, containsChineseOrJapanese(line) else {
            return line
        }

        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = line
        let wordEnds = Set(tokenizer.tokens(for: line.startIndex..<line.endIndex).map(\.upperBound))
        var lines: [Substring] = []
        var start = line.startIndex
        while remaining > limit {
            let rows = (remaining + limit - 1) / limit
            let target = (remaining + rows - 1) / rows
            let minimum = remaining - (rows - 1) * limit
            var cursor = start
            var best: (end: String.Index, count: Int, cost: Int)?
            for count in 1...limit {
                let character = line[cursor]
                line.formIndex(after: &cursor)
                let next = line[cursor]
                let insideASCIIWord = character.isASCII && next.isASCII
                    && (character.isLetter || character.isNumber) && (next.isLetter || next.isNumber)
                guard !insideASCIIWord, !openingLineMarks.contains(character), !closingLineMarks.contains(next) else { continue }
                let afterPunctuation = lineBreakMarks.contains(character) && !(character.isASCII && next.isNumber)
                let atWordEnd = wordEnds.contains(cursor) || character.isWhitespace
                let boundaryCost = afterPunctuation ? 0 : (atWordEnd ? 3 : 8)
                // Balance the rows, favoring places that do not leave an unnecessary extra row.
                let cost = abs(count - target) + boundaryCost + (count < minimum ? limit : 0)
                if cost <= (best?.cost ?? Int.max) { best = (cursor, count, cost) }
            }
            let end = best?.end ?? cursor
            lines.append(line[start..<end])
            start = end
            remaining -= best?.count ?? limit
        }
        lines.append(line[start...])
        return lines.joined(separator: "\n")
    }

    static func sentenceRanges(in text: String) -> [Range<String.Index>] {
        let positions = [text.startIndex]
            + captionBoundaries(in: text).filter { $0.kind == .sentence }.map(\.end)
            + [text.endIndex]
        return zip(positions, positions.dropFirst()).compactMap { start, end in
            let span = text[start..<end]
            guard let first = span.firstIndex(where: { !$0.isWhitespace }),
                  let last = span.lastIndex(where: { !$0.isWhitespace }) else { return nil }
            return first..<text.index(after: last)
        }
    }

    private static func shorten(_ caption: CaptionText) -> [CaptionText] {
        var remaining = [caption]
        var parts: [CaptionText] = []
        while let next = remaining.popLast() {
            let sourceWidth = captionWidth(next.source)
            let translationWidth = captionWidth(next.translation)
            guard max(sourceWidth, translationWidth) > preferredCaptionWidth,
                  let cuts = clauseCuts(in: next, sourceWidth: sourceWidth, translationWidth: translationWidth) else {
                parts.append(next)
                continue
            }
            let (firstSource, restSource) = split(next.source, at: cuts.source)
            let (firstTranslation, restTranslation) = split(next.translation, at: cuts.translation)
            remaining.append((restSource, restTranslation))
            remaining.append((firstSource, firstTranslation))
        }
        return parts
    }

    private static func clauseCuts(in caption: CaptionText, sourceWidth: Int, translationWidth: Int)
        -> (source: String.Index?, translation: String.Index?)? {
        let isBilingual = sourceWidth > 0 && translationWidth > 0
        let source = cutOptions(in: caption.source, width: sourceWidth, allowsComma: isBilingual)
        let translation = cutOptions(in: caption.translation, width: translationWidth, allowsComma: isBilingual)
        if sourceWidth == 0, let cut = translation.first { return (nil, cut.end) }
        if translationWidth == 0, let cut = source.first { return (cut.end, nil) }

        let sourceTokens = alignmentTokens(in: caption.source)
        let translationTokens = alignmentTokens(in: caption.translation)
        let sharedTokens = sourceTokens.compactMap { token, sourceEnd in
            translationTokens[token].map { (sourceEnd, $0) }
        }
        var best: (String.Index, String.Index)?
        var bestScore = Double.infinity
        for first in source {
            for second in translation {
                let drift = abs(first.fraction - second.fraction)
                // Both languages need a meaningful boundary at roughly the same point.
                let tolerance = first.isComma && second.isComma ? 0.17 : 0.22
                guard drift <= tolerance, sharedTokens.allSatisfy({ sourceEnd, translationEnd in
                    (sourceEnd <= first.end) == (translationEnd <= second.end)
                }) else { continue }
                let score = first.cost + second.cost + drift * 1.5
                if score < bestScore {
                    best = (first.end, second.end)
                    bestScore = score
                }
            }
        }
        guard let best else { return nil }
        return (best.0, best.1)
    }

    private static let alignmentTokenPattern = try? NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9])(?:[A-Z][A-Z0-9]+|[A-Za-z]+[0-9][A-Za-z0-9]*|[0-9]+[A-Za-z][A-Za-z0-9]*|[0-9]+(?:[.,:/][0-9]+)*%?)(?![A-Za-z0-9])"#
    )

    private static func alignmentTokens(in text: String) -> [String: String.Index] {
        let span = text.startIndex..<text.endIndex
        let matches = alignmentTokenPattern?.matches(in: text, range: NSRange(span, in: text)) ?? []
        let ranges = matches.compactMap { Range($0.range, in: text) }
        // A repeated token cannot reliably tell us which occurrence matches.
        return Dictionary(grouping: ranges, by: { String(text[$0]).lowercased() }).compactMapValues { ranges in
            ranges.count == 1 ? ranges[0].upperBound : nil
        }
    }

    private static func cutOptions(in text: String, width: Int, allowsComma: Bool) -> ArraySlice<CaptionCut> {
        return captionBoundaries(in: text).compactMap { boundary -> CaptionCut? in
            let isComma = boundary.kind == .comma
            let minimum = max(8, min(isComma ? 20 : 14, width / 4))
            guard boundary.width >= minimum, width - boundary.width >= minimum,
                  allowsComma || !isComma else { return nil }
            let fraction = Double(boundary.width) / Double(width)
            let penalty = isComma ? 0.36 : 0
            return CaptionCut(end: boundary.end, fraction: fraction, cost: abs(fraction - 0.5) + penalty,
                              isComma: isComma)
        }.sorted { $0.cost < $1.cost }.prefix(12)
    }

    private static func split(_ text: String, at index: String.Index?) -> (String, String) {
        guard let index else { return ("", "") }
        return (text[..<index].trimmingCharacters(in: .whitespacesAndNewlines),
                text[index...].trimmingCharacters(in: .whitespacesAndNewlines))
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
        guard !text.isEmpty else { return [] }
        let strongStops = "!?。！？؟۔।॥"
        let continuingStops = strongStops + ".…"
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let sentenceEnds = Set(tokenizer.tokens(for: text.startIndex..<text.endIndex).compactMap {
            text[$0].lastIndex(where: { !$0.isWhitespace })
        })
        var closingMarks: [Character] = []
        var boundaries: [CaptionBoundary] = []
        var width = 0
        for index in text.indices {
            let character = text[index]
            width += captionWidth(of: character)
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
            if endsSentence {
                boundaries.append(.init(end: end, width: width, kind: .sentence))
            } else if let kind = clauseBreak(in: text, at: index, after: end) {
                boundaries.append(.init(end: end, width: width, kind: kind))
            }
        }
        return boundaries
    }

    private static func isFullStop(in text: String, at index: String.Index) -> Bool {
        let next = text.index(after: index)
        guard next == text.endIndex || text[next].isWhitespace, text[..<index].last != "." else { return false }
        let precedingWord = String(text[..<index].reversed().prefix(while: \.isLetter).reversed()).lowercased()
        return !(precedingWord.count == 1 && precedingWord.first?.isASCII == true) && !abbreviations.contains(precedingWord)
    }

    private static let clauseEndings = [
        "ですが", "ますが", "でしたが", "ましたが", "けれども", "けれど", "けど", "ので", "のに", "ていて", "ており",
        "からいって", "から言って", "から見ると", "からすると", "については", "からこそ", "代わりに", "じゃなくて",
        "しまうと", "ちゃうと", "なら", "来说", "來說", "来看", "來看", "而言", "的话", "的話", "的时候", "的時候"
    ]
    private static let clauseStarts = [
        "但是", "不过", "不過", "所以", "因此", "然后", "然後", "而且", "然而", "同时", "同時", "接下来", "接下來",
        "而是", "反而", "或者", "取而代之", "もしくは", "あるいは", "それとも", "その一方", "一方で",
        "but ", "whereas ", "although ", "which means ", "so that "
    ]
    private static let phraseSeparators = "、，,。.!?！？"

    private static func clauseBreak(in text: String, at index: String.Index, after end: String.Index) -> BreakKind? {
        if ";；".contains(text[index]) { return .clause }
        guard "，、,".contains(text[index]) else { return nil }
        let left = text[..<index]
        let right = text[end...].drop(while: \.isWhitespace)
        if left.last?.isNumber == true, text[end].isNumber { return nil }
        if clauseEndings.contains(where: left.hasSuffix) || clauseStarts.contains(where: right.hasPrefix) {
            return .clause
        }
        // A translation can reorder the main clause and a list of purposes. Keep
        // parallel list items together when the punctuation offers no stronger match.
        if let ending = ["ように", "たり"].first(where: left.hasSuffix) {
            let followsParallelItem = left.lastIndex(where: { phraseSeparators.contains($0) })
                .map { left[..<$0].hasSuffix(ending) } ?? false
            let precedesParallelItem = right.prefix(while: { !phraseSeparators.contains($0) }).hasSuffix(ending)
            if followsParallelItem || precedesParallelItem { return nil }
        }
        // An ordinary comma can mark a sustained phrase, but may also be part of a list.
        // Use it as a timed break only with a nearby break in the other language.
        return .comma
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
            if let last = result.last, last.source == cue.source, cue.start <= last.end + 0.05,
               last.speechWords == nil, cue.speechWords == nil {
                result[result.count - 1].end = max(last.end, cue.end)
                continue
            }
            if let last = result.last, cue.start < last.end {
                if cue.start <= last.start { result.removeLast() }
                else {
                    result[result.count - 1].end = cue.start
                    if last.speechWords?.contains(where: { $0.end > cue.start }) == true {
                        result[result.count - 1].speechWords = nil
                    }
                }
            }
            result.append(.init(id: result.count, start: cue.start, end: cue.end, source: cue.source,
                                translation: cue.translation, speechWords: cue.speechWords))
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
        wrapSubtitleLines(text).components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: "\n")
    }

    private static func srtTime(_ ms: Int64) -> String {
        String(format: "%02lld:%02lld:%02lld,%03lld", ms / 3_600_000, ms / 60_000 % 60, ms / 1_000 % 60, ms % 1_000)
    }
}
