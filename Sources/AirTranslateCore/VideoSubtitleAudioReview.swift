import Foundation

/// A proposed change and the interval where its supporting speech should occur, in video seconds.
public struct VideoSubtitleAudioReviewCandidate: Sendable {
    public let original: String
    public let replacement: String
    public let start: Double
    public let end: Double

    public init(original: String, replacement: String, start: Double, end: Double) {
        self.original = original
        self.replacement = replacement
        self.start = start
        self.end = end
    }
}

/// Independent recognition of a short audio excerpt without either candidate in the recognition prompt.
public struct VideoSubtitleAudioReviewEvidence: Sendable {
    public let text: String
    /// If available, word or token times are absolute video times and correspond to `text`.
    public let words: [VideoSubtitleWord]
    /// Source interval exported for a recognizer that returns text without timestamps.
    public let clipRange: VideoAudioRange?

    public init(text: String, words: [VideoSubtitleWord] = [], clipRange: VideoAudioRange? = nil) {
        self.text = text
        self.words = words
        self.clipRange = clipRange
    }
}

public enum VideoSubtitleAudioReview {
    /// Require one unambiguous match. An empty original checks the wording for a meaning-only review.
    public static func confirms(_ candidate: VideoSubtitleAudioReviewCandidate,
                                evidence: VideoSubtitleAudioReviewEvidence) -> Bool {
        guard candidate.start.isFinite, candidate.end.isFinite,
              candidate.start >= 0, candidate.end > candidate.start,
              !evidence.text.isEmpty, evidence.text.count <= 4_096 else { return false }
        let transcript = normalize(evidence.text)
        let original = normalize(candidate.original)
        let replacement = normalize(candidate.replacement)
        guard !lexical(replacement).isEmpty, lexical(original) != lexical(replacement) else { return false }

        let wordByCharacter = evidence.words.isEmpty ? nil : alignWords(evidence.words, to: transcript)
        if evidence.words.isEmpty {
            guard let clip = evidence.clipRange, clip.start >= candidate.start,
                  clip.end <= candidate.end, clip.end > clip.start else { return false }
        } else if wordByCharacter == nil {
            return false
        }

        func fallsInCandidate(_ match: Range<String.Index>) -> Bool {
            guard let words = wordByCharacter else { return true }
            let lower = lexical(String(transcript[..<match.lowerBound])).count
            let length = lexical(String(transcript[match])).count
            guard length > 0, words.indices.contains(lower), words.indices.contains(lower + length - 1) else { return false }
            let start = words[lower].start
            let end = words[lower + length - 1].end
            let overlap = min(end, candidate.end) - max(start, candidate.start)
            // Use the spoken term's span, since the saved subtitle can start or end partway through it.
            return end > start && overlap > (end - start) / 2
        }

        guard matches(of: replacement, in: transcript).filter(fallsInCandidate).count == 1 else { return false }
        return !matches(of: original, in: transcript).contains(where: fallsInCandidate)
    }

    static func occurrences(of term: String, in text: String) -> Int {
        matches(of: normalize(term), in: normalize(text)).count
    }

    private static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
            .precomposedStringWithCanonicalMapping
        let scalars = folded.unicodeScalars.map { scalar in
            switch scalar.value {
            case 0x3041...0x3096, 0x309D...0x309E:
                return Unicode.Scalar(scalar.value + 0x60) ?? scalar
            default:
                return scalar
            }
        }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func lexical(_ text: String) -> String {
        VideoSubtitleTimeline.timingLexical(text)
    }

    private static func matches(of term: String, in transcript: String) -> Set<Range<String.Index>> {
        let expected = lexical(term)
        guard let first = expected.first, let last = expected.last else { return [] }
        func isCodeCharacter(_ character: Character) -> Bool {
            character.isASCII && (character.isLetter || character.isNumber || character == "_")
        }

        let letters = expected.allSatisfy { $0.isASCII && $0.isLetter }
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let pieces = trimmed.split(whereSeparator: { $0.isWhitespace || $0 == "、" || $0 == "・" })
        guard !pieces.isEmpty else { return [] }
        // Keep internal punctuation in codes and numbers while allowing Japanese text to span token spaces.
        var pattern = ""
        for (index, piece) in pieces.enumerated() {
            if index > 0 {
                let previous = pieces[index - 1].last.map(isCodeCharacter) ?? false
                let next = piece.first.map(isCodeCharacter) ?? false
                pattern += previous && next ? #"[\p{Zs}\t、・]+"# : #"[\p{Zs}\t、・]*"#
            }
            if piece.allSatisfy(\.isASCII) {
                pattern += NSRegularExpression.escapedPattern(for: String(piece))
            } else {
                pattern += piece.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[\p{Zs}\t]*"#)
            }
        }
        let leading = isCodeCharacter(first) ? #"(?<![a-z0-9_])"# : ""
        let trailing = isCodeCharacter(last) ? #"(?![a-z0-9_])"# : ""
        var found = Set(ranges(of: leading + pattern + trailing, in: transcript))

        if letters && (2...5).contains(expected.count) {
            let spaced = #"(?<![a-z0-9_])[a-z](?:[.\p{Zs}\t]+[a-z](?![a-z0-9_]))+"#
            found.formUnion(ranges(of: spaced, in: transcript).filter { lexical(String(transcript[$0])) == expected })
            let spokenPattern = expected.compactMap { letterReadings[$0] }.joined(separator: #"[\p{Zs}\t・]*"#)
            let spelled = ranges(of: spokenPattern, in: transcript)
            // A shorter spoken acronym must not match the beginning of a longer one.
            let separators = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "・"))
            found.formUnion(spelled.filter { match in
                let before = String(transcript[..<match.lowerBound]).trimmingCharacters(in: separators)
                let after = String(transcript[match.upperBound...]).trimmingCharacters(in: separators)
                return !letterSounds.contains { before.hasSuffix($0) || after.hasPrefix($0) }
            })
        }

        return found
    }

    private static func ranges(of pattern: String, in text: String) -> [Range<String.Index>] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
    }

    private static func alignWords(_ words: [VideoSubtitleWord], to transcript: String) -> [VideoSubtitleWord]? {
        var timed: [VideoSubtitleWord] = []
        var joined = ""
        var lastStart = 0.0
        var lastEnd = 0.0
        for word in words {
            let text = lexical(normalize(word.text))
            guard !text.isEmpty else { continue }
            guard word.start.isFinite, word.end.isFinite, word.end >= word.start,
                  word.start >= lastStart, word.end >= lastEnd else { return nil }
            lastStart = word.start
            lastEnd = word.end
            joined += text
            timed.append(contentsOf: repeatElement(word, count: text.count))
        }
        return !timed.isEmpty && joined == lexical(transcript) ? timed : nil
    }

    private static let letterReadings: [Character: String] = [
        "a": "エー", "b": "ビー", "c": "シー", "d": "ディー", "e": "イー", "f": "エフ",
        "g": "ジー", "h": "エイチ", "i": "アイ", "j": "ジェー", "k": "ケー", "l": "エル",
        "m": "エム", "n": "エヌ", "o": "オー", "p": "ピー", "q": "キュー", "r": "アール",
        "s": "エス", "t": "ティー", "u": "ユー", "v": "ブイ", "w": "ダブリュ[ーウ]",
        "x": "エックス", "y": "ワイ", "z": "ゼット"
    ]

    private static let letterSounds = letterReadings.values.filter { $0 != "ダブリュ[ーウ]" }
        + ["ダブリュー", "ダブリュウ"]
}
