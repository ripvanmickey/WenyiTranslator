import Foundation
import Testing
import AirTranslateCore

struct VideoSubtitleScreeningTests {
    private enum Failure: Error {
        case scanUnavailable, interrupted, unexpectedTranslation
    }

    private struct ScreeningPayload: Decodable {
        struct Cue: Decodable {
            let index: Int
            let source: String
            let translation: String
        }

        let videoTitle: String
        let cues: [Cue]
    }

    private struct ReviewPayload: Decodable {
        struct Line: Decodable {
            let cueIndex: Int
            let editable: Bool
        }

        let lines: [Line]
    }

    private let unchangedReview = #"{"corrections":[]}"#

    private func document(cueCount: Int) -> VideoSubtitleDocument {
        let cues = (0..<cueCount).map { index in
            let start = Double(index) * 4
            return VideoSubtitleCue(id: 1_000 + index, start: start, end: start + 2,
                source: "字幕番号 \(index)。", translation: "字幕编号 \(index)。")
        }
        return VideoSubtitleDocument(videoID: "M7lc1UVf-VE", title: "全片审查样本",
            sourceLanguage: "ja-JP", targetLanguage: "zh-CN", provider: "hyMT3", input: "nemotron",
            cues: cues, completed: true)
    }

    private func reviewLines(_ batch: VideoSubtitleReviewBatch) throws -> [ReviewPayload.Line] {
        try JSONDecoder().decode(ReviewPayload.self, from: JSONEncoder().encode(batch)).lines
    }

    private func unexpectedTranslation(_ context: VideoSubtitleTranslationContext) throws -> String {
        Issue.record("Screening and unchanged review decisions must leave translations intact")
        throw Failure.unexpectedTranslation
    }

    @Test func fullScanPrecedesDeepReviewAndMarksOnlyNominatedCuesEditable() async throws {
        let initial = document(cueCount: 64)
        let candidates = [0, 24, 26, 51]
        var scanned: [Int] = []
        var edited: [Int] = []
        var committed: VideoSubtitleDocument?

        try await VideoSubtitleReviewPipeline.run(document: initial, mode: .advanced, screen: { batch in
            let payload = try JSONDecoder().decode(ScreeningPayload.self, from: JSONEncoder().encode(batch))
            #expect(payload.videoTitle == initial.title)
            for cue in payload.cues {
                try #require(initial.cues.indices.contains(cue.index))
                #expect(cue.source == initial.cues[cue.index].source)
                #expect(cue.translation == initial.cues[cue.index].translation)
            }
            let indices = payload.cues.map(\.index)
            scanned.append(contentsOf: indices)
            return indices.filter(candidates.contains)
        }) { batch in
            #expect(scanned == Array(initial.cues.indices))
            let lines = try reviewLines(batch)
            let editable = lines.filter(\.editable).map(\.cueIndex)
            let visible = Set(lines.map(\.cueIndex))
            for index in editable {
                let lower = max(0, index - 6)
                let upper = min(initial.cues.count - 1, index + 6)
                #expect(Set(lower...upper).isSubset(of: visible))
            }
            edited.append(contentsOf: editable)
            return unchangedReview
        } translate: { try unexpectedTranslation($0) } commit: { committed = $0 }

        let result = try #require(committed)
        #expect(edited == candidates)
        #expect(result.cues == initial.cues)
        #expect(result.reviewProgress?.screenedCueIndices == candidates)
        #expect(result.reviewProgress?.nextCue == initial.cues.count)
    }

    @Test func noCandidatesCompletesWithoutDeepReviewOrSubtitleChanges() async throws {
        let initial = document(cueCount: 33)
        var scanned: [Int] = []
        var committed: VideoSubtitleDocument?

        try await VideoSubtitleReviewPipeline.run(document: initial, mode: .advanced, screen: { batch in
            scanned.append(contentsOf: batch.cues.map(\.index))
            return []
        }) { _ in
            Issue.record("An empty scan needs no deep review")
            return unchangedReview
        } translate: { try unexpectedTranslation($0) } commit: { committed = $0 }

        let result = try #require(committed)
        #expect(scanned == Array(initial.cues.indices))
        #expect(result.cues == initial.cues)
        #expect(result.reviewProgress?.screenedCueIndices == [])
        #expect(result.reviewProgress?.nextCue == initial.cues.count)
        #expect(result.reviewProgress?.correctedCues == 0)
    }

