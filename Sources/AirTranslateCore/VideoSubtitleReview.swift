import Foundation

public enum VideoSubtitleReviewMode: String, Codable, Sendable {
    case standard, advanced
}

public struct VideoSubtitleReviewProgress: Codable, Equatable, Sendable {
    fileprivate static let currentRevision = 1

    public let nextCue: Int
    public let correctedCues: Int
    public let mode: VideoSubtitleReviewMode?
    private(set) var revision: Int?

    public init(nextCue: Int, correctedCues: Int, mode: VideoSubtitleReviewMode = .standard) {
        self.nextCue = nextCue
        self.correctedCues = correctedCues
        self.mode = mode
        revision = Self.currentRevision
    }
}

extension VideoSubtitleDocument {
    public func reviewCheckpoint(for mode: VideoSubtitleReviewMode) -> VideoSubtitleReviewProgress? {
        // Older reviews may have skipped a short name when a longer spelling appeared in the same line.
        guard let progress = reviewProgress, progress.revision == VideoSubtitleReviewProgress.currentRevision else { return nil }
        if progress.mode == mode { return progress }
        if mode == .standard, progress.mode == .advanced, progress.nextCue == cues.count { return progress }
        return nil
    }
}

public enum VideoSubtitleReviewError: Error, Sendable {
    case invalidResult, incompleteCaptions, emptyTranslation
}

public struct VideoSubtitleTranslationContext: Encodable, Sendable {
    struct Interpretation: Encodable, Sendable {
        let sentence: String
        let meaning: String
    }

    public let source: String
    let videoTitle: String
    let preceding: [String]
    let following: [String]
    let interpretations: [Interpretation]
}

public struct VideoSubtitleReviewBatch: Encodable, Sendable {
    private struct Line: Encodable, Sendable {
        private enum CodingKeys: CodingKey { case index, text, editable }
        let index: Int
        let text: String
        let editable: Bool
        let cueIndex: Int
        let range: Range<String.Index>
    }

    private struct Response: Decodable {
        struct Edit: Decodable {
            enum Scope: String, Decodable { case term, sentence, meaning }
            let index: Int
            let original: String
            let replacement: String
            let evidenceIndex: Int?
            let evidence: String
            let scope: Scope?
            let confidence: String?
            let occurrence: Int?
        }

        let corrections: [Edit]
    }

    private struct Patch {
        let cueIndex: Int
        let range: Range<String.Index>
        let edit: Response.Edit
    }

    fileprivate struct Changes {
        struct SourceChange {
            let text: String
            let speechWords: [VideoSubtitleWord]?
        }

        var sources: [Int: SourceChange] = [:]
        var meanings: [Int: [VideoSubtitleTranslationContext.Interpretation]] = [:]
    }

    private enum CodingKeys: CodingKey { case videoTitle, lines }
    private let videoTitle: String
    private let lines: [Line]
    public let mode: VideoSubtitleReviewMode
    fileprivate let targets: Range<Int>

    fileprivate init(cues: [VideoSubtitleCue], at start: Int, title: String, mode: VideoSubtitleReviewMode) {
        self.mode = mode
        videoTitle = title
        let radius = mode == .advanced ? 6 : 3
        let end = min(start + (mode == .advanced ? 3 : 10), cues.count)
        let context = max(0, start - radius)..<min(end + radius, cues.count)
        let targets = start..<end
        self.targets = targets
        var lines: [Line] = []
        for cueIndex in context {
            let source = cues[cueIndex].source
            let span = source.startIndex..<source.prefix(600).endIndex
            let ranges = mode == .advanced ? VideoSubtitleTimeline.sentenceRanges(in: source) : [span]
            for range in ranges {
                lines.append(Line(index: mode == .advanced ? lines.count : cueIndex,
                                  text: String(source[range]), editable: targets.contains(cueIndex),
                                  cueIndex: cueIndex, range: range))
            }
        }
        self.lines = lines
    }

