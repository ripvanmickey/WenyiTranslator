import Foundation

actor LocalModelCoordinator {
    static let shared = LocalModelCoordinator()

    @TaskLocal private static var jobID: UUID?

    private enum Model: Equatable {
        case managed
        case server(URL, String)
    }

    private struct Resident {
        let owner: UUID
        let model: Model
        let lease: LocalModelLifecycle.Lease?
        let executionLock: ManagedTranslationModelLock?
        var interrupted = false
        var releasing = false
    }

    private let lifecycle: LocalModelLifecycle
    private let modelData: URL
    private let stopManaged: @Sendable () async throws -> Void
    private var resident: Resident?
    private var locked = false
    private var waiters: [(UUID, CheckedContinuation<Void, Error>)] = []

    init(lifecycle: LocalModelLifecycle = .shared, modelData: URL = ManagedASRRuntime.data,
         stopManaged: @escaping @Sendable () async throws -> Void = { try await ManagedTranslationRuntime.shared.stopWhenIdle() }) {
        self.lifecycle = lifecycle
        self.modelData = modelData
        self.stopManaged = stopManaged
    }

    func withJob<Output>(isolation: isolated (any Actor)? = #isolation,
                         _ operation: () async throws -> Output) async throws -> Output {
        if Self.jobID != nil { return try await operation() }
        let owner = UUID()
        let result: Result<Output, Error>
        do {
            result = .success(try await Self.$jobID.withValue(owner, operation: operation, isolation: isolation))
        } catch {
            result = .failure(error)
        }
        let cleanup = Task { try await self.finishJob(owner) }
        switch result {
        case let .success(value):
            try await cleanup.value
            return value
        case let .failure(error):
            _ = await cleanup.result
            throw error
        }
    }

    func use<Output>(_ configuration: LocalTranslationConfiguration, apiKey: String?, enabled: Bool = true,
                     isolation: isolated (any Actor)? = #isolation,
                     _ operation: () async throws -> Output) async throws -> Output {
        guard enabled, !configuration.usesOnlineIndex, !configuration.usesCloudflare else {
            return try await operation()
        }
        let scopedOwner = Self.jobID
        let owner = scopedOwner ?? UUID()
        try await acquire()
        let result: Result<Output, Error>
        do {
            try Task.checkCancellation()
            try await prepare(configuration, apiKey: apiKey, owner: owner)
            try Task.checkCancellation()
            result = .success(try await operation())
        } catch {
            if error is CancellationError || error is URLError {
                await markInterrupted(owner)
            }
            result = .failure(error)
        }
        let cleanup = Task { try await self.finishRequest(owner, isStandalone: scopedOwner == nil) }
        switch result {
        case let .success(value):
            try await cleanup.value
            return value
        case let .failure(error):
            _ = await cleanup.result
            throw error
        }
    }

    private func prepare(_ configuration: LocalTranslationConfiguration, apiKey: String?, owner: UUID) async throws {
        let model: Model = if configuration.usesManagedHyMT3 {
            .managed
        } else {
            .server(try configuration.validatedBaseURL(), configuration.activeModelID.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let resident, resident.owner == owner, resident.model == model, !resident.releasing, !resident.interrupted {
            return
        }
        try await releaseResident()
        let lease: LocalModelLifecycle.Lease?
        let executionLock: ManagedTranslationModelLock?
        if case let .server(url, modelID) = model {
            executionLock = try ManagedTranslationModelLock(directory: modelData)
            lease = try await lifecycle.prepare(modelID: modelID, baseURL: url, apiKey: apiKey)
        } else {
            executionLock = nil
            lease = nil
        }
        resident = Resident(owner: owner, model: model, lease: lease, executionLock: executionLock)
    }

    private func markInterrupted(_ owner: UUID) {
        if resident?.owner == owner { resident?.interrupted = true }
    }

    private func finishRequest(_ owner: UUID, isStandalone: Bool) async throws {
        defer { unlock() }
        if resident?.owner == owner && (isStandalone || resident?.interrupted == true) {
            try await releaseResident()
        }
    }

    private func finishJob(_ owner: UUID) async throws {
        guard resident?.owner == owner else { return }
        try await acquire()
        defer { unlock() }
        if resident?.owner == owner { try await releaseResident() }
    }

    private func releaseResident() async throws {
        guard let current = resident else { return }
        resident?.releasing = true
        switch current.model {
        case .managed:
            try await stopManaged()
        case .server:
            if let lease = current.lease {
                try await lifecycle.release(lease, waitForPendingLoad: current.interrupted)
            }
            current.executionLock?.release()
        }
        resident = nil
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        if !locked { locked = true; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()) }
                else { waiters.append((id, continuation)) }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        if let index = waiters.firstIndex(where: { $0.0 == id }) {
            waiters.remove(at: index).1.resume(throwing: CancellationError())
        }
    }

    private func unlock() {
        if waiters.isEmpty { locked = false }
        else { waiters.removeFirst().1.resume() }
    }
}
