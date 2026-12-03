import AppKit
import AVFoundation
import CoreGraphics
import ScreenCaptureKit

protocol SystemAudioCaptureDelegate: AnyObject {
    func systemAudioCapture(
        _ capture: SystemAudioCapture,
        didOutput sampleBuffer: CMSampleBuffer,
        generation: UInt64
    )
    func systemAudioCapture(
        _ capture: SystemAudioCapture,
        didReceiveAudioSampleCount count: Int,
        level: Float?,
        generation: UInt64
    )
    func systemAudioCapture(
        _ capture: SystemAudioCapture,
        didFail error: Error,
        generation: UInt64
    )
    func systemAudioCaptureDidStopByUser(
        _ capture: SystemAudioCapture,
        generation: UInt64
    )
}

struct ScreenRecordingRequestAttemptStore: @unchecked Sendable {
    private static let userDefaultsKey = "AirTranslate.screenRecordingAccessRequestAttempted"

    let hasRequestedAccess: () -> Bool
    let markRequestedAccess: () -> Void

    static func userDefaults(_ defaults: UserDefaults = .standard) -> Self {
        Self(
            hasRequestedAccess: { defaults.bool(forKey: userDefaultsKey) },
            markRequestedAccess: { defaults.set(true, forKey: userDefaultsKey) }
        )
    }
}

/// Persists the system screen-recording request attempt across app launches.
/// The TCC preflight still wins so an approval made in System Settings is
/// usable without another request from the app.
final class ScreenRecordingAccessPolicy: @unchecked Sendable {
    typealias AccessCheck = () -> Bool

    private let preflightAccess: AccessCheck
    private let requestAccess: AccessCheck
    private let requestAttemptStore: ScreenRecordingRequestAttemptStore
    private let stateLock = NSLock()

    init(
        preflightAccess: @escaping AccessCheck = CGPreflightScreenCaptureAccess,
        requestAccess: @escaping AccessCheck = CGRequestScreenCaptureAccess,
        requestAttemptStore: ScreenRecordingRequestAttemptStore = .userDefaults()
    ) {
        self.preflightAccess = preflightAccess
        self.requestAccess = requestAccess
        self.requestAttemptStore = requestAttemptStore
    }

    func hasAccessOrRequestsOnce() -> Bool {
        if preflightAccess() {
            return withStateLock {
                if !requestAttemptStore.hasRequestedAccess() {
                    requestAttemptStore.markRequestedAccess()
                }
                return true
            }
        }

        return withStateLock {
            guard !requestAttemptStore.hasRequestedAccess() else { return false }
            requestAttemptStore.markRequestedAccess()
            return requestAccess()
        }
    }

    private func withStateLock<Result>(_ body: () -> Result) -> Result {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }
}

actor CaptureOperationGate {
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        if !isLocked {
            isLocked = true
            return
        }

        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func leave() {
        guard !waiters.isEmpty else {
            isLocked = false
            return
        }

        waiters.removeFirst().resume()
    }
}

final class SystemAudioCapture: NSObject, @unchecked Sendable {
    private static let audioLevelReportInterval = 8
    private static let sharedScreenRecordingAccessPolicy = ScreenRecordingAccessPolicy()

