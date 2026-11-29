import Foundation

@main
struct VideoSubtitleChecks {
    static func main() async throws {
        let id = "M7lc1UVf-VE"
        for url in ["https://www.youtube.com/watch?v=\(id)&t=20", "https://youtu.be/\(id)",
                    "https://m.youtube.com/watch?v=\(id)", "https://youtube.com/shorts/\(id)"] {
            let reference = try YouTubeVideoReference(url)
            precondition(reference.id == id)
        }
        for bad in ["https://youtube.com.evil.example/watch?v=\(id)", "https://user:pass@youtube.com/watch?v=\(id)",
                    "file:///tmp/video", "https://youtube.com/watch?v=abc", "https://youtube.com:8443/watch?v=\(id)",
                    "https://example.org/\(id)"] {
            precondition((try? YouTubeVideoReference(bad)) == nil)
        }
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:03.000 align:start position:0%
        <c>Hello &amp; welcome.</c>

        00:00:02.500 --> 00:00:05.000
        A second sentence.

        00:00:07.000 --> 00:00:08.000
        Final.
        """
        let cues = try VideoSubtitleTimeline.parse(Data(vtt.utf8))
        precondition(cues.count == 3 && cues[0].source == "Hello & welcome.")
        precondition(cues[0].end == 2.5)
        for (time, expected) in [(0.0, nil), (1.0, 0), (2.49, 0), (2.5, 1), (5.0, nil), (7.5, 2), (1.5, 0)] as [(Double, Int?)] {
            precondition(VideoSubtitleTimeline.activeCue(in: cues, at: time)?.id == expected)
        }
        precondition(VideoSubtitleTimeline.activeCue(in: cues, at: .nan) == nil)
        let srt = VideoSubtitleTimeline.srt(cues)
        let roundTrip = try VideoSubtitleTimeline.parse(Data(srt.utf8))
        precondition(roundTrip == cues)
        playbackCaptionChecks()
        let rolling = """
        WEBVTT

        00:00:01.000 --> 00:00:02.000
        Hello<00:00:01.500><c> everyone</c>

        00:00:02.000 --> 00:00:02.010
        Hello everyone

        00:00:02.010 --> 00:00:03.000
        Hello everyone
        Welcome<00:00:02.500><c> back</c>
        """
        let rolled = try VideoSubtitleTimeline.parse(Data(rolling.utf8))
        precondition(rolled.map(\.source) == ["Hello everyone", "Welcome back"])
        let duplicate = VideoSubtitleTimeline.normalized([
            .init(id: 0, start: 0, end: 2, source: "same"), .init(id: 1, start: 1, end: 3, source: "same")])
        precondition(duplicate.count == 1 && duplicate[0].end == 3)
        let silence = VideoSpeechSegmentation.ranges(energies: Array(repeating: 0, count: 500), frameDuration: 0.02, duration: 10)
        precondition(silence.isEmpty)
        let continuous = VideoSpeechSegmentation.ranges(energies: Array(repeating: 0.1, count: 2_000), frameDuration: 0.02, duration: 40)
        precondition(continuous.count == 3)
        for (index, interval) in continuous.enumerated() {
            precondition(interval.lowerBound >= 0 && interval.upperBound <= 40 && interval.upperBound - interval.lowerBound <= 15.03)
            if index > 0 { precondition(interval.lowerBound >= continuous[index - 1].upperBound) }
        }
        let paused = VideoSpeechSegmentation.ranges(energies: Array(repeating: 0.1, count: 40) + Array(repeating: 0, count: 50) + Array(repeating: 0.1, count: 40), frameDuration: 0.02, duration: 2.6)
        precondition(paused.count == 2 && paused[0].upperBound < paused[1].lowerBound)
        var speechProbabilities = [Float](repeating: 0.05, count: 4_000)
        speechProbabilities.replaceSubrange(3_600..<3_620, with: repeatElement(0.95, count: 20))
        speechProbabilities.replaceSubrange(3_815..<3_835, with: repeatElement(0.95, count: 20))
        let measuredSpeech = VideoSpeechSegmentation.ranges(probabilities: speechProbabilities, frameDuration: 0.032, duration: 128)
        precondition(measuredSpeech == [115.2...115.84, 122.08...122.72])
        precondition(!measuredSpeech.contains { $0.contains(118) })
        let sustainedSpeech = VideoSpeechSegmentation.ranges(probabilities: Array(repeating: 0.9, count: 1_000), frameDuration: 0.032, duration: 32)
        precondition(sustainedSpeech.count == 3 && sustainedSpeech.last?.upperBound == 32)
        for (first, second) in zip(sustainedSpeech, sustainedSpeech.dropFirst()) {
            precondition(first.upperBound == second.lowerBound && first.upperBound - first.lowerBound <= 15)
        }
        try await progressiveChecks()
        try await sourceReviewChecks()
        try await repeatedBrandReviewChecks()
        try await advancedReviewChecks()
        try await advancedAudioReviewChecks()
        timedReviewOverlapChecks()
        if CommandLine.arguments.count > 1 {
            let real = try VideoSubtitleTimeline.parse(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
            precondition(!real.isEmpty)
            print("PASS public YouTube VTT: \(real.count) timed cues")
        }
        print("PASS YouTube URL validation, VTT/SRT parsing, overlap normalization, backward/forward seek, subtitle gaps, silence and bounded speech ranges")
    }

    @MainActor
    static func sourceReviewChecks() async throws {
        enum SimulatedFailure: Error { case interrupted }
        struct Line: Decodable { let index: Int; let text: String; let editable: Bool }
        struct Request: Decodable { let videoTitle: String; let lines: [Line] }
        let phrases = ["試乗車には4駆と2駆モデルがあります。", "肉モデルを試乗しました。BMの話をします。", "出力は150kWです。",
                       "肉料理と鶏肉料理を選びました。"] + Array(repeating: "試乗の感想を話します。", count: 8)
        let initial = VideoSubtitleDocument(videoID: "M7lc1UVf-VE", title: "BMW の試乗レビュー", sourceLanguage: "ja-JP",
            targetLanguage: "zh-CN", provider: "openAI", input: "openAI",
            cues: phrases.enumerated().map { index, text in
                .init(id: index * 2, start: Double(index * 3), end: Double(index * 3 + 2),
                      source: text, translation: "已有译文 \(index)")
            }, completed: true)
        // Legacy cache files have no review checkpoint.
        let oldCache = try JSONEncoder().encode(initial)
        let decoded = try JSONDecoder().decode(VideoSubtitleDocument.self, from: oldCache)
        precondition(decoded.reviewProgress == nil)

        let response = """
        {"corrections":[
          {"index":1,"original":"肉","replacement":"2駆","evidenceIndex":0,"evidence":"4駆と2駆モデル"},
          {"index":1,"original":"BM","replacement":"BMW","evidenceIndex":null,"evidence":"BMW"},
          {"index":2,"original":"150kW","replacement":"160kW","evidenceIndex":0,"evidence":"4駆と2駆モデル"},
          {"index":3,"original":"肉","replacement":"2駆","evidenceIndex":0,"evidence":"4駆と2駆モデル"},
          {"index":10,"original":"試乗","replacement":"試作","evidenceIndex":0,"evidence":"4駆と2駆モデル"}
        ]}
        """
        var saved = decoded
        var translated: [String] = []
        var requests = 0
        do {
            try await VideoSubtitleReviewPipeline.run(document: decoded) { batch in
                requests += 1
                let payload = try JSONDecoder().decode(Request.self, from: JSONEncoder().encode(batch))
                precondition(payload.videoTitle == "BMW の試乗レビュー")
                if requests > 1 {
                    precondition(payload.lines.first?.index == 7 && payload.lines.first?.editable == false)
                    throw SimulatedFailure.interrupted
                }
                precondition(payload.lines.count == 12 && payload.lines.filter(\.editable).count == 10)
                return response
            } translate: { context in
                precondition(context.videoTitle == initial.title && context.preceding == [phrases[0]])
                precondition(context.following.first == phrases[2])
                translated.append(context.source)
                return "试驾了两驱车型。聊一下宝马。"
            } commit: { document in saved = document }
            preconditionFailure("Expected interruption after one committed batch")
        } catch SimulatedFailure.interrupted { }

        precondition(translated == ["2駆モデルを試乗しました。BMWの話をします。"])
        precondition(saved.reviewProgress == .init(nextCue: 10, correctedCues: 1))
        precondition(saved.cues[1].source == translated[0] && saved.cues[1].translation == "试驾了两驱车型。聊一下宝马。")
        precondition(saved.cues[2...] == initial.cues[2...])
        precondition(saved.cues.map(\.id) == initial.cues.map(\.id))
        precondition(saved.cues.map(\.start) == initial.cues.map(\.start))
        precondition(saved.cues.map(\.end) == initial.cues.map(\.end))
        precondition(VideoSubtitleTimeline.srt(saved.cues).contains("2駆モデルを試乗しました。\n试驾了两驱车型。"))

        let resumed = try JSONDecoder().decode(VideoSubtitleDocument.self, from: JSONEncoder().encode(saved))
        try await VideoSubtitleReviewPipeline.run(document: resumed) { batch in
            let payload = try JSONDecoder().decode(Request.self, from: JSONEncoder().encode(batch))
            precondition(payload.lines.filter(\.editable).map(\.index) == [10, 11])
            return "{\"corrections\":[]}"
        } translate: { _ in
            preconditionFailure("Unchanged captions must not be translated again")
        } commit: { document in saved = document }
        precondition(saved.reviewProgress == .init(nextCue: 12, correctedCues: 1))
        try await VideoSubtitleReviewPipeline.run(document: saved) { _ in
            preconditionFailure("A finished cache must not request a second review")
        } translate: { _ in
            preconditionFailure("A finished cache must not request translation")
        } commit: { _ in
            preconditionFailure("A finished cache must not be written again")
        }

        do {
            try await VideoSubtitleReviewPipeline.run(document: initial) { _ in response } translate: { _ in "" } commit: { _ in
                preconditionFailure("Do not commit a correction without its replacement translation")
            }
            preconditionFailure("Expected an empty translation error")
        } catch VideoSubtitleReviewError.emptyTranslation { }
        print("PASS preceding context corrections, changed-cue translation, original timings, legacy cache and review resume")
    }

    @MainActor
    static func repeatedBrandReviewChecks() async throws {
        let initial = VideoSubtitleDocument(videoID: "M7lc1UVf-VE", title: "トヨタとBMWの比較",
            sourceLanguage: "ja-JP", targetLanguage: "zh-CN", provider: "openAI", input: "openAI", cues: [
                .init(id: 1, start: 0, end: 4, source: "BMWとBMを比較。", translation: "旧译文", speechWords: [
                    .init(text: "BMWと", start: 0, end: 1),
                    .init(text: "BM", start: 2, end: 2.5),
                    .init(text: "を比較", start: 2.5, end: 4)
                ]),
                .init(id: 2, start: 4, end: 8, source: "BFはFRと違う。", translation: "旧译文"),
                .init(id: 3, start: 8, end: 12, source: "bfはタイヤ、bfは自動車。", translation: "旧译文")
            ], completed: true)
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(initial)) as! [String: Any]
        old["reviewProgress"] = ["mode": "standard", "nextCue": 3, "correctedCues": 0]
        let legacy = try JSONDecoder().decode(VideoSubtitleDocument.self, from: JSONSerialization.data(withJSONObject: old))
        precondition(legacy.reviewCheckpoint(for: .standard) == nil)

        var saved = legacy
        let response = """
        {"corrections":[
          {"index":0,"original":"BM","replacement":"BMW","evidenceIndex":0,"evidence":"BMW"},
          {"index":1,"original":"BF","replacement":"BMW","evidenceIndex":null,"evidence":"BMW"},
          {"index":2,"original":"bf","replacement":"BMW","evidenceIndex":null,"evidence":"BMW"},
          {"index":2,"original":"bf","replacement":"BMW","evidenceIndex":null,"evidence":"BMW","occurrence":5},
          {"index":2,"original":"bf","replacement":"BMW","evidenceIndex":null,"evidence":"BMW","occurrence":2}
        ]}
        """
        try await VideoSubtitleReviewPipeline.run(document: legacy) { _ in response } translate: { context in
            "译文 \(context.source)"
        } commit: { saved = $0 }
        precondition(saved.cues.map(\.source) == ["BMWとBMWを比較。", "BMWはFRと違う。", "bfはタイヤ、BMWは自動車。"])
        precondition(saved.cues.allSatisfy { $0.translation == "译文 \($0.source)" })
        precondition(saved.cues[0].speechWords?[1] == .init(text: "BMW", start: 2, end: 2.5))
        precondition(saved.cues.map(\.start) == initial.cues.map(\.start))
        precondition(saved.cues.map(\.end) == initial.cues.map(\.end))
        precondition(saved.reviewCheckpoint(for: .standard)?.nextCue == 3)
        print("PASS standalone BM, BF and lowercase aliases, selective repeated edits, anchored word timing and review migration")
    }

    @MainActor
    static func advancedReviewChecks() async throws {
        struct Line: Decodable { let index: Int; let text: String; let editable: Bool }
        struct Request: Decodable { let lines: [Line] }
        enum SimulatedFailure: Error { case stopped }
        let phrases = ["地域を再起動します。 予算は150億円です。", "その土台を固めます。 計画は後で発表します。",
                       "地域経済を支える政策を進めます。", "引き続き皆さんのご協力をお願いします。"]
        let initial = VideoSubtitleDocument(videoID: "M7lc1UVf-VE", title: "地方創生に関する演説", sourceLanguage: "ja-JP",
            targetLanguage: "zh-CN", provider: "openAI", input: "openAI",
            cues: phrases.enumerated().map { index, phrase in
                .init(id: index, start: Double(index * 5), end: Double(index * 5 + 5),
                      source: phrase, translation: "旧译文 \(index)")
            }, completed: true, reviewProgress: .init(nextCue: 4, correctedCues: 0))
        var saved = initial
        var requests = 0
        do {
            try await VideoSubtitleReviewPipeline.run(document: initial, mode: .advanced) { batch in
                requests += 1
                let request = try JSONDecoder().decode(Request.self, from: JSONEncoder().encode(batch))
                precondition(batch.mode == .advanced)
                if requests > 1 {
                    precondition(request.lines.filter(\.editable).map(\.text) == [phrases[3]])
                    throw SimulatedFailure.stopped
                }
                precondition(request.lines.filter(\.editable).map(\.text) == [
                    "地域を再起動します。", "予算は150億円です。", "その土台を固めます。", "計画は後で発表します。", phrases[2]
                ])
                return """
                {"corrections":[
                  {"index":0,"original":"地域を再起動します。","replacement":"地域を再興します。","evidenceIndex":4,"evidence":"地域経済を支える政策","scope":"sentence","confidence":"high"},
                  {"index":1,"original":"予算は150億円です。","replacement":"予算は160億円です。","evidenceIndex":4,"evidence":"地域経済を支える政策","scope":"sentence","confidence":"high"},
                  {"index":2,"original":"その土台を固めます。","replacement":"地域経済の基盤を整えます。","evidenceIndex":4,"evidence":"地域経済を支える政策","scope":"meaning","confidence":"high"},
                  {"index":3,"original":"計画は後で発表します。","replacement":"計画は取りやめます。","evidenceIndex":4,"evidence":"地域経済を支える政策","scope":"sentence","confidence":"low"}
                ]}
                """
            } audioEvidence: { range in
                .init(text: range.start == 0 ? "地域を再興します。予算は150億円です。" : "その土台を固めます。",
                      clipRange: range)
            } translate: { context in
                if context.source.hasPrefix("地域を再興") { return "振兴地方。预算为150亿日元。" }
                precondition(context.source == phrases[1] && context.interpretations.first?.meaning == "地域経済の基盤を整えます。")
                precondition(context.preceding.first == "地域を再興します。 予算は150億円です。")
                return "我们将夯实地方经济的基础。计划稍后公布。"
            } commit: { saved = $0 }
            preconditionFailure("Expected interruption between advanced review batches")
        } catch SimulatedFailure.stopped { }
        precondition(saved.reviewProgress == .init(nextCue: 3, correctedCues: 2, mode: .advanced))
        precondition(saved.cues[0].source == "地域を再興します。 予算は150億円です。")
        precondition(saved.cues[1].source == initial.cues[1].source && saved.cues[1].translation != initial.cues[1].translation)
        precondition(saved.cues[2...] == initial.cues[2...])
        let resumed = try JSONDecoder().decode(VideoSubtitleDocument.self, from: JSONEncoder().encode(saved))
        try await VideoSubtitleReviewPipeline.run(document: resumed, mode: .advanced) { batch in
            let request = try JSONDecoder().decode(Request.self, from: JSONEncoder().encode(batch))
            precondition(request.lines.filter(\.editable).map(\.text) == [phrases[3]])
            return "{\"corrections\":[]}"
        } translate: { _ in
            preconditionFailure("Unchanged captions must not be translated again")
        } commit: { saved = $0 }
        precondition(saved.reviewProgress == .init(nextCue: 4, correctedCues: 2, mode: .advanced))
        precondition(saved.reviewCheckpoint(for: .standard) == saved.reviewProgress)
        print("PASS per-sentence review, supported meaning, number preservation, low confidence and advanced resume")
    }

    @MainActor
    static func advancedAudioReviewChecks() async throws {
        let cues: [VideoSubtitleCue] = [
            .init(id: 0, start: 73.950, end: 74.860, source: "フェンダーのコーナー、", translation: "翼子板的边角，"),
            .init(id: 1, start: 74.860, end: 77.830, source: "明太上端、非認性からいって、", translation: "明太上端、非识别性来说，", speechWords: [
                .init(text: "明太", start: 74.860, end: 75.40),
                .init(text: "上端", start: 75.40, end: 76),
                .init(text: "非認性", start: 76.25, end: 76.85),
                .init(text: "からいって", start: 76.85, end: 77.830)
            ]),
            .init(id: 2, start: 90, end: 94, source: "BMWとBFを比較。", translation: "比较 BMW 和 BF。", speechWords: [
                .init(text: "BMW", start: 90, end: 90.45),
                .init(text: "と", start: 90.45, end: 90.65),
                .init(text: "BF", start: 92, end: 92.45),
                .init(text: "を比較", start: 92.45, end: 94)
            ]),
            .init(id: 3, start: 664.120, end: 665.680, source: "BMの場合は、", translation: "说到 BM，")
        ]
        let initial = VideoSubtitleDocument(videoID: "M7lc1UVf-VE", title: "BMW の試乗",
            sourceLanguage: "ja-JP", targetLanguage: "zh-CN", provider: "index", input: "nemotron",
            cues: cues, completed: true)
        var priorReview = initial
        let oldCheckpoint = #"{"nextCue":4,"correctedCues":0,"mode":"advanced","revision":5,"unconfirmedEdits":1}"#
        priorReview.reviewProgress = try JSONDecoder().decode(VideoSubtitleReviewProgress.self, from: Data(oldCheckpoint.utf8))
        precondition(priorReview.reviewCheckpoint(for: .advanced) == nil)
        precondition(priorReview.reviewCheckpoint(for: .standard)?.nextCue == cues.count)
        var saved = initial
        var requests: [VideoAudioRange] = []
        var translated: [String] = []
        var batchCount = 0
        try await VideoSubtitleReviewPipeline.run(document: initial, mode: .advanced) { _ in
            batchCount += 1
            if batchCount == 1 {
                return """
                {"corrections":[
                  {"index":1,"original":"明太上端","replacement":"メーター両端","evidenceIndex":0,"evidence":"フェンダーのコーナー"},
                  {"index":1,"original":"非認性","replacement":"視認性","evidenceIndex":0,"evidence":"フェンダーのコーナー"},
                  {"index":2,"original":"BF","replacement":"BMW","evidenceIndex":null,"evidence":"BMW"}
                ]}
                """
            }
            return """
            {"corrections":[
              {"index":3,"original":"BM","replacement":"BMW","evidenceIndex":null,"evidence":"BMW"}
            ]}
            """
        } audioEvidence: { range in
            requests.append(range)
            switch range.start {
            case 74.860: return .init(text: "メーター両端", clipRange: range)
            case 76.25: return .init(text: "視認性", clipRange: range)
            case 92: return .init(text: "BF", clipRange: range)
            default: return .init(text: "BMWの場合は、", clipRange: range)
            }
        } translate: { context in
            translated.append(context.source)
            return context.source.contains("メーター")
                ? "仪表两端关系到能否看清前方。"
                : "就宝马而言，"
        } commit: { saved = $0 }
        precondition(requests == [.init(start: 74.860, end: 76), .init(start: 76.25, end: 76.85),
                                  .init(start: 92, end: 92.45), .init(start: 664.120, end: 665.680)])
        precondition(saved.cues[0] == cues[0] && saved.cues[2] == cues[2])
        precondition(translated == ["メーター両端、視認性からいって、", "BMWの場合は、"])
        precondition(saved.reviewProgress?.unconfirmedEdits == 1)
        precondition(saved.cues[1].speechWords?.first == .init(text: "メーター両端", start: 74.860, end: 76))
        precondition(saved.cues.map(\.start) == cues.map(\.start) && saved.cues.map(\.end) == cues.map(\.end))
        let parts = saved.cues.flatMap(VideoSubtitleTimeline.playbackParts)
        precondition(parts.allSatisfy { ($0.source + $0.translation).filter { !$0.isNewline }.count <= 26 })
        let exported = try VideoSubtitleTimeline.parse(Data(VideoSubtitleTimeline.srt(saved.cues).utf8))
        precondition(exported.count == parts.count)
        precondition(zip(exported, parts).allSatisfy { abs($0.start - $1.start) <= 0.0005 && abs($0.end - $1.end) <= 0.0005 })
        precondition(zip(exported, exported.dropFirst()).allSatisfy { $0.end <= $1.start })
        precondition(VideoSubtitleTimeline.activeCue(in: exported, at: 89) == nil)

        var untimed = initial
        untimed.cues[2].speechWords = nil
        try await VideoSubtitleReviewPipeline.run(document: untimed, mode: .advanced) { _ in
            #"{"corrections":[{"index":2,"original":"BF","replacement":"BMW","evidenceIndex":null,"evidence":"BMW"}]}"#
        } audioEvidence: { _ in
            preconditionFailure("A whole cue cannot identify an occurrence if BMW already appears elsewhere in it")
        } translate: { _ in
            preconditionFailure("Ambiguous source edits must not trigger translation")
        } commit: { checked in
            precondition(checked.cues == untimed.cues)
        }
        print("PASS selective audio review, meter correction, BMW confirmation, BF preservation, timestamps and bilingual 26-character SRT")
    }

    static func boundaryBMW() -> VideoSubtitleAudioReviewEvidence {
        .init(text: "がbmwの", words: [
            .init(text: "が", start: 663.040, end: 663.840),
            .init(text: "b", start: 663.840, end: 664.160),
            .init(text: "m", start: 664.160, end: 664.300),
            .init(text: "w", start: 664.300, end: 664.600),
            .init(text: "の", start: 664.600, end: 664.780)
        ])
    }

    static func timedReviewOverlapChecks() {
        let actual = VideoSubtitleAudioReviewCandidate(original: "BM", replacement: "BMW", start: 664.120, end: 665.680)
        precondition(VideoSubtitleAudioReview.confirms(actual, evidence: boundaryBMW()))

        let target = VideoSubtitleAudioReviewCandidate(original: "BF", replacement: "BMW", start: 10, end: 12)
        precondition(VideoSubtitleAudioReview.confirms(target, evidence: .init(text: "BMW", clipRange: .init(start: 10, end: 12))))
        precondition(!VideoSubtitleAudioReview.confirms(target, evidence: .init(text: "BMW")))
        precondition(!VideoSubtitleAudioReview.confirms(target, evidence: .init(text: "BMW", clipRange: .init(start: 9, end: 12))))
        precondition(!VideoSubtitleAudioReview.confirms(target, evidence: .init(text: "BMW BF", clipRange: .init(start: 10, end: 12))))
        for (start, end) in [(9.85, 9.99), (12.01, 12.15), (9.25, 10.25), (9.5, 10.5), (10.5, 10.5)] {
            let evidence = VideoSubtitleAudioReviewEvidence(text: "BMW", words: [.init(text: "BMW", start: start, end: end)])
            precondition(!VideoSubtitleAudioReview.confirms(target, evidence: evidence))
        }
        for other in ["BMW", "BF"] {
            let evidence = VideoSubtitleAudioReviewEvidence(text: "BMW " + other, words: [
                .init(text: "BMW", start: 10, end: 10.5),
                .init(text: other, start: 11, end: 11.5)
            ])
            precondition(!VideoSubtitleAudioReview.confirms(target, evidence: evidence))
        }
        print("PASS BMW with majority overlap, adjacent-only rejection, ties and conflicting matches")
    }

    static func playbackCaptionChecks() {
        let source = ["はい。", "そうです。", "次に進みます。", "どうぞ！", "ではまた。"]
        let translation = ["是的。", "对。", "接着往下讲。", "请吧！", "再见。"]
        var cue = VideoSubtitleCue(id: 0, start: 10, end: 11.5, source: source.joined(), translation: translation.joined())
        let parts = VideoSubtitleTimeline.playbackParts(for: cue)
        precondition(parts.map(\.source) == source && parts.map(\.translation) == translation)
        precondition(parts.first?.start == cue.start && parts.last?.end == cue.end)
        precondition(zip(parts, parts.dropFirst()).allSatisfy { $0.end == $1.start })
        let text = VideoSubtitleTimeline.srt([cue])
        precondition(parts.allSatisfy { text.contains($0.source + "\n" + $0.translation) })
        cue.translation = "这是一句完整的译文。"
        let unequal = VideoSubtitleTimeline.playbackParts(for: cue)
        precondition(unequal.count == 3 && unequal.map(\.source).joined() == cue.source)
        precondition(unequal.map(\.translation).joined() == cue.translation)
        precondition(unequal.allSatisfy { $0.source.filter { "。！".contains($0) }.count <= 2 })
        let english = "Dr. Smith tested the car at 1.5 mph. It stayed stable. The test ended."
        let englishCue = VideoSubtitleCue(id: 1, start: 12, end: 20, source: english)
        precondition(VideoSubtitleTimeline.playbackParts(for: englishCue).map(\.source) == [
            "Dr. Smith tested the car at 1.5 mph.", "It stayed stable.", "The test ended."
        ])
        print("PASS short bilingual sentences, misaligned sentence counts, abbreviation protection and shared SRT timing")
    }

    @MainActor
    static func progressiveChecks() async throws {
        enum SimulatedFailure: Error { case translation }
        let ranges = [VideoAudioRange(start: 0, end: 4), .init(start: 5, end: 8), .init(start: 9, end: 12)]
        var document = VideoSubtitleDocument(videoID: "M7lc1UVf-VE", title: "test", sourceLanguage: "ja-JP",
            targetLanguage: "zh-CN", provider: "index", input: "openAI", cues: [], audioProgress: .init(ranges: ranges))
        var requested: [Int] = []
        var events: [String] = []
        try await VideoSubtitleProgressivePipeline.run(ranges: ranges, from: 0) { index, _ in
            requested.append(index); events.append("request\(index)")
            if index == 1 {
                // The first complete translation must already be playable before later ASR requests.
                precondition(document.cues.first?.translation == "translated first")
                precondition(VideoSubtitleTimeline.activeCue(in: document.cues, at: 2)?.translation == "translated first")
            }
            return index == 1 ? " " : (index == 0 ? "first" : "last")
        } consume: { cue, done, _ in
            if var cue { cue.translation = "translated " + cue.source; document.cues.append(cue) }
            document.audioProgress?.nextRange = done
            events.append("delivered\(done)")
        }
        precondition(events == ["request0", "delivered1", "request1", "delivered2", "request2", "delivered3"])
        precondition(document.cues.map(\.id) == [0, 2] && document.audioProgress?.isRecognitionComplete == true)

        // Persist recognition before a failed translation; resuming must not upload that audio again.
        document.cues = []; document.audioProgress = .init(ranges: ranges); requested = []
        do {
            try await VideoSubtitleProgressivePipeline.run(ranges: ranges, from: 0) { index, _ in
                requested.append(index); return "phrase\(index)"
            } consume: { cue, done, _ in
                if let cue { document.cues.append(cue) }
                document.audioProgress?.nextRange = done
                throw SimulatedFailure.translation
            }
            preconditionFailure("Expected a translation failure")
        } catch SimulatedFailure.translation { }
        let cached = try JSONEncoder().encode(document)
        document = try JSONDecoder().decode(VideoSubtitleDocument.self, from: cached)
        precondition(document.completed == false && document.audioProgress?.nextRange == 1)
        document.cues[0].translation = "retried cached text"
        try await VideoSubtitleProgressivePipeline.run(ranges: ranges, from: document.audioProgress!.nextRange) { index, _ in
            requested.append(index); return "phrase\(index)"
        } consume: { cue, done, _ in
            if var cue { cue.translation = "translated"; document.cues.append(cue) }
            document.audioProgress?.nextRange = done
        }
        precondition(requested == [0, 1, 2] && document.cues.count == 3)
        precondition(document.cues[0].translation == "retried cached text")
        precondition(document.audioProgress?.isRecognitionComplete == true && !document.completed)

        // Old caches omit the new checkpoint and must remain fully recognized.
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(document)) as! [String: Any]
        old.removeValue(forKey: "audioProgress")
        let oldDocument = try JSONDecoder().decode(VideoSubtitleDocument.self, from: JSONSerialization.data(withJSONObject: old))
        precondition(oldDocument.audioProgress == nil && oldDocument.cues == document.cues)

        let cancelled = Task { @MainActor in
            var requests = 0
            do {
                try await VideoSubtitleProgressivePipeline.run(ranges: ranges, from: 0) { _, _ in
                    requests += 1; return "whole phrase"
                } consume: { _, _, _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                }
                preconditionFailure("Expected cancellation before the next audio request")
            } catch is CancellationError { }
            return requests
        }
        let requestCount = try await cancelled.value
        precondition(requestCount == 1)
        print("PASS progressive whole-phrase delivery, partial-cache checkpoints, resume without repeated ASR, legacy caches and cancellation")
    }

}