    fileprivate func changes(from response: String, in cues: [VideoSubtitleCue]) throws -> Changes {
        var json = response.trimmingCharacters(in: .whitespacesAndNewlines)
        if json.hasPrefix("```"), json.hasSuffix("```"), let newline = json.firstIndex(of: "\n") {
            json = String(json[json.index(after: newline)...].dropLast(3))
        }
        guard json.utf8.count <= 48_000,
              let result = try? JSONDecoder().decode(Response.self, from: Data(json.utf8)),
              result.corrections.count <= lines.lazy.filter(\.editable).count * 3 else {
            throw VideoSubtitleReviewError.invalidResult
        }

        let visible = Dictionary(uniqueKeysWithValues: lines.map { ($0.index, $0) })
        let proposed = result.corrections.compactMap { validatedPatch($0, visible: visible, cues: cues) }
        var changes = Changes()
        for (index, patches) in Dictionary(grouping: proposed, by: \.cueIndex) {
            let source = cues[index].source
            let ordered = patches.sorted { $0.range.lowerBound < $1.range.lowerBound }
            var updated = ""
            var cursor = source.startIndex
            var termBudget = max(6, source.count / 4)
            var applied: [Patch] = []
            for patch in ordered where patch.edit.scope != .meaning {
                guard patch.range.lowerBound >= cursor else { continue }
                if patch.edit.scope != .sentence {
                    let length = patch.edit.original.count
                    guard length <= termBudget else { continue }
                    termBudget -= length
                }
                updated += source[cursor..<patch.range.lowerBound]
                updated += patch.edit.replacement
                cursor = patch.range.upperBound
                applied.append(patch)
            }
            if !applied.isEmpty {
                changes.sources[index] = .init(text: updated + source[cursor...],
                    speechWords: Self.updatedSpeechWords(for: cues[index], applying: applied))
            }
            var interpreted: Set<Range<String.Index>> = []
            for patch in ordered where patch.edit.scope == .meaning {
                guard !applied.contains(where: { $0.range.overlaps(patch.range) }),
                      interpreted.insert(patch.range).inserted else { continue }
                changes.meanings[index, default: []].append(.init(sentence: patch.edit.original, meaning: patch.edit.replacement))
            }
        }
        return changes
    }

    private func validatedPatch(_ edit: Response.Edit, visible: [Int: Line], cues: [VideoSubtitleCue]) -> Patch? {
        let scope = edit.scope ?? .term
        guard let line = visible[edit.index], line.editable, edit.original != edit.replacement else { return nil }
        let evidenceText: String
        if let index = edit.evidenceIndex {
            let minimumLength = scope == .term && edit.evidence == edit.replacement ? 3 : 4
            guard let evidenceLine = visible[index], (minimumLength...180).contains(edit.evidence.count),
                  index != edit.index || Self.termMatches(edit.original, in: edit.evidence).isEmpty else { return nil }
            evidenceText = evidenceLine.text
        } else {
            guard scope == .term, (2...180).contains(edit.evidence.count), edit.evidence.contains(edit.replacement) else { return nil }
            evidenceText = videoTitle
        }
        guard evidenceText.range(of: edit.evidence, options: .literal) != nil else { return nil }

        let source = cues[line.cueIndex].source
        let oldNumbers = Self.numbers(in: edit.original)
        let newNumbers = Self.numbers(in: edit.replacement)
        let range: Range<String.Index>
        switch scope {
        case .term:
            guard Self.isTerm(edit.original), Self.isTerm(edit.replacement),
                  oldNumbers == newNumbers || (oldNumbers.isEmpty && edit.evidence.contains(edit.replacement))
            else { return nil }
            let matches = Self.termMatches(edit.original, in: source, within: line.range)
            if let occurrence = edit.occurrence {
                guard occurrence > 0, matches.indices.contains(occurrence - 1) else { return nil }
                range = matches[occurrence - 1]
            } else {
                guard matches.count == 1, let match = matches.first else { return nil }
                range = match
            }
        case .sentence, .meaning:
            guard mode == .advanced, edit.confidence?.lowercased() == "high", edit.evidenceIndex != edit.index,
                  line.text == edit.original, oldNumbers == newNumbers,
                  Self.isSentenceReplacement(edit.replacement, for: edit.original) else { return nil }
            if scope == .sentence, Self.endsWithPunctuation(edit.original), !Self.endsWithPunctuation(edit.replacement) {
                return nil
            }
            range = line.range
        }
        return Patch(cueIndex: line.cueIndex, range: range, edit: edit)
    }

    private static func termMatches(_ term: String, in source: String,
                                    within span: Range<String.Index>? = nil) -> [Range<String.Index>] {
        guard let first = term.first, let last = term.last else { return [] }
        func isASCIIWordCharacter(_ char: Character) -> Bool { char.isASCII && (char.isLetter || char.isNumber) }
        let searchRange = span ?? source.startIndex..<source.endIndex
        var matches: [Range<String.Index>] = []
        var cursor = searchRange.lowerBound
        while cursor < searchRange.upperBound,
              let match = source.range(of: term, options: .literal, range: cursor..<searchRange.upperBound) {
            cursor = match.upperBound
            if isASCIIWordCharacter(first), match.lowerBound > source.startIndex,
               isASCIIWordCharacter(source[source.index(before: match.lowerBound)]) { continue }
            if isASCIIWordCharacter(last), match.upperBound < source.endIndex,
               isASCIIWordCharacter(source[match.upperBound]) { continue }
            matches.append(match)
        }
        return matches
    }

