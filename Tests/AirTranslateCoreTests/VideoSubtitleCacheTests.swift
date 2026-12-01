import Foundation
import Testing
import AirTranslateCore
@testable import AirTranslate

struct VideoSubtitleCacheTests {
    @Test func restoresOnlyAffectedIndexTranslationsAsPendingFromLegacyCache() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = VideoSubtitleCache(root: folder)
        let japaneseTitle = "電気自動車で山道と高速道路を走り、普段の使い方から長距離旅行まで詳しく試してみました"
        let chineseTitle = "【全程驾驶体验】驾驶这辆新款纯电动汽车穿越山路与高速公路，详细体验从日常通勤到长途旅行的各种使用场景"
        let valid = VideoSubtitleCue(id: 8, start: 1.2, end: 2.6,
            source: "坂を登ります。", translation: "接下来要上坡。")
        let cues: [VideoSubtitleCue] = [
            valid,
            .init(id: 11, start: 3.125, end: 3.875, source: "静かです。", translation: #"{"caption":"很安静。"}"#,
                speechWords: [.init(text: "静か", start: 3.125, end: 3.55),
                              .init(text: "です", start: 3.55, end: 3.875)]),
            .init(id: 13, start: 5, end: 6, source: "車内が", translation: #"{"caption":"车内"#),
            .init(id: 15, start: 8, end: 8.85, source: "乗り心地が", translation: chineseTitle),
        ]
        let audio = VideoAudioPreparationProgress(ranges: [.init(start: 1.2, end: 3.9), .init(start: 5, end: 8.85)],
            nextRange: 2, usedVoiceDetection: true)
        let review = VideoSubtitleReviewProgress(nextCue: cues.count, correctedCues: 1, mode: .advanced)
        let original = VideoSubtitleDocument(videoID: "PMGSdzyRZUw", title: japaneseTitle,
            sourceLanguage: "ja-JP", targetLanguage: "zh-CN", provider: "index", input: "nemotron",
            cues: cues, videoContext: .init(title: japaneseTitle, summary: "新車の試乗レビューです。"),
            completed: true, audioProgress: audio, reviewProgress: review)
        try await cache.save(original)

        let history = try await cache.history()
        let entry = try #require(history.first)
        #expect(!entry.completed)
        let selection = try #require(try await cache.load(videoID: original.videoID, source: original.sourceLanguage,
            target: original.targetLanguage, provider: original.provider, input: original.input))
        let fromHistory = try #require(try await cache.load(entry))

        var expected = cues
        for index in expected.indices.dropFirst() { expected[index].translation = "" }
        for document in [selection, fromHistory] {
            #expect(document.cues == expected)
            #expect(!document.completed)
            #expect(document.reviewProgress == nil)
            #expect(document.audioProgress?.ranges == audio.ranges)
            #expect(document.audioProgress?.nextRange == audio.nextRange)
            #expect(document.audioProgress?.usedVoiceDetection == true)
        }
        let srt = VideoSubtitleTimeline.srt(fromHistory.cues)
        #expect(!srt.contains("caption"))
        #expect(!srt.contains(chineseTitle))
        #expect(srt.contains(valid.translation))

        let disk = try JSONDecoder().decode(VideoSubtitleDocument.self,
            from: Data(contentsOf: folder.appendingPathComponent(entry.id)))
        #expect(disk.cues == original.cues)
        #expect(disk.completed)
        #expect(disk.reviewProgress == review)
    }

    @Test func preservesValidIndexAndOtherProviderCaches() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = VideoSubtitleCache(root: folder)
        let review = VideoSubtitleReviewProgress(nextCue: 1, correctedCues: 0, mode: .advanced)
        let source = "燃費は、数字だけ見るとそれほど良くありません。"
        let translation = "如果光看数值的话，这辆车的油耗表现其实并没有那么出色。"
        let valid = VideoSubtitleDocument(videoID: "PMGSdzyRZUw", title: "車のレビュー",
            sourceLanguage: "ja-JP", targetLanguage: "zh-CN", provider: "index", input: "nemotron",
            cues: [.init(id: 3, start: 1, end: 5, source: source, translation: translation)],
            completed: true, reviewProgress: review)
        var otherProvider = valid
        otherProvider.provider = "openAI"
        otherProvider.cues[0].translation = #"{"caption":"供演示的文本。"}"#
        try await cache.save(valid)
        try await cache.save(otherProvider)

        let history = try await cache.history()
        #expect(history.count == 2)
        #expect(history.allSatisfy { $0.completed })
        for expected in [valid, otherProvider] {
            let entry = try #require(history.first { $0.provider == expected.provider })
            let restored = try #require(try await cache.load(entry))
            #expect(restored.cues == expected.cues)
            #expect(restored.completed)
            #expect(restored.reviewProgress == review)
        }
    }
}