    static func isUserStoppedError(_ error: Error) -> Bool {
        if error is SystemAudioCaptureLifecycleOutcome {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == SCStreamErrorDomain
            && nsError.code == SCStreamError.Code.userStopped.rawValue
    }

    static func isFatalStopError(_ error: Error) -> Bool {
        !isUserStoppedError(error)
    }

    private struct ActiveStream {
        let stream: SCStream
        let generation: UInt64
        var audioSampleCount: Int
    }

    private let stateLock = NSLock()
    private let operationGate = CaptureOperationGate()
    private let sampleQueue = DispatchQueue(label: "AirTranslate.SystemAudioCapture.sampleQueue")
    private weak var delegateStorage: SystemAudioCaptureDelegate?
    private let screenRecordingAccessPolicy: ScreenRecordingAccessPolicy
    private var operationGeneration: UInt64 = 0
    private var userStoppedGeneration: UInt64?
    private var activeStream: ActiveStream?
    private var audioTap: CoreAudioTapCapture?
    private var tapGeneration: UInt64?
    private var tapSampleCount = 0
    private var applicationTerminationObserver: NSObjectProtocol?

    init(screenRecordingAccessPolicy: ScreenRecordingAccessPolicy? = nil) {
        self.screenRecordingAccessPolicy = screenRecordingAccessPolicy
            ?? Self.sharedScreenRecordingAccessPolicy
        super.init()
    }

    var delegate: SystemAudioCaptureDelegate? {
        get { withStateLock { delegateStorage } }
        set { withStateLock { delegateStorage = newValue } }
    }

    @MainActor
    func requestScreenRecordingAccess() throws {
        guard screenRecordingAccessPolicy.hasAccessOrRequestsOnce() else {
            throw CaptureError.screenRecordingNotGranted
        }
    }

    @MainActor
    func validateApplicationCapture(_ application: ApplicationAudioTarget) throws {
        do {
            try CoreAudioTapCapture.validateApplicationCapture(application)
        } catch {
            throw Self.applicationCaptureError(error, application: application)
        }
    }

    @MainActor
    func start(
        sampleRate: Int = 16_000,
        generation: UInt64 = 0,
        audioOnly: Bool = false,
        application: ApplicationAudioTarget? = nil
    ) async throws {
        let operation = beginOperation()
        await operationGate.enter()

        do {
            try await performStart(
                sampleRate: sampleRate,
                generation: generation,
                operation: operation,
                audioOnly: audioOnly,
                application: application
            )
            await operationGate.leave()
        } catch {
            await operationGate.leave()
            throw error
        }
    }

    func stop() async {
        invalidateOperations()
        await operationGate.enter()
        await performStop()
        await operationGate.leave()
    }

    private func performStart(
        sampleRate: Int,
        generation: UInt64,
        operation: UInt64,
        audioOnly: Bool,
        application: ApplicationAudioTarget?
    ) async throws {
        await performStop()
        try ensureOperationIsCurrent(operation)

        if audioOnly || application != nil {
            let tap = CoreAudioTapCapture()
            withStateLock { audioTap = tap; tapGeneration = generation; tapSampleCount = 0 }
            do {
                if let application {
                    try watchApplicationTermination(application, generation: generation, operation: operation)
                }
                try tap.start(sampleRate: sampleRate, application: application) { [weak self] sample in
                    self?.deliverTapSample(sample, generation: generation)
                }
                try ensureOperationIsCurrent(operation)
            } catch {
                stopAudioTap()
                if let application { throw Self.applicationCaptureError(error, application: application) }
                throw error
            }
            return
        }

        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        try ensureOperationIsCurrent(operation)

        guard let display = content.displays.first else {
            throw CaptureError.noDisplay
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = sampleRate
        configuration.channelCount = 1

        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)

        let installed = withStateLock {
            guard operationGeneration == operation else { return false }
            activeStream = ActiveStream(
                stream: stream,
                generation: generation,
                audioSampleCount: 0
            )
            return true
        }
        guard installed else {
            removeOutputs(from: stream)
            throw CancellationError()
        }

        do {
            try await stream.startCapture()
            let completion = withStateLock {
                let stoppedByUser = userStoppedGeneration == generation
                if stoppedByUser {
                    userStoppedGeneration = nil
                }
                return (
                    remainsCurrent: operationGeneration == operation && activeStream?.stream === stream,
                    stoppedByUser: stoppedByUser
                )
            }
            if completion.stoppedByUser {
                throw SystemAudioCaptureLifecycleOutcome.userStopped
            }
            guard completion.remainsCurrent else {
                await clearAndStop(stream)
                throw CancellationError()
            }
        } catch {
            let stoppedByUser = withStateLock {
                guard userStoppedGeneration == generation else { return false }
                userStoppedGeneration = nil
                return true
            }
            await clearAndStop(stream)
            if stoppedByUser || Self.isUserStoppedError(error) {
                throw SystemAudioCaptureLifecycleOutcome.userStopped
            }
            throw error
        }
    }

    private func performStop() async {
        stopAudioTap()
        let stream = withStateLock {
            let stream = activeStream?.stream
            activeStream = nil
            return stream
        }
        guard let stream else { return }

        removeOutputs(from: stream)
        try? await stream.stopCapture()
    }

    private func stopAudioTap() {
        if let observer = applicationTerminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            applicationTerminationObserver = nil
        }
        let tap = withStateLock {
            let tap = audioTap
            audioTap = nil
            tapGeneration = nil
            return tap
        }
        tap?.stop()
    }

