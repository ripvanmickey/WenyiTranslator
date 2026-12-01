import Foundation
import Testing
import AirTranslateCore
@testable import AirTranslate

private final class LocalTranslationMockProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, data) = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code,
                httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

@Suite(.serialized)
struct LocalTranslationServiceTests {
    private func client() -> LocalTranslationService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LocalTranslationMockProtocol.self]
        return LocalTranslationService(session: URLSession(configuration: config))
    }
    private func config() -> LocalTranslationConfiguration {
        LocalTranslationConfiguration(enabled: true, baseURL: "http://localhost:1235/v1", modelID: "local/test")
    }

    private func requestBody(_ request: URLRequest) throws -> [String: Any] {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream, body.isEmpty {
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 4_096)
            while stream.hasBytesAvailable {
                let count = stream.read(&bytes, maxLength: bytes.count)
                guard count > 0 else { break }
                body.append(contentsOf: bytes.prefix(count))
            }
        }
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func indexReply(_ content: String) throws -> (Int, Data) {
        let event = ["choices": [["delta": ["content": content], "finish_reason": "stop"]]]
        let payload = try JSONSerialization.data(withJSONObject: event)
        return (200, Data("data: \(String(decoding: payload, as: UTF8.self))\n\n".utf8))
    }

    @Test func acceptsOnlyLocalV1Addresses() throws {
        for address in ["http://localhost:1235/v1", "http://127.0.0.1:1235/v1/", "http://[::1]:1235/v1"] {
            var config = config(); config.baseURL = address
            _ = try config.validatedBaseURL()
        }
        for address in ["https://example.com/v1", "http://localhost.evil.test/v1", "file:///v1", "http://localhost/v1?key=secret", "http://user:pass@localhost/v1", "http://localhost/v1/chat/completions"] {
            var config = config(); config.baseURL = address
            #expect(throws: LocalTranslationError.self) { try config.validatedBaseURL() }
        }
    }

    @Test func discoversModelIDsAndUsesOptionalLocalCredential() async throws {
        LocalTranslationMockProtocol.handler = { request in
            #expect(request.url?.absoluteString == "http://localhost:1235/v1/models")
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer local-secret")
            return (200, Data(#"{"data":[{"id":"qwen/b"},{"id":"qwen/a"},{"id":"qwen/b"}]}"#.utf8))
        }
        let models = try await client().models(configuration: config(), apiKey: "local-secret")
        #expect(models == ["qwen/a", "qwen/b"])
    }

    @Test func translatesWithoutLeakingReasoningIntoCaptions() async throws {
        LocalTranslationMockProtocol.handler = { request in
            #expect(request.url?.path == "/v1/chat/completions")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return (200, Data(#"{"choices":[{"message":{"content":"<think>private reasoning</think>今天天气很好。"},"finish_reason":"stop"}]}"#.utf8))
        }
        let result = try await client().translate("今日はいい天気です。", source: "ja-JP", target: "zh-CN", configuration: config())
        #expect(result == "今天天气很好。")
    }

    @Test func onlineIndexTranslatesOnlyTheCaptionUsingStructuredVideoContext() async throws {
        let caption = "この iX3 は静かです。"
        let title = "BMW iX3 試乗"
        let summary = "試乗レポート「iX3」"
        let context = VideoTranscriptionContext(title: title, summary: summary, keywords: ["BMW"])
        LocalTranslationMockProtocol.handler = { request in
            #expect(request.url?.host == "index-translate.bilibili.com")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let json = try requestBody(request)
            #expect(json["model"] as? String == LocalTranslationConfiguration.indexModelID)
            #expect(json["audio"] == nil)
            let messages = try #require(json["messages"] as? [[String: String]])
            let message = try #require(messages.first?["content"])
            let separator = try #require(message.range(of: "\n\n"))
            #expect(message[..<separator.lowerBound].contains("Translate only the caption field"))
            let payload = Data(message[separator.upperBound...].utf8)
            let fields = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
            #expect(fields["caption"] as? String == caption)
            #expect(fields["videoTitle"] as? String == title)
            #expect(fields["videoSummary"] as? String == summary)
            #expect(fields["videoKeywords"] as? [String] == ["BMW"])
            let events = #"data: {"choices":[{"delta":{"content":"这辆 iX3 很安静。"},"finish_reason":"stop"}]}"# + "\n\n"
            return (200, Data(events.utf8))
        }
        var configuration = config()
        configuration.onlineIndex = true
        let result = try await client().translate(caption, source: "ja-JP", target: "zh-CN",
            configuration: configuration, videoContext: context, asSingleCaption: true)
        #expect(result == "这辆 iX3 很安静。")
    }

    @Test func onlineIndexUnwrapsCaptionJSONBeforeDisplayingOrSavingIt() async throws {
        var configuration = config()
        configuration.onlineIndex = true
        let context = VideoTranscriptionContext(title: "GRMNカローラ試乗")
        for (reply, expected) in [
            (#"{"caption":"快乐"}"#, "快乐"),
            ("```json\n" + #"{"caption":"真开心。\n太好了。"}"# + "\n```", "真开心。\n太好了。")
        ] {
            LocalTranslationMockProtocol.handler = { _ in try indexReply(reply) }
            let result = try await client().translate("楽しい", source: "ja-JP", target: "zh-CN",
                configuration: configuration, videoContext: context, asSingleCaption: true)
            #expect(result == expected)
        }
    }

    @Test func onlineIndexRetriesCaptionFailuresWithoutVideoContext() async throws {
        let caption = "走りが"
        let context = VideoTranscriptionContext(title: "【走りは全く別物！】トヨタ GRMNカローラを試乗！",
            summary: "サーキットで通常モデルと比較します。", keywords: ["GRMNカローラ"])
        var configuration = config()
        configuration.onlineIndex = true
        for reply in [
            #"{"caption":"#,
            #"译文：{"caption":"驾驶感"}"#,
            #"{"caption":"驾驶感", "videoTitle":"试驾丰田 GRMN 卡罗拉"}"#,
            #"{"caption":"【驾驶体验截然不同！】试驾丰田GRMN卡罗拉！与常规车型对比后，发现其驾驶感让人瞬间心动！"}"#,
            caption
        ] {
            var requestCount = 0
            LocalTranslationMockProtocol.handler = { request in
                requestCount += 1
                let json = try requestBody(request)
                let messages = try #require(json["messages"] as? [[String: String]])
                let prompt = try #require(messages.first?["content"])
                let separator = try #require(prompt.range(of: "\n\n"))
                let payload = prompt[separator.upperBound...]
                if requestCount == 1 {
                    #expect(payload.contains("videoTitle"))
                    return try indexReply(reply)
                }
                #expect(payload == caption)
                #expect(!prompt.contains("GRMN"))
                return try indexReply("驾驶感")
            }
            let translated = try await client().translate(caption, source: "ja-JP", target: "zh-CN",
                configuration: configuration, videoContext: context, asSingleCaption: true)
            #expect(translated == "驾驶感")
            #expect(requestCount == 2)
        }
    }

    @Test func onlineIndexRejectsRecurringVideoMetadataEvenAfterCaptionOnlyRetry() async throws {
        let title = "今天来试驾丰田卡罗拉"
        let context = VideoTranscriptionContext(title: title)
        var configuration = config()
        configuration.onlineIndex = true
        LocalTranslationMockProtocol.handler = { _ in try indexReply(title) }
        do {
            _ = try await client().translate("走りが", source: "ja-JP", target: "zh-CN",
                configuration: configuration, videoContext: context, asSingleCaption: true)
            Issue.record("Expected a recurring metadata echo to be rejected")
        } catch LocalTranslationError.indexInvalidCaption {}
    }

    @Test func onlineIndexUsesGuidedRecoveryOnlyForMissingMediaCaptions() async throws {
        let caption = "逆にリアは二ミリ少なくしていうこと"
        let expected = "反过来，后部要少两毫米。"
        let context = VideoTranscriptionContext(title: "カローラ試乗")
        var configuration = config()
        configuration.onlineIndex = true
        for repair in [false, true] {
            var requestCount = 0
            LocalTranslationMockProtocol.handler = { request in
                requestCount += 1
                let json = try requestBody(request)
                let messages = try #require(json["messages"] as? [[String: String]])
                let prompt = try #require(messages.first?["content"])
                guard requestCount == 3 else { return try indexReply("反过来，リア要少两毫米。") }
                #expect(repair)
                #expect(json["model"] as? String == LocalTranslationConfiguration.indexModelID)
                #expect(prompt.contains("不要保留日语假名"))
                #expect(prompt.hasSuffix("\n\n" + caption))
                #expect(!prompt.contains("カローラ試乗"))
                return try indexReply(expected)
            }
            do {
                let result = try await client().translate(caption, source: "ja-JP", target: "zh-CN",
                    configuration: configuration, videoContext: context, asSingleCaption: true, recoverMissingMediaCaption: repair)
                #expect(repair && result == expected)
            } catch LocalTranslationError.indexWrongLanguage {
                #expect(!repair)
            }
            #expect(requestCount == (repair ? 3 : 2))
        }
    }

    @Test func onlineIndexMissingCaptionRecoveryDoesNotAcceptKanaOrRetryHTTPFailure() async throws {
        let caption = "逆にリアは二ミリ少なくしていうこと"
        var configuration = config()
        configuration.onlineIndex = true
        for rateLimited in [true, false] {
            var requestCount = 0
            LocalTranslationMockProtocol.handler = { _ in
                requestCount += 1
                if requestCount == 2 && rateLimited { return (429, Data()) }
                return try indexReply(caption)
            }
            do {
                _ = try await client().translate(caption, source: "ja-JP", target: "zh-CN",
                    configuration: configuration, asSingleCaption: true, recoverMissingMediaCaption: true)
                Issue.record("Expected an invalid reply or rate limit to be rejected")
            } catch LocalTranslationError.indexHTTP(429) {
                #expect(rateLimited)
            } catch LocalTranslationError.indexWrongLanguage {
                #expect(!rateLimited)
            }
            #expect(requestCount == (rateLimited ? 2 : 3))
        }
    }

    @Test func indexMetadataLengthCheckLeavesValidTextInOtherLanguagesAlone() {
        let translation = "Thank you so much for all your hard work today."
        #expect(!VideoCaptionTranslationInput.isSuspiciousIndexTranslation(translation, source: "お疲れ様",
            videoContext: VideoTranscriptionContext(title: "試乗レポート")))
    }

    @Test func rejectsHTTPFailureMalformedEmptyAndTruncatedOutput() async {
        for (status, body) in [
            (401, "credential failure"), (500, "server failure"), (200, "not json"),
            (200, #"{"choices":[{"message":{"content":""},"finish_reason":"stop"}]}"#),
            (200, #"{"choices":[{"message":{"content":"partial"},"finish_reason":"length"}]}"#),
            (200, #"{"choices":[{"message":{"content":"<think>unfinished"}}]}"#)
        ] {
            LocalTranslationMockProtocol.handler = { _ in (status, Data(body.utf8)) }
            await #expect(throws: LocalTranslationError.self) {
                try await client().translate("test", source: "ja-JP", target: "zh-CN", configuration: config())
            }
        }
    }

    @Test func rejectsMissingModelBeforeSendingRequest() async {
        var config = config(); config.modelID = "  "
        LocalTranslationMockProtocol.handler = { _ in Issue.record("Request must not be sent"); return (200, Data()) }
        await #expect(throws: LocalTranslationError.self) {
            try await client().translate("test", source: "ja-JP", target: "zh-CN", configuration: config)
        }
    }

    @Test func unpunctuatedJapaneseIsSplitWithoutLosingCharacters() {
        let text = String(repeating: "日本語の長い字幕", count: 70)
        let chunks = LocalTranslationService.captionChunks(text)
        #expect(chunks.count > 1)
        #expect(chunks.allSatisfy { $0.count <= 180 })
        #expect(chunks.joined() == text)
    }

    @Test func nativeQwenResponseExcludesReasoning() async throws {
        var config = config(); config.modelID = "qwen/local-test"
        LocalTranslationMockProtocol.handler = { request in
            #expect(request.url?.path == "/api/v1/chat")
            return (200, Data(#"{"output":[{"type":"reasoning","content":"private"},{"type":"message","content":"完整译文"}],"stats":{"total_output_tokens":8}}"#.utf8))
        }
        let result = try await client().translate("日文", source: "ja-JP", target: "zh-CN", configuration: config)
        #expect(result == "完整译文")
    }

    @Test func detailedModelLoadingFailureRetainsCauseAndRedactsCredential() async {
        var config = config(); config.modelID = "qwen/local-test"
        LocalTranslationMockProtocol.handler = { _ in
            (400, Data(#"{"error":{"message":"Failed to load model: context length below minimum; token local-secret"}}"#.utf8))
        }
        do {
            _ = try await client().translate("日文", source: "ja-JP", target: "zh-CN", configuration: config, apiKey: "local-secret")
            Issue.record("Expected model loading failure")
        } catch let error as LocalTranslationError {
            #expect(error.httpStatus == 400)
            #expect(error.localizedDescription.contains("context length"))
            #expect(!error.localizedDescription.contains("local-secret"))
        } catch { Issue.record("Unexpected error: \(error)") }
    }

    @Test func configurationPersistsWithoutCredentials() throws {
        let config = config()
        let data = try JSONEncoder().encode(config)
        #expect(try JSONDecoder().decode(LocalTranslationConfiguration.self, from: data) == config)
        #expect(!String(decoding: data, as: UTF8.self).contains("apiKey"))
    }
}
