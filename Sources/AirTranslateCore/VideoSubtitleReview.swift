import Foundation

public enum VideoSubtitleReviewMode: String, Codable, Sendable {
    case standard, advanced
}

public struct VideoSubtitleReviewProgress: Codable, Equatable, Sendable {
    public let nextCue: Int
    public let correctedCues: Int
    public let mode: VideoSubtitleReviewMode?
    public let unconfirmedEdits: Int?
    public let diagnostics: [VideoSubtitleReviewDiagnostic]?
    private(set) var revision: Int?

    public init(nextCue: Int, correctedCues: Int, mode: VideoSubtitleReviewMode = .standard,
                unconfirmedEdits: Int? = nil, diagnostics: [VideoSubtitleReviewDiagnostic]? = nil) {
        self.nextCue = nextCue
        self.correctedCues = correctedCues
        self.mode = mode
        self.unconfirmedEdits = unconfirmedEdits
        self.diagnostics = diagnostics
        revision = Self.revision(for: mode)
    }

    fileprivate static func revision(for mode: VideoSubtitleReviewMode) -> Int {
        mode == .advanced ? 7 : 1
    }
}

extension VideoSubtitleDocument {
    public func reviewCheckpoint(for mode: VideoSubtitleReviewMode) -> VideoSubtitleReviewProgress? {
        guard let progress = reviewProgress else { return nil }
        if progress.mode == mode, progress.revision == VideoSubtitleReviewProgress.revision(for: mode) { return progress }
        if mode == .standard, progress.mode == .advanced, progress.nextCue == cues.count,
           (1...VideoSubtitleReviewProgress.revision(for: .advanced)).contains(progress.revision ?? 0) { return progress }
        return nil
    }
}

public enum VideoSubtitleReviewError: Error, Sendable {
    case invalidResult, incompleteCaptions, emptyTranslation
}

/// A phase of advanced review for one subtitle, without storing the model's text or the audio.
public struct VideoSubtitleReviewDiagnostic: Codable, Equatable, Sendable {
    public enum Outcome: Codable, Equatable, Sendable {
        case noProposal, invalidProposal, invalidResponse
        case invalidAudioRange, ambiguousAudioCandidate, audioUnavailable
        case audioAccepted, audioRejected, audioRequestFailed
        case retranslated
        case committed(sourceChanged: Bool, translationChanged: Bool)
    }

    public let cueID: Int
    public let outcome: Outcome
    public let audioRange: VideoAudioRange?

    fileprivate init(cueID: Int, outcome: Outcome, audioRange: VideoAudioRange? = nil) {
        self.cueID = cueID
        self.outcome = outcome
        self.audioRange = audioRange
    }
}

public struct VideoSubtitleTranslationContext: Encodable, Sendable {
    struct Interpretation: Encodable, Sendable {
        let sentence: String
        let meaning: String
    }

    struct TranslationCorrection: Encodable, Sendable {
        let sentence: String
        let previousTranslation: String
        let guidance: String
    }

    public let source: String
    public var hasTranslationCorrections: Bool { translationCorrections?.isEmpty == false }
    let videoTitle: String
    let preceding: [String]
    let following: [String]
    let interpretations: [Interpretation]
    let translationCorrections: [TranslationCorrection]?
}

public struct VideoSubtitleReviewBatch: Encodable, Sendable {
    private struct Line: Encodable, Sendable {
        private enum CodingKeys: String, CodingKey {
            case index, text, editable, translation
            case bilingualCueIndex = "cueIndex"
        }
        let index: Int
        let text: String
        let editable: Bool
        let bilingualCueIndex: Int?
        let translation: String?
        let cueIndex: Int
        let range: Range<String.Index>
    }

    private struct Response: Decodable {
        struct Edit: Decodable {
            enum Scope: String, Decodable { case term, sentence, meaning, translation }
            let index: Int
            let original: String
            let replacement: String
            let evidenceIndex: Int?
            let evidence: String
            let scope: Scope?
            let confidence: String?
            let occurrence: Int?
            let existingTranslation: String?
        }

        let corrections: [Edit]
    }

    private struct Patch {
        let cueIndex: Int
        let range: Range<String.Index>
        let edit: Response.Edit
    }

