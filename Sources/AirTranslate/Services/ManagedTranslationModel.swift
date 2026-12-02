import AppKit
import Darwin
import Foundation
import Observation

enum ManagedHyMT3 {
    static let name = "Hy-MT3-7B"
    static let modelID = "hy-mt3-7b"
    static let revision = "4447cb3fa166b0a9b7219fe942a7fa979ac46423"
    static let sha256 = "e08a5098918c6615e1a84fbe714637237bfdc832e17761bdde4bb65878eb17c9"
    static let runtimeSHA256 = "1851d7467a18c632bf720b7c99b2d32f181c51be6210e33e03ed6db8e8063660"
    static let bytes: Int64 = 5_145_531_232
    static let directory = URL.applicationSupportDirectory
        .appendingPathComponent("Wenyi/TranslationModels/Hy-MT3-7B", isDirectory: true)

    static func weight(in root: URL) -> URL { root.appendingPathComponent("Hy-MT3-7B-Q4_K_M.gguf") }
    static func server(in root: URL) -> URL { root.appendingPathComponent("llama-b12870/llama-server") }

    static func isInstalled(in root: URL = directory) -> Bool {
        guard let marker = try? Data(contentsOf: root.appendingPathComponent("ready.json")),
              let record = try? JSONSerialization.jsonObject(with: marker) as? [String: Any],
              record["revision"] as? String == revision, record["sha256"] as? String == sha256,
              record["runtimeSHA256"] as? String == runtimeSHA256,
              (try? weight(in: root).resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) == bytes,
              FileManager.default.isExecutableFile(atPath: server(in: root).path) else { return false }
        return true
    }
}

enum ManagedTranslationError: LocalizedError {
    case downloadRequired, runtimeUnavailable, launchFailed, shutdownFailed
    case localModelActive, modelLockUnavailable

    var errorDescription: String? {
        switch self {
        case .downloadRequired:
            AppText.ui("请先下载本地翻译模型 Hy-MT3-7B。", "Download Hy-MT3-7B before using it.", "先に Hy-MT3-7B をダウンロードしてください。")
        case .runtimeUnavailable:
            AppText.ui("应用缺少模型下载组件。", "The app is missing its model download component.", "モデルのダウンロード用コンポーネントがありません。")
        case .launchFailed:
            AppText.ui("Hy-MT3-7B 无法启动。请检查可用内存。", "Hy-MT3-7B could not start. Check available memory.", "Hy-MT3-7B を起動できませんでした。空きメモリを確認してください。")
        case .shutdownFailed:
            AppText.ui("Hy-MT3-7B 尚未退出。请稍后再启动本地模型。", "Hy-MT3-7B has not exited. Try starting the local model again in a moment.", "Hy-MT3-7B が終了していません。しばらく待ってからローカルモデルを起動してください。")
        case .localModelActive:
            AppText.ui("另一个本地模型任务仍在运行。请等它退出后继续。", "Another local model is still running. Wait for it to exit before continuing.", "別のローカルモデルが実行中です。終了してから続行してください。")
        case .modelLockUnavailable:
            AppText.ui("无法检查本地模型是否可以同时运行。请检查闻译模型目录的权限后重试。", "The local model lock is unavailable. Check permissions on the Wenyi model directory and try again.", "ローカルモデルのロックを利用できません。聞訳のモデルフォルダのアクセス権を確認してから再試行してください。")
        }
    }
}

/// Local text work and the 30B bridge take turns holding the same lock,
/// including across app instances.
final class ManagedTranslationModelLock: @unchecked Sendable {
    private let mutex = NSLock()
    private var descriptor: Int32

    init(directory: URL = ManagedASRRuntime.data) throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw ManagedTranslationError.modelLockUnavailable
        }
        let file = directory.appendingPathComponent(".nemotron-30b.lock")
        let fd = file.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        }
        guard fd >= 0 else { throw ManagedTranslationError.modelLockUnavailable }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let failure = errno
            _ = Darwin.close(fd)
            throw failure == EWOULDBLOCK ? ManagedTranslationError.localModelActive : .modelLockUnavailable
        }
        descriptor = fd
    }

    func release() {
        mutex.withLock {
            guard descriptor >= 0 else { return }
            _ = Darwin.close(descriptor)
            descriptor = -1
        }
    }

    deinit { release() }
}