    private static func updatedSpeechWords(for cue: VideoSubtitleCue, applying patches: [Patch]) -> [VideoSubtitleWord]? {
        let lexical = VideoSubtitleTimeline.timingLexical
        guard var words = cue.speechWords, patches.allSatisfy({ $0.edit.scope != .sentence }),
              lexical(cue.source) == words.map({ lexical($0.text) }).joined() else { return nil }
        var wordIndices: [Range<Int>: Int] = [:]
        var offset = 0
        for (index, word) in words.enumerated() {
            let end = offset + lexical(word.text).count
            if end > offset { wordIndices[offset..<end] = index }
            offset = end
        }
        for patch in patches {
            let start = lexical(String(cue.source[..<patch.range.lowerBound])).count
            let end = start + lexical(patch.edit.original).count
            guard let index = wordIndices[start..<end] else { return nil }
            let word = words[index]
            words[index] = .init(text: patch.edit.replacement, start: word.start, end: word.end)
        }
        return words
    }

    private static func numbers(in text: String) -> [Substring] {
        text.split(whereSeparator: { !$0.isNumber })
    }

    private static func isSentenceReplacement(_ text: String, for original: String) -> Bool {
        (max(2, original.count / 2)...max(2, min(original.count * 2, original.count + 32))).contains(text.count)
            && text == text.trimmingCharacters(in: .whitespacesAndNewlines)
            && text.contains(where: \.isLetter) && !text.contains(where: \.isNewline)
            && VideoSubtitleTimeline.sentenceRanges(in: text).count == 1
    }

    private static func endsWithPunctuation(_ text: String) -> Bool {
        text.last.map { ".!?。！？؟۔।॥".contains($0) } == true
    }

    private static func isTerm(_ text: String) -> Bool {
        (1...24).contains(text.count) && text == text.trimmingCharacters(in: .whitespacesAndNewlines)
            && text.contains(where: \.isLetter)
            && text.allSatisfy { $0.isLetter || $0.isNumber || " -.'’·+/&_".contains($0) }
    }
}

public enum VideoSubtitleReviewPipeline {
    /// Commit progress, corrected source, and its replacement translation together after each batch.
    public static func run(
        document initial: VideoSubtitleDocument,
        mode: VideoSubtitleReviewMode = .standard,
        isolation: isolated (any Actor)? = #isolation,
        review: (VideoSubtitleReviewBatch) async throws -> String,
        translate: (VideoSubtitleTranslationContext) async throws -> String,
        commit: (VideoSubtitleDocument) async throws -> Void
    ) async throws {
        guard initial.completed, initial.audioProgress?.isRecognitionComplete != false, !initial.cues.isEmpty else {
            throw VideoSubtitleReviewError.incompleteCaptions
        }
        var document = initial
        let checkpoint = document.reviewCheckpoint(for: mode)
        var start = checkpoint?.nextCue ?? 0
        var corrected = checkpoint?.correctedCues ?? 0
        let savedTitle = initial.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = savedTitle == initial.videoID ? "" : String(savedTitle.prefix(512))
        guard (0...document.cues.count).contains(start), (0...start).contains(corrected) else {
            throw VideoSubtitleReviewError.invalidResult
        }

        while start < document.cues.count {
            try Task.checkCancellation()
            let batch = VideoSubtitleReviewBatch(cues: document.cues, at: start, title: title, mode: mode)
            let response = try await review(batch)
            try Task.checkCancellation()
            let changes = try batch.changes(from: response, in: document.cues)
            for (index, correction) in changes.sources {
                document.cues[index].source = correction.text
                document.cues[index].speechWords = correction.speechWords
            }
            let affected = Set(changes.sources.keys).union(changes.meanings.keys)
            let radius = mode == .advanced ? 6 : 3
            for index in affected.sorted() {
                try Task.checkCancellation()
                let preceding = document.cues[max(0, index - radius)..<index].map { String($0.source.suffix(400)) }
                let following = document.cues[(index + 1)..<min(document.cues.count, index + radius + 1)]
                    .map { String($0.source.prefix(400)) }
                let context = VideoSubtitleTranslationContext(source: document.cues[index].source, videoTitle: title,
                    preceding: preceding, following: following, interpretations: changes.meanings[index] ?? [])
                let translation = try await translate(context).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !translation.isEmpty else { throw VideoSubtitleReviewError.emptyTranslation }
                if changes.sources[index] != nil || translation != document.cues[index].translation { corrected += 1 }
                document.cues[index].translation = translation
            }
            try Task.checkCancellation()
            start = batch.targets.upperBound
            document.reviewProgress = .init(nextCue: start, correctedCues: corrected, mode: mode)
            document.updatedAt = Date()
            try await commit(document)
        }
    }
}
