import Foundation

enum LocalModelLifecycleError: LocalizedError {
    case invalidEndpoint
    case invalidInventory
    case connectionUnavailable
    case unavailable(Int)
    case modelNotListed(String)
    case alreadyLoaded(String)
    case unloadUnconfirmed(String)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            InterfaceLocalization.ui("无法管理此本地模型服务。", "This local model endpoint cannot be managed.", "このローカルモデルサービスは管理できません。")
        case .invalidInventory:
            InterfaceLocalization.ui("无法确认本地服务中已加载的模型，任务已暂停。", "The loaded models could not be verified. The task is paused.", "ロード中のモデルを確認できないため、処理を一時停止しました。")
        case .connectionUnavailable:
            InterfaceLocalization.ui("无法连接本地模型服务来确认模型状态，任务已暂停。", "The local server could not be reached to verify model state. The task is paused.", "モデルの状態を確認できないため、処理を一時停止しました。ローカルサービスの接続を確認してください。")
        case let .unavailable(status):
            InterfaceLocalization.ui("本地模型管理返回 HTTP \(status)，任务已暂停。请检查服务和密钥权限。", "Local model management returned HTTP \(status). The task is paused. Check the server and API key permissions.", "モデル管理が HTTP \(status) を返したため、処理を一時停止しました。サービスとキーの権限を確認してください。")
        case let .modelNotListed(model):
            InterfaceLocalization.ui("无法在本地服务中确认模型「\(model)」。请重新读取模型列表后再试。", "Model “\(model)” could not be verified. Refresh the model list and try again.", "モデル「\(model)」を確認できません。モデル一覧を更新して再試行してください。")
        case let .alreadyLoaded(models):
            InterfaceLocalization.ui("本地服务仍加载了「\(models)」。请先在服务中卸载后再继续。", "The local server still has “\(models)” loaded. Unload them there before continuing.", "ローカルサービスに「\(models)」がロードされています。アンロードしてから続行してください。")
        case let .unloadUnconfirmed(model):
            InterfaceLocalization.ui("无法确认「\(model)」已卸载，任务已暂停。", "The unload of “\(model)” could not be verified. The task is paused.", "「\(model)」のアンロードを確認できないため、処理を一時停止しました。")
        }
    }
}

/// The caller keeps a lease across work that uses the same model and serializes switches.
/// A lease owns only the selected model instances that appeared during that work.
struct LocalModelLifecycle: Sendable {
    static let shared = LocalModelLifecycle()

    struct Lease: Sendable {
        fileprivate let collectionURL: URL
        fileprivate let apiKey: String?
        fileprivate let modelID: String
        fileprivate let modelKey: String
        fileprivate let existingInstances: Set<String>
    }

    private struct Inventory: Decodable {
        struct Model: Decodable {
            struct Instance: Decodable { let id: String }

            let key: String
            let loadedInstances: [Instance]

            enum CodingKeys: String, CodingKey {
                case key
                case loadedInstances = "loaded_instances"
            }
        }

        let models: [Model]

        var loaded: [LoadedInstance] {
            models.flatMap { model in
                model.loadedInstances.map { LoadedInstance(modelKey: model.key, id: $0.id) }
            }
        }
    }

    private struct LoadedInstance {
        let modelKey: String
        let id: String
    }

    private struct UnloadedInstance: Decodable {
        let instanceID: String