@MainActor @Observable
final class ManagedTranslationModel {
    static let shared = ManagedTranslationModel()
    private(set) var installed = ManagedHyMT3.isInstalled()
    private(set) var isDownloading = false
    private(set) var progress: Double?
    private(set) var message = ""
    @ObservationIgnored private var job: ModelAssetOperation?
    @ObservationIgnored private var bytes = Data()
    @ObservationIgnored private var downloadError: String?

    func refresh() { installed = ManagedHyMT3.isInstalled() }

    func download() {
        guard !isDownloading else { return }
        refresh()
        guard !installed else { return }
        guard ManagedASRRuntime.available,
              FileManager.default.fileExists(atPath: ManagedASRRuntime.resources.appendingPathComponent("TranslationModels.py").path) else {
            message = ManagedTranslationError.runtimeUnavailable.localizedDescription
            return
        }
        isDownloading = true
        message = ""
        downloadError = nil
        bytes.removeAll()
        let operation = ModelAssetOperation(script: "TranslationModels.py")
        job = operation
        Task { [self] in
            defer { isDownloading = false; job = nil; progress = nil; refresh() }
            do {
                let status = try await Task.detached {
                    try operation.run(arguments: ["--root", ManagedHyMT3.directory.path]) { [weak self] chunk in
                        Task { @MainActor in self?.receive(chunk, from: operation) }
                    }
                }.value
                await Task.yield()
                if status != 0 {
                    message = downloadError ?? AppText.ui("下载未完成，请重试。", "Download incomplete. Try again.", "ダウンロードが完了しませんでした。再試行してください。")
                }
            } catch is CancellationError {
                message = AppText.ui("下载已取消，可以继续下载。", "Download cancelled. You can resume it.", "ダウンロードをキャンセルしました。再開できます。")
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func cancel() { job?.cancel() }

    private func receive(_ chunk: Data, from operation: ModelAssetOperation) {
        guard job === operation else { return }
        bytes.append(chunk)
        while let newline = bytes.firstIndex(of: 10) {
            let line = Data(bytes[..<newline])
            bytes.removeSubrange(...newline)
            guard let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if let text = event["message"] as? String {
                message = text
                if event["type"] as? String == "error" { downloadError = text }
            }
            if let total = event["total"] as? Double, total > 0, let completed = event["completed"] as? Double {
                progress = min(1, max(0, completed / total))
            } else { progress = nil }
        }
        if bytes.count > 16_384 { bytes.removeAll() }
    }
}

actor ManagedTranslationRuntime {
    static let shared = ManagedTranslationRuntime()
    struct Connection: Sendable {
        let baseURL: URL
        let apiKey: String?
    }
    private struct Launch {
        let connection: Connection
        let process: Process
        let observer: NSObjectProtocol
        let modelLock: ManagedTranslationModelLock
    }
    private var active: Launch?
    private var retiring: Launch?
    private var starting: Task<Connection, Error>?
    private var stopping: Task<Void, Error>?
    private let directory: URL

    init(directory: URL = ManagedHyMT3.directory) { self.directory = directory }

    func connection() async throws -> Connection {
        while let stopping { try await stopping.value }
        try Task.checkCancellation()
        guard ManagedHyMT3.isInstalled(in: directory) else { throw ManagedTranslationError.downloadRequired }
        if let active {
            if active.process.isRunning { return active.connection }
            NotificationCenter.default.removeObserver(active.observer)
            active.modelLock.release()
            self.active = nil
        }
        if starting == nil, retiring != nil {
            try await stopWhenIdle()
            return try await connection()
        }
        let task: Task<Connection, Error>
        if let starting {
            task = starting
        } else {
            task = Task {
                defer { starting = nil }
                return try await launch()
            }
            starting = task
        }
        let connection = try await task.value
        try Task.checkCancellation()
        guard stopping == nil else { throw CancellationError() }
        return connection
    }

    /// Call after the last operation using this model has released it.
    func stopWhenIdle() async throws {
        if let stopping { return try await stopping.value }
        guard active != nil || starting != nil || retiring != nil else { return }
        let task = Task {
            defer { stopping = nil }
            if let starting {
                starting.cancel()
                _ = await starting.result
            }
            if let active {
                retiring = active
                self.active = nil
            }
            try await finishRetiringWorker()
        }
        stopping = task
        try await task.value
    }

    private func finishRetiringWorker() async throws {
        guard let retiring else { return }
        let process = retiring.process
        let didExit = await Task {
            if process.isRunning { process.terminate() }
            let gracefulDeadline = ContinuousClock.now + .seconds(3)
            while process.isRunning, ContinuousClock.now < gracefulDeadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
            // Only signal the child this runtime launched. Keep its model lock
            // until it actually exits, including when graceful shutdown stalls.
            if process.isRunning { _ = Darwin.kill(process.processIdentifier, SIGKILL) }
            let forceDeadline = ContinuousClock.now + .seconds(2)
            while process.isRunning, ContinuousClock.now < forceDeadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
            return !process.isRunning
        }.value
        guard didExit else { throw ManagedTranslationError.shutdownFailed }
        NotificationCenter.default.removeObserver(retiring.observer)
        retiring.modelLock.release()
        self.retiring = nil
    }

    private func launch() async throws -> Connection {
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.timeoutIntervalForRequest = 1
        sessionConfig.connectionProxyDictionary = [:]
        let session = URLSession(configuration: sessionConfig)
        defer { session.invalidateAndCancel() }
        for gpu in [true, false] {
            try Task.checkCancellation()
            let port = Int.random(in: 17_000...57_000)
            let root = URL(string: "http://127.0.0.1:\(port)")!
            let token = UUID().uuidString + UUID().uuidString
            let credentials = FileManager.default.temporaryDirectory.appendingPathComponent("wenyi-hymt-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: credentials, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: credentials) }
            let key = credentials.appendingPathComponent("key")
            try Data(token.utf8).write(to: key)
            let process = Process()
            process.executableURL = ManagedHyMT3.server(in: directory)
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.arguments = ["--host", "127.0.0.1", "--port", String(port), "--api-key-file", key.path,
                "-m", ManagedHyMT3.weight(in: directory).path, "-a", ManagedHyMT3.modelID,
                "-c", "8192", "-np", "1", "-t", "8", "--fit", "off", "--no-webui"] +
                (gpu ? ["-ngl", "all"] : ["--device", "none", "-ngl", "0", "--no-kv-offload", "--no-op-offload"])
            let modelLock = try ManagedTranslationModelLock()
            process.terminationHandler = { _ in modelLock.release() }
            do {
                try process.run()
            } catch {
                modelLock.release()
                throw error
            }
            let observer = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                                  object: nil, queue: nil) { _ in
                if process.isRunning { process.terminate() }
            }
            let connection = Connection(baseURL: root.appendingPathComponent("v1"), apiKey: token)
            let worker = Launch(connection: connection, process: process, observer: observer, modelLock: modelLock)
            let deadline = ContinuousClock.now + .seconds(75)
            var request = URLRequest(url: root.appendingPathComponent("v1/models"))
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            while process.isRunning, ContinuousClock.now < deadline, !Task.isCancelled {
                if let (data, response) = try? await session.data(for: request),
                   (response as? HTTPURLResponse)?.statusCode == 200,
                   let records = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]],
                   records.contains(where: { $0["id"] as? String == ManagedHyMT3.modelID }),
                   process.isRunning, !Task.isCancelled {
                    active = worker
                    return connection
                }
                try? await Task.sleep(for: .milliseconds(350))
            }
            retiring = worker
            try await finishRetiringWorker()
            try Task.checkCancellation()
        }
        throw ManagedTranslationError.launchFailed
    }
}