    private enum AudioCandidate {
        case available(VideoSubtitleAudioReviewCandidate)
        case rejected(VideoSubtitleReviewDiagnostic.Outcome, VideoAudioRange?)
    }

    fileprivate struct Changes {
        struct SourceChange {
            let text: String
            let speechWords: [VideoSubtitleWord]?
        }

        var sources: [Int: SourceChange] = [:]
        var meanings: [Int: [VideoSubtitleTranslationContext.Interpretation]] = [:]
        var translationCorrections: [Int: [VideoSubtitleTranslationContext.TranslationCorrection]] = [:]
        var unconfirmedEdits = 0
    }

    private enum CodingKeys: CodingKey { case videoTitle, lines }
    private let videoTitle: String
    private let lines: [Line]
    public let mode: VideoSubtitleReviewMode
    fileprivate let targets: Range<Int>
    private static let maximumTranslationContext = 1_200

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
            let translation = cues[cueIndex].translation
            let reviewTranslation = !translation.isEmpty && translation.count <= Self.maximumTranslationContext ? translation : nil
            let span = source.startIndex..<source.prefix(600).endIndex
            let ranges = mode == .advanced ? VideoSubtitleTimeline.sentenceRanges(in: source) : [span]
            for (offset, range) in ranges.enumerated() {
                lines.append(Line(index: mode == .advanced ? lines.count : cueIndex,
                                  text: String(source[range]), editable: targets.contains(cueIndex),
                                  bilingualCueIndex: mode == .advanced ? cueIndex : nil,
                                  translation: mode == .advanced && offset == 0 ? reviewTranslation : nil,
                                  cueIndex: cueIndex, range: range))
            }
        }
        self.lines = lines
    }

    fileprivate func changes(from response: String, in cues: [VideoSubtitleCue],
                             isolation: isolated (any Actor)? = #isolation,
                             audioEvidence: ((VideoAudioRange) async throws -> VideoSubtitleAudioReviewEvidence)?,
                             diagnostic: ((VideoSubtitleReviewDiagnostic) -> Void)?) async throws -> Changes {
        var json = response.trimmingCharacters(in: .whitespacesAndNewlines)
        if json.hasPrefix("```"), json.hasSuffix("```"), let newline = json.firstIndex(of: "\n") {
            json = String(json[json.index(after: newline)...].dropLast(3))
        }
        guard json.utf8.count <= 48_000,
              let result = try? JSONDecoder().decode(Response.self, from: Data(json.utf8)),
              result.corrections.count <= lines.lazy.filter(\.editable).count * 3 else {
            if let diagnostic {
                for index in targets { diagnostic(.init(cueID: cues[index].id, outcome: .invalidResponse)) }
            }
            throw VideoSubtitleReviewError.invalidResult
        }

        let visible = Dictionary(uniqueKeysWithValues: lines.map { ($0.index, $0) })
        var changes = Changes()
        var referencedCues = Set<Int>()
        let proposed = result.corrections.compactMap { edit in
            let patch = validatedPatch(edit, visible: visible, cues: cues)
            if let diagnostic, let line = visible[edit.index], line.editable {
                referencedCues.insert(line.cueIndex)
                if patch == nil { diagnostic(.init(cueID: cues[line.cueIndex].id, outcome: .invalidProposal)) }
            }
            return patch
        }
        if let diagnostic {
            for index in targets where !referencedCues.contains(index) {
                diagnostic(.init(cueID: cues[index].id, outcome: .noProposal))
            }
        }
        var accepted: [Patch] = []
        var audioByRange: [VideoAudioRange: VideoSubtitleAudioReviewEvidence] = [:]
        func confirmAudio(_ candidate: VideoSubtitleAudioReviewCandidate, cueID: Int,
                          using audioEvidence: (VideoAudioRange) async throws -> VideoSubtitleAudioReviewEvidence) async throws -> Bool {
            try Task.checkCancellation()
            let clip = VideoAudioRange(start: candidate.start, end: candidate.end)
            let evidence: VideoSubtitleAudioReviewEvidence
            if let saved = audioByRange[clip] {
                evidence = saved
            } else {
                do {
                    evidence = try await audioEvidence(clip)
                } catch {
                    diagnostic?(.init(cueID: cueID, outcome: .audioRequestFailed, audioRange: clip))
                    throw error
                }
                try Task.checkCancellation()
                audioByRange[clip] = evidence
            }
            let confirmed = VideoSubtitleAudioReview.confirms(candidate, evidence: evidence)
            diagnostic?(.init(cueID: cueID, outcome: confirmed ? .audioAccepted : .audioRejected, audioRange: clip))
            return confirmed
        }
        for patch in proposed {
            if mode == .advanced, patch.edit.scope != .translation {
                let cue = cues[patch.cueIndex]
                guard let audioEvidence else {
                    diagnostic?(.init(cueID: cue.id, outcome: .audioUnavailable))
                    changes.unconfirmedEdits += 1
                    continue
                }
                let candidate: VideoSubtitleAudioReviewCandidate
                switch Self.audioCandidate(for: patch, cue: cue) {
                case let .available(value): candidate = value
                case let .rejected(outcome, range):
                    diagnostic?(.init(cueID: cue.id, outcome: outcome, audioRange: range))
                    changes.unconfirmedEdits += 1
                    continue
                }
                var confirmed = try await confirmAudio(candidate, cueID: cue.id, using: audioEvidence)
                if !confirmed, let retry = Self.contextualAudioRetry(for: patch, candidate: candidate, cues: cues) {
                    confirmed = try await confirmAudio(retry, cueID: cue.id, using: audioEvidence)
                }
                guard confirmed else {
                    changes.unconfirmedEdits += 1
                    continue
                }
            }
            accepted.append(patch)
        }
        for (index, patches) in Dictionary(grouping: accepted, by: \.cueIndex) {
            let source = cues[index].source
            let ordered = patches.sorted { $0.range.lowerBound < $1.range.lowerBound }
            var updated = ""
            var cursor = source.startIndex
            var termBudget = max(6, source.count / 4)
            var applied: [Patch] = []
            for patch in ordered where patch.edit.scope != .meaning && patch.edit.scope != .translation {
                guard patch.range.lowerBound >= cursor else { continue }
                if mode == .standard {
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
            var translated: Set<Range<String.Index>> = []
            for patch in ordered where patch.edit.scope == .translation {
                guard !applied.contains(where: { $0.range.overlaps(patch.range) }),
                      translated.insert(patch.range).inserted else { continue }
                changes.translationCorrections[index, default: []].append(.init(sentence: patch.edit.original,
                    previousTranslation: cues[index].translation, guidance: patch.edit.replacement))
            }
        }
        return changes
    }

    private func validatedPatch(_ edit: Response.Edit, visible: [Int: Line], cues: [VideoSubtitleCue]) -> Patch? {
        let scope = edit.scope ?? .term
        guard let line = visible[edit.index], line.editable, edit.original != edit.replacement else { return nil }
        if scope == .translation {
            let previous = cues[line.cueIndex].translation
            guard mode == .advanced, edit.confidence?.lowercased() == "high",
                  line.text == edit.original, edit.evidence == line.text,
                  !previous.isEmpty, previous.count <= Self.maximumTranslationContext,
                  edit.existingTranslation == previous,
                  (1...300).contains(edit.replacement.count),
                  edit.replacement == edit.replacement.trimmingCharacters(in: .whitespacesAndNewlines),
                  edit.replacement.contains(where: \.isLetter),
                  !edit.replacement.contains(where: \.isNewline) else { return nil }
            return Patch(cueIndex: line.cueIndex, range: line.range, edit: edit)
        }
        let evidenceText: String
        if let index = edit.evidenceIndex {
            let minimumExactTermLength = mode == .advanced ? 2 : 3
            let minimumLength = scope == .term && edit.evidence == edit.replacement ? minimumExactTermLength : 4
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
        case .translation:
            return nil
        }
        return Patch(cueIndex: line.cueIndex, range: range, edit: edit)
    }

    private static func audioCandidate(for patch: Patch, cue: VideoSubtitleCue) -> AudioCandidate {
        let words = alignedWordPositions(for: cue)
        let wordInterval = wordRange(for: patch.range, source: cue.source, words: words)
        let suspect = wordInterval ?? VideoAudioRange(start: cue.start, end: cue.end)
        guard suspect.start.isFinite, suspect.end.isFinite else { return .rejected(.invalidAudioRange, nil) }
        guard suspect.start >= 0, suspect.end > suspect.start,
              suspect.end - suspect.start <= 15 else { return .rejected(.invalidAudioRange, suspect) }

        // A whole-cue transcript cannot distinguish repeated terms or an existing mention elsewhere in the cue.
        if wordInterval == nil && (patch.edit.scope ?? .term) == .term {
            let before = String(cue.source[..<patch.range.lowerBound])
            let after = String(cue.source[patch.range.upperBound...])
            guard VideoSubtitleAudioReview.occurrences(of: patch.edit.original, in: cue.source) == 1,
                  VideoSubtitleAudioReview.occurrences(of: patch.edit.replacement, in: before) == 0,
                  VideoSubtitleAudioReview.occurrences(of: patch.edit.replacement, in: after) == 0 else {
                return .rejected(.ambiguousAudioCandidate, suspect)
            }
        }
        let meaningOnly = patch.edit.scope == .meaning
        return .available(.init(original: meaningOnly ? "" : patch.edit.original,
                                replacement: meaningOnly ? patch.edit.original : patch.edit.replacement,
                                start: suspect.start, end: suspect.end))
    }

    private static func contextualAudioRetry(for patch: Patch, candidate: VideoSubtitleAudioReviewCandidate,
                                             cues: [VideoSubtitleCue]) -> VideoSubtitleAudioReviewCandidate? {
        let cue = cues[patch.cueIndex]
        guard (patch.edit.scope ?? .term) == .term, patch.edit.confidence?.lowercased() == "high",
              patch.edit.evidence.contains(candidate.replacement),
              candidate.start == cue.start, candidate.end == cue.end,
              cue.speechWords?.isEmpty != false else { return nil }

        // Preserve a little of the phrase boundary when media transcodes have different priming or timing.
        // Keep the extra audio inside the gaps so an occurrence in the adjacent subtitle never confirms this edit.
        let maximumPadding = 0.25
        let previousEnd = patch.cueIndex > 0 ? cues[patch.cueIndex - 1].end : 0
        let nextStart = patch.cueIndex + 1 < cues.count ? cues[patch.cueIndex + 1].start : cue.end + maximumPadding
        guard previousEnd.isFinite, nextStart.isFinite else { return nil }
        let start = min(cue.start, max(0, previousEnd, cue.start - maximumPadding))
        let end = max(cue.end, min(nextStart, cue.end + maximumPadding))
        guard (start < cue.start || end > cue.end), end - start <= 15 else { return nil }
        return .init(original: candidate.original, replacement: candidate.replacement, start: start, end: end)
    }

    private static func alignedWordPositions(for cue: VideoSubtitleCue) -> [(offsets: Range<Int>, word: VideoSubtitleWord)] {
        let lexical = VideoSubtitleTimeline.timingLexical
        guard let words = cue.speechWords, lexical(cue.source) == words.map({ lexical($0.text) }).joined() else { return [] }
        var positions: [(Range<Int>, VideoSubtitleWord)] = []
        var offset = 0
        var previousStart = cue.start
        var previousEnd = cue.start
        for word in words {
            guard word.start.isFinite, word.end.isFinite, word.start >= previousStart, word.end >= previousEnd,
                  word.end >= word.start, word.start >= cue.start, word.end <= cue.end else { return [] }
            let end = offset + lexical(word.text).count
            if end > offset { positions.append((offset..<end, word)) }
            offset = end
            previousStart = word.start
            previousEnd = word.end
        }
        return positions
    }

    private static func wordRange(for range: Range<String.Index>, source: String,
                                  words: [(offsets: Range<Int>, word: VideoSubtitleWord)]) -> VideoAudioRange? {
        guard !words.isEmpty else { return nil }
        let lexical = VideoSubtitleTimeline.timingLexical
        let start = lexical(String(source[..<range.lowerBound])).count
        let end = start + lexical(String(source[range])).count
        guard end > start else { return nil }
        let span = start..<end
        let matching = words.filter { $0.offsets.overlaps(span) }
        guard let first = matching.first?.word, let last = matching.last?.word, last.end > first.start else { return nil }
        return .init(start: first.start, end: last.end)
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
        var firstWordAt: [Int: Int] = [:]
        var lastWordAt: [Int: Int] = [:]
        var offset = 0
        for (index, word) in words.enumerated() {
            let end = offset + lexical(word.text).count
            if end > offset {
                firstWordAt[offset] = index
                lastWordAt[end] = index
            }
            offset = end
        }
        for patch in patches.reversed() {
            let start = lexical(String(cue.source[..<patch.range.lowerBound])).count
            let end = start + lexical(patch.edit.original).count
            guard let first = firstWordAt[start], let last = lastWordAt[end], first <= last else { return nil }
            let word = VideoSubtitleWord(text: patch.edit.replacement, start: words[first].start, end: words[last].end)
            words.replaceSubrange(first...last, with: [word])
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
        recordDiagnostics: Bool = false,
        review: (VideoSubtitleReviewBatch) async throws -> String,
        audioEvidence: ((VideoAudioRange) async throws -> VideoSubtitleAudioReviewEvidence)? = nil,
        translate: (VideoSubtitleTranslationContext) async throws -> String,
        commit: (VideoSubtitleDocument) async throws -> Void,
        diagnostic: ((VideoSubtitleReviewDiagnostic) -> Void)? = nil
    ) async throws {
        guard initial.completed, initial.audioProgress?.isRecognitionComplete != false, !initial.cues.isEmpty else {
            throw VideoSubtitleReviewError.incompleteCaptions
        }
        var document = initial
        let checkpoint = document.reviewCheckpoint(for: mode)
        var start = checkpoint?.nextCue ?? 0
        var corrected = checkpoint?.correctedCues ?? 0
        var unconfirmed = checkpoint?.unconfirmedEdits ?? 0
        let report = mode == .advanced ? diagnostic : nil
        var savedDiagnostics: [VideoSubtitleReviewDiagnostic]? = mode == .advanced && recordDiagnostics
            ? checkpoint?.diagnostics ?? [] : nil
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
            var batchDiagnostics: [VideoSubtitleReviewDiagnostic] = []
            let capture: ((VideoSubtitleReviewDiagnostic) -> Void)? = savedDiagnostics == nil ? report : { event in
                batchDiagnostics.append(event)
                report?(event)
            }
            let changes = try await batch.changes(from: response, in: document.cues,
                                                 audioEvidence: audioEvidence, diagnostic: capture)
            let originalCues = capture == nil ? nil : Array(document.cues[batch.targets])
            unconfirmed += changes.unconfirmedEdits
            for (index, correction) in changes.sources {
                document.cues[index].source = correction.text
                document.cues[index].speechWords = correction.speechWords
            }
            let affected = Set(changes.sources.keys).union(changes.meanings.keys).union(changes.translationCorrections.keys)
            let radius = mode == .advanced ? 6 : 3
            for index in affected.sorted() {
                try Task.checkCancellation()
                let preceding = document.cues[max(0, index - radius)..<index].map { String($0.source.suffix(400)) }
                let following = document.cues[(index + 1)..<min(document.cues.count, index + radius + 1)]
                    .map { String($0.source.prefix(400)) }
                let context = VideoSubtitleTranslationContext(source: document.cues[index].source, videoTitle: title,
                    preceding: preceding, following: following, interpretations: changes.meanings[index] ?? [],
                    translationCorrections: changes.translationCorrections[index])
                let translation = try await translate(context).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !translation.isEmpty else { throw VideoSubtitleReviewError.emptyTranslation }
                if changes.sources[index] != nil || translation != document.cues[index].translation { corrected += 1 }
                document.cues[index].translation = translation
                capture?(.init(cueID: document.cues[index].id, outcome: .retranslated))
            }
            try Task.checkCancellation()
            let committed: [VideoSubtitleReviewDiagnostic] = originalCues.map { originals in
                zip(batch.targets, originals).map { index, originalCue in
                    let cue = document.cues[index]
                    return VideoSubtitleReviewDiagnostic(cueID: cue.id, outcome: .committed(
                        sourceChanged: cue.source != originalCue.source,
                        translationChanged: cue.translation != originalCue.translation))
                }
            } ?? []
            savedDiagnostics?.append(contentsOf: batchDiagnostics)
            savedDiagnostics?.append(contentsOf: committed)
            start = batch.targets.upperBound
            document.reviewProgress = .init(nextCue: start, correctedCues: corrected, mode: mode,
                unconfirmedEdits: unconfirmed > 0 ? unconfirmed : nil, diagnostics: savedDiagnostics)
            document.updatedAt = Date()
            try await commit(document)
            if let report { committed.forEach(report) }
        }
    }
}
