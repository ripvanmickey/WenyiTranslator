import Foundation
import Testing
@testable import AirTranslate

private final class ModelLifecycleMockProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var reply: (@Sendable (URLRequest) throws -> Data)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let reply = try #require(Self.reply)
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200,
                httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]))
            let data = try reply(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class ModelLifecycleFixture: @unchecked Sendable {
    static let hy = "hy-mt3-30b-a3b"
    static let qwen = "qwen/qwen3.8-27b"
    private let lock = NSLock()
    private var loadedModel: String?
    private var pendingUnload = false
    private var events: [String] = []

    var recordedEvents: [String] { lock.withLock { events } }

    func infer(using model: String) throws {
        try lock.withLock {
            try #require(loadedModel == nil || loadedModel == model)
            loadedModel = model
            events.append("infer \(model)")
        }
    }

    func respond(to request: URLRequest) throws -> Data {
        try lock.withLock {
            #expect(request.url?.host == "127.0.0.1")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key")
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/api/v1/models"):
                let loaded = loadedModel
                events.append("list \(loaded ?? "empty")")
                if pendingUnload {
                    // Acknowledge the unload before the model leaves the inventory.
                    pendingUnload = false
                    loadedModel = nil
                }
                let models = [Self.hy, Self.qwen].map { (model: String) -> [String: Any] in
                    ["key": model, "loaded_instances": loaded == model ? [["id": "\(model)-instance"]] : []]
                }
                return try JSONSerialization.data(withJSONObject: ["models": models])
            case ("POST", "/api/v1/models/unload"):
                let model = try #require(loadedModel)
                let body = try JSONDecoder().decode([String: String].self, from: Self.body(of: request))
                let id = try #require(body["instance_id"])
                try #require(id == "\(model)-instance")
                events.append("unload \(model)")
                pendingUnload = true
                return try JSONEncoder().encode(["instance_id": id])
            default:
                throw URLError(.badURL)
            }
        }
    }

    private static func body(of request: URLRequest) throws -> Data {
        if let data = request.httpBody { return data }
        let stream = try #require(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count < 0 { throw stream.streamError ?? URLError(.cannotDecodeRawData) }
            if count == 0 { return data }
            data.append(contentsOf: buffer.prefix(count))
        }
    }
}

@Suite(.serialized)
struct LocalModelCoordinatorTests {
    @Test func confirmsPreviousModelExitedBeforeSwitchAndReleasesLastModelAtJobEnd() async throws {
        let fixture = ModelLifecycleFixture()
        ModelLifecycleMockProtocol.reply = { try fixture.respond(to: $0) }
        defer { ModelLifecycleMockProtocol.reply = nil }
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [ModelLifecycleMockProtocol.self]
        let session = URLSession(configuration: sessionConfiguration)
        defer { session.invalidateAndCancel() }
        let modelData = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: modelData, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: modelData) }
        let coordinator = LocalModelCoordinator(lifecycle: LocalModelLifecycle(session: session), modelData: modelData)
        let hy = ModelLifecycleFixture.hy
        let qwen = ModelLifecycleFixture.qwen
        let translation = LocalTranslationConfiguration(enabled: true, baseURL: "http://127.0.0.1:1235/v1", modelID: hy)
        let review = LocalTranslationConfiguration(enabled: true, baseURL: "http://127.0.0.1:1235/v1", modelID: qwen)

        try await coordinator.withJob {
            try await coordinator.use(translation, apiKey: "fixture-key") { try fixture.infer(using: hy) }
            try await coordinator.use(translation, apiKey: "fixture-key") { try fixture.infer(using: hy) }
            try await coordinator.use(review, apiKey: "fixture-key") { try fixture.infer(using: qwen) }
        }

        #expect(fixture.recordedEvents == [
            "list empty", "infer \(hy)", "infer \(hy)",
            "list \(hy)", "unload \(hy)", "list \(hy)", "list empty",
            "list empty", "infer \(qwen)",
            "list \(qwen)", "unload \(qwen)", "list \(qwen)", "list empty"
        ])
    }
}