        enum CodingKeys: String, CodingKey { case instanceID = "instance_id" }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.connectionProxyDictionary = [:]
            config.httpShouldSetCookies = false
            config.urlCredentialStorage = nil
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 12
            self.session = URLSession(configuration: config)
        }
    }

    func prepare(modelID: String, baseURL: URL, apiKey: String?) async throws -> Lease? {
        let collection = try Self.collectionURL(for: baseURL)
        guard let inventory = try await inventory(at: collection, apiKey: apiKey, allowUnsupported: true) else {
            return nil
        }
        let loaded = inventory.loaded
        // A downloaded model's key can refer to a different instance than its
        // loaded alias. Using the key could cause the server to load it again.
        let conflicts = loaded.filter { $0.id != modelID }
        if !conflicts.isEmpty {
            let names = conflicts.prefix(4).map { String($0.id.prefix(80)) }.joined(separator: "、")
            throw LocalModelLifecycleError.alreadyLoaded(names)
        }
        guard let selected = inventory.models.first(where: { $0.loadedInstances.contains { $0.id == modelID } }) ??
            inventory.models.first(where: { $0.key == modelID }) else {
            throw LocalModelLifecycleError.modelNotListed(String(modelID.prefix(80)))
        }
        return Lease(collectionURL: collection, apiKey: apiKey, modelID: modelID, modelKey: selected.key,
                     existingInstances: Set(loaded.map(\.id)))
    }

    func release(_ lease: Lease, waitForPendingLoad: Bool = false) async throws {
        let clock = ContinuousClock()
        let settleUntil = clock.now + .seconds(waitForPendingLoad ? 3 : 0)
        let deadline = clock.now + .seconds(12)
        var requested = Set<String>()
        while true {
            guard let inventory = try await inventory(at: lease.collectionURL, apiKey: lease.apiKey) else {
                throw LocalModelLifecycleError.invalidInventory
            }
            let owned = inventory.loaded.filter {
                ($0.modelKey == lease.modelKey || $0.id == lease.modelID) && !lease.existingInstances.contains($0.id)
            }
            if owned.isEmpty, clock.now >= settleUntil { return }
            guard clock.now < deadline else {
                throw LocalModelLifecycleError.unloadUnconfirmed(String(lease.modelID.prefix(80)))
            }
            requested.formIntersection(owned.map(\.id))
            for instance in owned where !requested.contains(instance.id) {
                try await unload(instance.id, at: lease.collectionURL, apiKey: lease.apiKey)
                requested.insert(instance.id)
            }
            try await clock.sleep(for: .milliseconds(150))
        }
    }

    private static func collectionURL(for baseURL: URL) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              ["localhost", "127.0.0.1", "[::1]", "::1"].contains(components.host?.lowercased() ?? ""),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              ["/v1", "/v1/"].contains(components.path),
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            throw LocalModelLifecycleError.invalidEndpoint
        }
        components.path = "/api/v1/models"
        guard let url = components.url else { throw LocalModelLifecycleError.invalidEndpoint }
        return url
    }

    private func inventory(at url: URL, apiKey: String?, allowUnsupported: Bool = false) async throws -> Inventory? {
        let request = try Self.request(url, apiKey: apiKey)
        let (data, status) = try await send(request)
        if allowUnsupported, [404, 405, 501].contains(status) { return nil }
        guard (200..<300).contains(status) else { throw LocalModelLifecycleError.unavailable(status) }
        guard data.count <= 4_000_000, let result = try? JSONDecoder().decode(Inventory.self, from: data),
              result.models.allSatisfy({ Self.validIdentifier($0.key) }) else {
            throw LocalModelLifecycleError.invalidInventory
        }
        let ids = result.loaded.map(\.id)
        guard ids.allSatisfy(Self.validIdentifier), Set(ids).count == ids.count else {
            throw LocalModelLifecycleError.invalidInventory
        }
        return result
    }

    private func unload(_ id: String, at url: URL, apiKey: String?) async throws {
        var request = try Self.request(url.appendingPathComponent("unload"), apiKey: apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["instance_id": id])
        let (data, status) = try await send(request)
        if status == 404, let current = try await inventory(at: url, apiKey: apiKey),
           !current.loaded.contains(where: { $0.id == id }) { return }
        guard (200..<300).contains(status) else { throw LocalModelLifecycleError.unavailable(status) }
        guard data.count <= 8_192, let result = try? JSONDecoder().decode(UnloadedInstance.self, from: data),
              result.instanceID == id else { throw LocalModelLifecycleError.invalidInventory }
    }

    private static func validIdentifier(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 1_024 &&
            !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }

    private static func request(_ url: URL, apiKey: String?) throws -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            guard !key.contains(where: \.isNewline) else { throw LocalModelLifecycleError.invalidEndpoint }
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request, delegate: NoRedirect())
        } catch {
            try Task.checkCancellation()
            throw LocalModelLifecycleError.connectionUnavailable
        }
        guard let response = response as? HTTPURLResponse else { throw LocalModelLifecycleError.invalidInventory }
        return (data, response.statusCode)
    }
}