    @Test func scanFailureSendsOnlyTheFailedWindowAndOtherNominationsToDeepReview() async throws {
        let initial = document(cueCount: 64)
        let last = initial.cues.count - 1
        var failed: [Int] = []
        var editable: [Int] = []
        var scanned: [Int] = []
        var saved: VideoSubtitleDocument?

        try await VideoSubtitleReviewPipeline.run(document: initial, mode: .advanced, screen: { batch in
            let indices = batch.cues.map(\.index)
            scanned.append(contentsOf: indices)
            if indices.contains(0) {
                failed = indices
                throw Failure.scanUnavailable
            }
            return indices.filter { $0 == last }
        }) { batch in
            #expect(scanned == Array(initial.cues.indices))
            editable.append(contentsOf: try reviewLines(batch).filter(\.editable).map(\.cueIndex))
            return unchangedReview
        } translate: { try unexpectedTranslation($0) } commit: { saved = $0 }

        let expected = failed + [last]
        #expect(!failed.isEmpty && !failed.contains(last))
        #expect(editable == expected)
        #expect(saved?.reviewProgress?.screenedCueIndices == expected)
        #expect(saved?.cues == initial.cues)
    }

    @Test func cancelledScreeningStopsBeforeDeepReviewOrCommit() async throws {
        let initial = document(cueCount: 4)

        await #expect(throws: CancellationError.self) {
            try await VideoSubtitleReviewPipeline.run(document: initial, mode: .advanced, screen: { _ in
                throw CancellationError()
            }) { _ in
                Issue.record("Cancelled screening must stop review")
                return unchangedReview
            } translate: { try unexpectedTranslation($0) } commit: { _ in
                Issue.record("Cancelled screening must not commit a partial plan")
            }
        }
    }

    @Test func resumedReviewReusesScreeningPlanFromPersistedCheckpoint() async throws {
        let initial = document(cueCount: 40)
        let candidates = [0, 36]
        var checkpoint: VideoSubtitleDocument?

        do {
            try await VideoSubtitleReviewPipeline.run(document: initial, mode: .advanced, reviewerID: "qwen", screen: { batch in
                batch.cues.map(\.index).filter(candidates.contains)
            }) { batch in
                let editable = try reviewLines(batch).filter(\.editable).map(\.cueIndex)
                if editable.contains(36) { throw Failure.interrupted }
                return unchangedReview
            } translate: { try unexpectedTranslation($0) } commit: { checkpoint = $0 }
            Issue.record("The fixture must stop while reviewing the last nominated cue")
        } catch Failure.interrupted {}

        let data = try JSONEncoder().encode(try #require(checkpoint))
        let saved = try JSONDecoder().decode(VideoSubtitleDocument.self, from: data)
        #expect(saved.reviewProgress?.screenedCueIndices == candidates)
        var remaining: [Int] = []
        var completed: VideoSubtitleDocument?
        try await VideoSubtitleReviewPipeline.run(document: saved, mode: .advanced, reviewerID: "qwen", screen: { _ in
            Issue.record("A persisted plan already covers the whole film")
            return []
        }) { batch in
            remaining.append(contentsOf: try reviewLines(batch).filter(\.editable).map(\.cueIndex))
            return unchangedReview
        } translate: { try unexpectedTranslation($0) } commit: { completed = $0 }

        #expect(remaining == [36])
        #expect(completed?.reviewProgress?.screenedCueIndices == candidates)
        #expect(completed?.reviewProgress?.nextCue == initial.cues.count)
    }
}