    deinit {
        if let observer = applicationTerminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func watchApplicationTermination(
        _ application: ApplicationAudioTarget,
        generation: UInt64,
        operation: UInt64
    ) throws {
        let processIDs = application.runningProcessIdentifiers
        guard !processIDs.isEmpty else {
            throw CaptureError.applicationAudioUnavailable(appName: application.name)
        }

        applicationTerminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == application.bundleIdentifier,
                  processIDs.contains(app.processIdentifier)
            else { return }

            let delegate = self.withStateLock { () -> SystemAudioCaptureDelegate? in
                guard self.operationGeneration == operation, self.tapGeneration == generation else { return nil }
                self.operationGeneration &+= 1
                self.tapGeneration = nil
                return self.delegateStorage
            }
            delegate?.systemAudioCapture(
                self,
                didFail: CaptureError.applicationAudioUnavailable(appName: application.name),
                generation: generation
            )
        }

        guard !application.runningProcessIdentifiers.isDisjoint(with: processIDs) else {
            throw CaptureError.applicationAudioUnavailable(appName: application.name)
        }
    }

    private static func applicationCaptureError(_ error: Error, application: ApplicationAudioTarget) -> Error {
        switch error {
        case CoreAudioTapCapture.ApplicationError.requiresNewerMacOS:
            CaptureError.applicationAudioRequiresNewerMacOS
        case CoreAudioTapCapture.ApplicationError.audioUnavailable:
            CaptureError.applicationAudioUnavailable(appName: application.name)
        case let failure as CoreAudioTapCapture.Failure:
            CaptureError.applicationAudioTapFailed(appName: application.name, status: failure.status)
        default:
            error
        }
    }

    private func clearAndStop(_ stream: SCStream) async {
        withStateLock {
            if activeStream?.stream === stream {
                activeStream = nil
            }
        }
        removeOutputs(from: stream)
        try? await stream.stopCapture()
    }

    private func removeOutputs(from stream: SCStream) {
        try? stream.removeStreamOutput(self, type: .screen)
        try? stream.removeStreamOutput(self, type: .audio)
    }

    private func deliverTapSample(_ sample: CMSampleBuffer, generation: UInt64) {
        let delivery = withStateLock { () -> (SystemAudioCaptureDelegate?, Int) in
            guard tapGeneration == generation else { return (nil, 0) }
            tapSampleCount += 1
            return (delegateStorage, tapSampleCount)
        }
        guard let delegate = delivery.0 else { return }
        delegate.systemAudioCapture(self, didOutput: sample, generation: generation)
        if delivery.1 == 1 || delivery.1 % Self.audioLevelReportInterval == 0 {
            delegate.systemAudioCapture(self, didReceiveAudioSampleCount: delivery.1,
                level: AudioSampleLevel.decibels(from: sample), generation: generation)
        }
    }

    private func beginOperation() -> UInt64 {
        withStateLock {
            operationGeneration &+= 1
            userStoppedGeneration = nil
            return operationGeneration
        }
    }

    private func invalidateOperations() {
        withStateLock {
            operationGeneration &+= 1
        }
    }

    private func ensureOperationIsCurrent(_ operation: UInt64) throws {
        guard withStateLock({ operationGeneration == operation }) else {
            throw CancellationError()
        }
    }

    private func withStateLock<Result>(_ body: () -> Result) -> Result {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }
}

extension SystemAudioCapture: SCStreamOutput {
    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .audio, sampleBuffer.isValid else { return }

        let delivery = withStateLock {
            guard var activeStream, activeStream.stream === stream else {
                return (
                    delegate: Optional<SystemAudioCaptureDelegate>.none,
                    generation: UInt64.zero,
                    count: 0
                )
            }

            activeStream.audioSampleCount += 1
            self.activeStream = activeStream
            return (
                delegate: delegateStorage,
                generation: activeStream.generation,
                count: activeStream.audioSampleCount
            )
        }
        guard let delegate = delivery.delegate else { return }

        delegate.systemAudioCapture(
            self,
            didOutput: sampleBuffer,
            generation: delivery.generation
        )
        if delivery.count == 1 || delivery.count % Self.audioLevelReportInterval == 0 {
            delegate.systemAudioCapture(
                self,
                didReceiveAudioSampleCount: delivery.count,
                level: AudioSampleLevel.decibels(from: sampleBuffer),
                generation: delivery.generation
            )
        }
    }
}

extension SystemAudioCapture: SCStreamDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let didStopByUser = Self.isUserStoppedError(error)
        let delivery = withStateLock {
            guard let activeStream, activeStream.stream === stream else {
                return (
                    delegate: Optional<SystemAudioCaptureDelegate>.none,
                    generation: UInt64.zero
                )
            }

            operationGeneration &+= 1
            if didStopByUser {
                userStoppedGeneration = activeStream.generation
            }
            self.activeStream = nil
            return (delegate: delegateStorage, generation: activeStream.generation)
        }

        removeOutputs(from: stream)
        if didStopByUser {
            delivery.delegate?.systemAudioCaptureDidStopByUser(
                self,
                generation: delivery.generation
            )
        } else {
            delivery.delegate?.systemAudioCapture(
                self,
                didFail: error,
                generation: delivery.generation
            )
        }
    }
}

enum SystemAudioCaptureLifecycleOutcome: Error {
    case userStopped
}

enum CaptureError: LocalizedError, Equatable {
    case screenRecordingNotGranted
    case microphoneNotGranted
    case microphoneUnavailable
    case microphoneInterrupted
    case microphoneRuntimeFailure
    case applicationAudioRequiresNewerMacOS
    case applicationAudioUnavailable(appName: String)
    case applicationAudioTapFailed(appName: String, status: Int32)
    case noDisplay

    var errorDescription: String? {
        switch self {
        case .screenRecordingNotGranted:
            AppText.screenRecordingNotGranted
        case .microphoneNotGranted:
            AppText.microphoneNotGranted
        case .microphoneUnavailable:
            AppText.microphoneUnavailable
        case .microphoneInterrupted:
            AppText.localized(
                english: "Microphone capture was interrupted.",
                korean: "마이크 캡처가 중단되었습니다.",
                japanese: "マイクのキャプチャが中断されました。",
                chineseSimplified: "麦克风捕获已中断。"
            )
        case .microphoneRuntimeFailure:
            AppText.localized(
                english: "Microphone capture stopped unexpectedly.",
                korean: "마이크 캡처가 예기치 않게 중지되었습니다.",
                japanese: "マイクのキャプチャが予期せず停止しました。",
                chineseSimplified: "麦克风捕获意外停止。"
            )
        case .applicationAudioRequiresNewerMacOS:
            AppText.applicationAudioRequiresNewerMacOS
        case .applicationAudioUnavailable(let appName):
            AppText.localized(
                english: "Play audio in \(appName), then start listening again.",
                korean: "\(appName)에서 오디오를 재생한 뒤 다시 듣기를 시작하세요.",
                japanese: "「\(appName)」で音声を再生してから、聞き取りをやり直してください。",
                chineseSimplified: "请先在「\(appName)」中播放音频，再重新开始监听。"
            )
        case .applicationAudioTapFailed(let appName, let status):
            AppText.localized(
                english: "Audio capture for \(appName) failed (\(status)). Check System Audio Recording permission and try again.",
                korean: "\(appName)의 오디오 캡처에 실패했습니다(\(status)). 시스템 오디오 녹음 권한을 확인하고 다시 시도하세요.",
                japanese: "「\(appName)」の音声収録に失敗しました（\(status)）。システムオーディオの収録許可を確認して再試行してください。",
                chineseSimplified: "采集「\(appName)」的音频失败（\(status)）。请检查系统音频录制权限后重试。"
            )
        case .noDisplay:
            AppText.noActiveDisplay
        }
    }
}
