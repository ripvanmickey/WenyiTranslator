import AVFAudio
import AppKit
import AirTranslateCore
import Foundation
import Observation
import SwiftUI

enum PrivacySettingsPane: Equatable {
    case screenRecording
    case systemAudioRecording
    case microphone
    case speechRecognition

    fileprivate var anchor: String {
        switch self {
        case .screenRecording, .systemAudioRecording:
            // macOS groups Screen Recording and System Audio Recording in this pane.
            "Privacy_ScreenCapture"
        case .microphone:
            "Privacy_Microphone"
        case .speechRecognition:
            "Privacy_SpeechRecognition"
        }
    }
}

enum CaptureStartRecoveryAction: Equatable {
    case apiKeys
    case generalSettings
    case cloudflareSettings
    case privacy(PrivacySettingsPane)
    case retry

    var title: String {
        switch self {
        case .apiKeys: AppText.openAPIKeySettings
        case .generalSettings: AppText.ui("打开设置", "Open Settings", "設定を開く")
        case .cloudflareSettings: CloudflareCopy.configure
        case .privacy: AppText.openPrivacySettings
        case .retry: AppText.retry
        }
    }
    @MainActor
    func requestSettings(in session: TranslationSessionStore) {
        switch self {
        case .cloudflareSettings: session.requestAPIKeySettings(provider: .cloudflare)
        case .apiKeys: session.requestAPIKeySettings()
        case .generalSettings: session.requestGeneralSettings()
        default: break
        }
    }
    static func forFailure(_ error: Error, audioInputSource _: AudioInputSource) -> Self {
        if let cloudflare = error as? CloudflareTranslationError {
            switch cloudflare {
            case .configuration, .consent, .missingKey, .http(401), .http(403): return .cloudflareSettings
            default: return .retry
            }
        }
        if let grokError = error as? GrokTranscriptionError, grokError == .missingKey { return .apiKeys }
        if let nariError = error as? NariTranscriptionError {
            switch nariError {
            case .missingKey, .authentication: return .apiKeys
            default: return .retry
            }
        }
        if let captureError = error as? CaptureError {
            switch captureError {
            case .screenRecordingNotGranted:
                return .privacy(.screenRecording)
            case .microphoneNotGranted:
                return .privacy(.microphone)
            case .microphoneUnavailable, .microphoneInterrupted, .microphoneRuntimeFailure, .noDisplay:
                return .retry
            }
        }
        if let speechError = error as? SpeechError {
            switch speechError {
            case .notAuthorized:
                return .privacy(.speechRecognition)
            case .recognizerUnavailable:
                return .retry
            }
        }
        return .retry
    }

    static func forReadiness(_ readiness: StartReadinessAssessment) -> Self? {
        switch readiness.issue {
        case .openAIAPIKeyMissing, .geminiAPIKeyMissing, .metaAPIKeyMissing, .azureConfigurationMissing, .nariAPIKeyMissing, .grokAPIKeyMissing, .qwenConfigurationMissing:
            .apiKeys
        case .nariLegacyFreeModelSelected:
            .generalSettings
        case .localAssetsChecking, .localAssetsUnavailable, .nariLanguageUnsupported, .grokLanguageUnsupported:
            .retry
        case .localAssetsDownloadRequired, nil:
            nil
        }
    }
}

private enum SettingsKey {
    static let sourceLanguageID = "sourceLanguageID"
    static let targetLanguageID = "targetLanguageID"
    static let selectedModelID = "selectedModelID"
    static let openAITranscriptionModelID = "openAITranscriptionModelID"
    static let openAITranslationModelID = "openAITranslationModelID"
    static let geminiTranslationModelID = "geminiTranslationModelID"
    static let preferredOpenAIOutputMode = "preferredOpenAIOutputMode"
    static let preferredGeminiModelID = "preferredGeminiModelID"
    static let metaTranscriptionModelID = "metaTranscriptionModelID"
    static let nariTranscriptionModelID = "nariTranscriptionModelID"
    static let grokTranscriptionModelID = "grokTranscriptionModelID"
    static let nariSourceAutoDetectionEnabled = "nariSourceAutoDetectionEnabled"
    static let grokSourceAutoDetectionEnabled = "grokSourceAutoDetectionEnabled"
    static let metaSpeakerLabelsEnabled = "metaSpeakerLabelsEnabled"
    static let isDubbingEnabled = "isDubbingEnabled"
    static let appleVoiceOutputEnabled = "appleVoiceOutputEnabled"
    static let providerVoiceOutputEnabled = "providerVoiceOutputEnabled"
    static let speechSynthesisModelID = "speechSynthesisModelID"
    static let translatedVoiceVolume = "translatedVoiceVolume"
    static let appleTranslationQuality = "appleTranslationQuality"
    static let appleProtectedTermsText = "appleProtectedTermsText"
    static let isJevSelectionEnabled = "isJevSelectionEnabled"
    static let isTranscriptLintEnabled = "isTranscriptLintEnabled"
    static let isTranscriptPersistenceEnabled = "isTranscriptPersistenceEnabled"
    static let savesTranscriptTimestamps = "savesTranscriptTimestamps"
    static let floatingCaptionDisplayMode = "floatingCaptionDisplayMode"
    static let floatingCaptionTextSize = "floatingCaptionTextSize"
    static let floatingCaptionLineCount = "floatingCaptionLineCount"
    static let keepsFloatingCaptionAboveOtherWindows = "keepsFloatingCaptionAboveOtherWindows"
    static let floatingCaptionStability = "floatingCaptionStability"
    static let floatingCaptionTextAlignment = "floatingCaptionTextAlignment"
    static let floatingCaptionCustomPointSize = "floatingCaptionCustomPointSize"
    static let floatingCaptionWindowWidth = "floatingCaptionWindowWidth"
    static let floatingCaptionTextColorHex = "floatingCaptionTextColorHex"
    static let floatingCaptionBackgroundColorHex = "floatingCaptionBackgroundColorHex"
    static let floatingCaptionBackgroundOpacity = "floatingCaptionBackgroundOpacity"
    static let floatingCaptionStyle = "floatingCaptionStyle"
    static let paragraphBreakSilenceInterval = "paragraphBreakSilenceInterval"
    static let savedTranscriptContentMode = "savedTranscriptContentMode"
    static let sessionDurationMode = "sessionDurationMode"
    static let audioOnlySystemCapture = "audioOnlySystemCapture"
    static let audioInputSource = "audioInputSource"
    static let selectedMicrophoneInputDeviceID = "selectedMicrophoneInputDeviceID"
    static let isAppleSourceAutoDetectionEnabled = "isAppleSourceAutoDetectionEnabled"
}

private struct TranslationRequest {
    let requestID = UUID()
    let enqueuedAtUptime = ProcessInfo.processInfo.systemUptime
    var audioEndUptime: TimeInterval? = nil
    var recognitionMS: Double? = nil
    let generation: Int
    let pipelineGeneration: UInt64
    let line: CaptionLine
    let sourceText: String
    let translationSourceText: String
    let source: LanguageOption
    let target: LanguageOption
    let preservesOrdering: Bool
    let bypassesDebounce: Bool
    let appleIdentity: AppleTranslationRequestIdentity?
    var jevInput: JevTranscriptSelectionInput? = nil
}

private struct ActiveTranslationRequest {
    let request: TranslationRequest
    var startedAtUptime: TimeInterval?
    var terminalStage: String?
    var didApply = false
    var hasCoalescedFinal = false
}

#if DEBUG
struct TranslationInvocationForTesting: Sendable {
    let text: String
    let progress: @MainActor @Sendable (String) -> Void
}
#endif

private struct PendingCaptionPresentation {
    let lineID: UUID
    let sourceText: String
    let isFinal: Bool
    let source: LanguageOption
    let target: LanguageOption
    let metadata: AppleSpeechRecognitionMetadata?
}

private struct PendingRecognizedCaption {
    let sourceText: String
    let recognizedLanguage: LanguageOption
    let confidence: Double
    let metadata: AppleSpeechRecognitionMetadata?
}

struct StartConfiguration: Equatable {
    let whisperRecognitionEnabled: Bool
    let whisperModelFolder: String
    let nemotronRecognitionEnabled: Bool
    let multitalkerRecognitionEnabled: Bool
    let speechActivity: SpeechActivitySettings
    let qwenASRModel: String
    let nemotronRuntimeFolder: String
    let audioOnlySystemCapture: Bool
    let audioInputSource: AudioInputSource
    let microphoneDeviceUniqueID: String?
    let sourceLanguage: LanguageOption
    let targetLanguage: LanguageOption
    let selectedModel: IntelligenceModel
    let openAITranscriptionModel: OpenAIRealtimeTranscriptionModel
    let openAITranslationModel: OpenAIRealtimeTranslationModel
    let geminiTranslationModel: GeminiTranslationModel
    let metaTranscriptionModel: MetaTranscriptionModel
    let nariTranscriptionModel: NariTranscriptionModel
    let grokTranscriptionModel: GrokTranscriptionModel
    let qwenTranslationModel: QwenTranslationModel
    let qwenWorkspaceID: String
    let qwenAudioOutputEnabled: Bool
    let usesNariSourceAutoDetection: Bool
    let usesGrokSourceAutoDetection: Bool
    let azureMAIEnabled: Bool
    let azureSpeechEndpoint: String
    let azureTranscriptionModel: AzureTranscriptionModel
    let maiStreamingEndpoint: String
    let maiStreamingDeployment: String
    let usesMetaSpeakerLabels: Bool
    let usesAppleSourceAutoDetection: Bool
    let usesJevSelection: Bool
    let appleTranslationOptions: AppleTranslationOptions
    let localTranslation: LocalTranslationConfiguration

    init(
        audioInputSource: AudioInputSource,
        whisperRecognitionEnabled: Bool = false,
        whisperModelFolder: String = "",
        nemotronRecognitionEnabled: Bool = false,
        multitalkerRecognitionEnabled: Bool = false,
        speechActivity: SpeechActivitySettings = .balanced,
        qwenASRModel: String = "",
        nemotronRuntimeFolder: String = "",
        audioOnlySystemCapture: Bool = false,
        microphoneDeviceUniqueID: String?,
        sourceLanguage: LanguageOption,
        targetLanguage: LanguageOption,
        selectedModel: IntelligenceModel,
        openAITranscriptionModel: OpenAIRealtimeTranscriptionModel,
        openAITranslationModel: OpenAIRealtimeTranslationModel,
        geminiTranslationModel: GeminiTranslationModel,
        metaTranscriptionModel: MetaTranscriptionModel = .off,
        qwenTranslationModel: QwenTranslationModel = .off,
        qwenWorkspaceID: String = "",
        qwenAudioOutputEnabled: Bool = false,
        grokTranscriptionModel: GrokTranscriptionModel = .off,
        usesGrokSourceAutoDetection: Bool = true,
        nariTranscriptionModel: NariTranscriptionModel = .off,
        usesNariSourceAutoDetection: Bool = false,
        azureMAIEnabled: Bool = false,
        azureSpeechEndpoint: String = "",
        azureTranscriptionModel: AzureTranscriptionModel = .transcribe2,
        maiStreamingEndpoint: String = "",
        maiStreamingDeployment: String = "",
        usesMetaSpeakerLabels: Bool = true,
        usesAppleSourceAutoDetection: Bool,
        usesJevSelection: Bool = false,
        appleTranslationOptions: AppleTranslationOptions = .init(),
        localTranslation: LocalTranslationConfiguration = .init()
    ) {
        self.whisperRecognitionEnabled = whisperRecognitionEnabled
        self.whisperModelFolder = whisperModelFolder
        self.nemotronRecognitionEnabled = nemotronRecognitionEnabled
        self.multitalkerRecognitionEnabled = multitalkerRecognitionEnabled
        self.speechActivity = speechActivity
        self.qwenASRModel = qwenASRModel
        self.nemotronRuntimeFolder = nemotronRuntimeFolder
        self.audioOnlySystemCapture = audioOnlySystemCapture
        self.audioInputSource = audioInputSource
        self.microphoneDeviceUniqueID = microphoneDeviceUniqueID
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.selectedModel = selectedModel
        self.openAITranscriptionModel = openAITranscriptionModel
        self.openAITranslationModel = openAITranslationModel
        self.geminiTranslationModel = geminiTranslationModel
        self.metaTranscriptionModel = metaTranscriptionModel
        self.qwenTranslationModel = qwenTranslationModel
        self.qwenWorkspaceID = qwenWorkspaceID
        self.qwenAudioOutputEnabled = qwenAudioOutputEnabled
        self.grokTranscriptionModel = grokTranscriptionModel
        self.usesGrokSourceAutoDetection = usesGrokSourceAutoDetection
        self.nariTranscriptionModel = nariTranscriptionModel
        self.usesNariSourceAutoDetection = usesNariSourceAutoDetection
        self.azureMAIEnabled = azureMAIEnabled
        self.azureSpeechEndpoint = azureSpeechEndpoint
        self.azureTranscriptionModel = azureTranscriptionModel
        self.maiStreamingEndpoint = maiStreamingEndpoint
        self.maiStreamingDeployment = maiStreamingDeployment
        self.usesMetaSpeakerLabels = usesMetaSpeakerLabels
        self.usesAppleSourceAutoDetection = usesAppleSourceAutoDetection
        self.usesJevSelection = usesJevSelection
        self.localTranslation = localTranslation
        self.appleTranslationOptions = appleTranslationOptions
    }

    var isUsingGPTTranscriptionMode: Bool {
        openAITranscriptionModel == .gptLiveTranscribe
    }

    var isTranscribeOnlyMode: Bool {
        selectedModel == .appleSpeechOnly
            || (isUsingGPTTranscriptionMode && !openAITranslationModel.usesTextTranslation)
            || geminiTranslationModel.isTranscription
    }

    var sampleRate: Int {
        openAITranscriptionModel.isEnabled
            || openAITranslationModel.usesRealtimeAudioTranslation
            || metaTranscriptionModel.isEnabled
            ? 24_000
            : 16_000
    }
}

enum PipelineLifecyclePhase: Equatable {
    case stopped
    case starting
    case running
}

enum PipelineStartValidation: Equatable {
    case valid
    case staleGeneration
    case configurationChanged
}

struct PipelineLifecycleState {
    private(set) var generation: UInt64 = 0
    private(set) var phase = PipelineLifecyclePhase.stopped
    private(set) var startConfiguration: StartConfiguration?

    mutating func beginStart(configuration: StartConfiguration) -> UInt64 {
        generation &+= 1
        phase = .starting
        startConfiguration = configuration
        return generation
    }

    mutating func validateStart(
        generation expectedGeneration: UInt64,
        currentConfiguration: StartConfiguration
    ) -> PipelineStartValidation {
        guard generation == expectedGeneration, phase == .starting else {
            return .staleGeneration
        }
        guard startConfiguration == currentConfiguration else {
            generation &+= 1
            phase = .stopped
            startConfiguration = nil
            return .configurationChanged
        }
        return .valid
    }

    mutating func markRunning(
        generation expectedGeneration: UInt64,
        currentConfiguration: StartConfiguration
    ) -> PipelineStartValidation {
        let validation = validateStart(
            generation: expectedGeneration,
            currentConfiguration: currentConfiguration
        )
        if validation == .valid {
            phase = .running
        }
        return validation
    }

    mutating func fail(generation expectedGeneration: UInt64) -> Bool {
        guard generation == expectedGeneration, phase != .stopped else {
            return false
        }
        stop()
        return true
    }

    mutating func failCurrent() -> Bool {
        guard phase != .stopped else { return false }
        stop()
        return true
    }

    mutating func stop() {
        generation &+= 1
        phase = .stopped
        startConfiguration = nil
    }

    func acceptsSample(generation expectedGeneration: UInt64) -> Bool {
        generation == expectedGeneration && phase == .running
    }

    func isActive(generation expectedGeneration: UInt64) -> Bool {
        generation == expectedGeneration && phase != .stopped
    }
}

private enum PipelineStartError: LocalizedError {
    case configurationChanged

    var errorDescription: String? {
        switch self {
        case .configurationChanged:
            AppText.localized(
                english: "Capture settings changed while starting. Start again.",
                korean: "시작하는 동안 캡처 설정이 변경되었습니다. 다시 시작해 주세요.",
                japanese: "開始中にキャプチャ設定が変更されました。もう一度開始してください。",
                chineseSimplified: "启动期间捕获设置已更改。请重新启动。"
            )
        }
    }
}

private struct RealtimeAudioTransportError: LocalizedError {
    let degradation: RealtimeAudioTransportDegradation

    var errorDescription: String? {
        AppText.localized(
            english: "Realtime audio could not keep up, so capture was stopped to avoid missing captions.",
            korean: "실시간 오디오 전송이 입력을 따라가지 못해 자막 누락을 막기 위해 캡처를 중지했습니다.",
            japanese: "リアルタイム音声転送が入力に追いつかなかったため、字幕の欠落を防ぐためにキャプチャを停止しました。",
            chineseSimplified: "实时音频传输无法跟上输入，已停止捕获以避免字幕缺失。"
        )
    }
}

private final class AudioSamplePipelineRegistry: @unchecked Sendable {
    private struct Pipeline {
        let generation: UInt64
        let transcriber: LiveSpeechTranscriber
        let whisperTranscriber: (any LocalSpeechTranscriber)?
        let openAITranscriber: OpenAIRealtimeTranscriber
        let geminiLiveTranslator: GeminiLiveTranslationService
        let azureMAITranscriber: AzureMAITranscriber
        let metaVoiceTranscriber: MetaVoiceTranscribeService
        let grokTranscriber: GrokRealtimeTranscriber
        let nariTranscriber: NariRealtimeTranscriber
        let qwenTranslator: QwenRealtimeTranslationService
    }

    private let lock = NSLock()
    private var pipeline: Pipeline?

    func publish(
        generation: UInt64,
        transcriber: LiveSpeechTranscriber,
        whisperTranscriber: (any LocalSpeechTranscriber)? = nil,
        openAITranscriber: OpenAIRealtimeTranscriber,
        geminiLiveTranslator: GeminiLiveTranslationService,
        metaVoiceTranscriber: MetaVoiceTranscribeService,
        azureMAITranscriber: AzureMAITranscriber,
        grokTranscriber: GrokRealtimeTranscriber,
        nariTranscriber: NariRealtimeTranscriber,
        qwenTranslator: QwenRealtimeTranslationService
    ) {
        lock.lock()
        pipeline = Pipeline(
            generation: generation,
            transcriber: transcriber,
            whisperTranscriber: whisperTranscriber,
            openAITranscriber: openAITranscriber,
            geminiLiveTranslator: geminiLiveTranslator,
            azureMAITranscriber: azureMAITranscriber,
            metaVoiceTranscriber: metaVoiceTranscriber,
            grokTranscriber: grokTranscriber,
            nariTranscriber: nariTranscriber,
            qwenTranslator: qwenTranslator
        )
        lock.unlock()
    }

    func clear() {
        lock.lock()
        pipeline = nil
        lock.unlock()
    }

    func append(_ sampleBuffer: CMSampleBuffer, generation: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        guard let pipeline, pipeline.generation == generation else { return }

        // clear() waits for any in-flight append to finish before the MainActor
        // stops or replaces these backends.
        pipeline.whisperTranscriber?.append(sampleBuffer)
        pipeline.transcriber.append(sampleBuffer)
        pipeline.openAITranscriber.append(sampleBuffer)
        pipeline.geminiLiveTranslator.append(sampleBuffer)
        pipeline.metaVoiceTranscriber.append(sampleBuffer)
        pipeline.azureMAITranscriber.append(sampleBuffer)
        pipeline.grokTranscriber.append(sampleBuffer)
        pipeline.nariTranscriber.append(sampleBuffer)
        pipeline.qwenTranslator.append(sampleBuffer)
    }
}

private struct OpenAITranscriptUpdate: Sendable {
    let text: String
    let language: LanguageOption
    let confidence: Double
    let isFinal: Bool
    let transcriber: OpenAIRealtimeTranscriber
}

private final class OpenAITranscriptMailbox: @unchecked Sendable {
    private let lock = NSLock()
    private var transcripts: [OpenAITranscriptUpdate] = []

    func append(_ transcript: OpenAITranscriptUpdate) {
        lock.lock()
        transcripts.append(transcript)
        lock.unlock()
    }

    func drain() -> [OpenAITranscriptUpdate] {
        lock.lock()
        let drained = transcripts
        transcripts.removeAll()
        lock.unlock()
        return drained
    }
}

struct AutoDetectionLanguageChangeConfirmation: Equatable {
    let currentLanguage: LanguageOption
    let detectedLanguage: LanguageOption
    let targetLanguage: LanguageOption
    let sourceText: String
    let confidence: Double
}

enum AutoDetectionLanguageChangePolicy {
    static func shouldRequestConfirmation(
        isAutoDetectionEnabled: Bool,
        activeLanguage: LanguageOption?,
        detectedLanguage: LanguageOption,
        confidence: Double,
        hadLongSilence: Bool,
        hasVisibleTranscript: Bool,
        minimumSwitchConfidence: Double
    ) -> Bool {
        guard isAutoDetectionEnabled,
              hasVisibleTranscript,
              hadLongSilence,
              confidence >= minimumSwitchConfidence,
              let activeLanguage,
              activeLanguage != detectedLanguage
        else {
            return false
        }

        return true
    }
}

@Observable
@MainActor
final class TranslationSessionStore {
    private static let maxTranslationCacheEntries = 2_000
    private static let largeTranscriptPresentationCharacterLimit = 4_000
    private static let largeTranscriptPresentationInterval: TimeInterval = 0.35
    private static let largeTranscriptRecognitionDeliveryInterval: TimeInterval = 0.25
    private static let appleCaptionRolloverCharacterLimit = 600
    private static let appleCaptionRolloverSilenceCharacterLimit = 160
    private static let appleCaptionRolloverMinimumUnits = 2
    private static let appleRolloverReplayGuardUnitCount = 2
    private static let translationCacheHitYieldInterval = 32
    private static let largeTranscriptTranslationCharacterLimit = 4_000
    private static let veryLargeTranscriptTranslationCharacterLimit = 10_000
    private static let defaultTranscriptCheckpointInterval: TimeInterval = 30
    private static let transcribeOnlyNoticeDisplayDuration: TimeInterval = 10
    static let geminiSessionRefreshInterval: TimeInterval = 570
    static let metaSessionRefreshInterval: TimeInterval = 3_300
    private static let appleAutoDetectionMinimumConfidence = 0.35
    private static let appleAutoDetectionLanguageSwitchMinimumConfidence = 0.72
    private static let isAppleSourceAutoDetectionTemporarilyDisabled = true

    private enum CaptionRolloverContext {
        case sentenceBoundary
        case longSilence
    }

    var isRunning = false
    var isStarting = false
    var isPaused = false
    var speechSynthesisModel = SpeechSynthesisModel.appleSystem {
        didSet {
            guard speechSynthesisModel != oldValue else { return }
            persistSelectedSettings()
            stopSpeaking()
        }
    }
    // Speech playback has been removed. Legacy configuration writes are intentionally ignored.
    var isDubbingEnabled: Bool {
        get { false }
        set { }
    }
    var translatedVoiceVolume = 1.0 {
        didSet {
            let clampedVolume = Self.clampedVolume(translatedVoiceVolume)
            guard translatedVoiceVolume == clampedVolume else {
                translatedVoiceVolume = clampedVolume
                return
            }

            persistSelectedSettings()
            applyTranslatedVoiceVolume()
        }
    }
    var sourceLanguage = LanguageOption.supported[0] {
        didSet {
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
            syncLiveOutputModeWithLanguagePair()
        }
    }
    var targetLanguage = LanguageOption.supported[1] {
        didSet {
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
            syncLiveOutputModeWithLanguagePair()
        }
    }
    var selectedModel = IntelligenceModel.appleSystem {
        didSet {
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
        }
    }
    var hasOpenAIAPIKey = OpenAIAPIKeyStore.hasAPIKey()
    var hasGeminiAPIKey = GeminiAPIKeyStore.hasAPIKey()
    var hasCloudflareAPIKey = CloudflareAPIKeyStore.hasAPIKey()
    var hasAzureSpeechAPIKey = false // Integration paused; do not query its credentials on launch.
    var hasOpenRouterAPIKey = OpenRouterAPIKeyStore.hasAPIKey()
    var hasJevAPIKey = false // Integration paused; do not query its credentials on launch.
    var jevSelectionStatus = JevCopy.ready
    @ObservationIgnored private let jevSelector = JevTranscriptSelector()
    // 이미 큐에 있던 확정 요청의 판단만 다음 번역까지 보관한다. 다른 세션이나 입력에 재사용하지 않는다.
    @ObservationIgnored private var bufferedJevSelections: [UUID: JevTranscriptSelection] = [:]
    var hasNariAPIKey = false // Integration paused; do not query its credentials on launch.
    var nariTranscriptionModel = NariTranscriptionModel.off {
        didSet {
            if nariTranscriptionModel.isEnabled {
                qwenTranslationModel = .off
                grokTranscriptionModel = .off
                isUsingAzureMAI = false
                openAITranscriptionModel = .off
                openAITranslationModel = .off
                geminiTranslationModel = .off
                metaTranscriptionModel = .off
                isTranscriptLintEnabled = false
            }
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
            if !nariTranscriptionModel.isLegacyFreeEndpoint,
               statusMessage == NariCopy.legacyFreeModelEnded {
                dismissCaptureStartFailure()
                captureStatusCopy = .ready
            }
        }
    }
    var isNariSourceAutoDetectionEnabled = false {
        didSet { persistSelectedSettings() }
    }
    var isFinishingNariSTT = false
    var isReconnectingNariSTT = false
    @ObservationIgnored private var nariTranscriber = NariRealtimeTranscriber()
    @ObservationIgnored private var nariTransitionTask: Task<Void, Never>?
#if DEBUG
    var nariTranslationForTesting: (@MainActor (String) async throws -> String)?
#endif
    private var nariTurnLineIDs: [String: UUID] = [:]
    private var nariFinalizedItemIDs: Set<String> = []
    private var nariItemOrder: [String] = []
    private var nariSavedTranscriptText = ""
    var hasQwenAPIKey = QwenAPIKeyStore.hasAPIKey()
    var qwenWorkspaceID = "" {
        didSet { persistSelectedSettings() }
    }
    private(set) var preferredQwenModel = QwenTranslationModel.liveTranslateFlashRealtime
    var qwenTranslationModel = QwenTranslationModel.off {
        didSet {
            if qwenTranslationModel.isEnabled {
                preferredQwenModel = qwenTranslationModel
                grokTranscriptionModel = .off
                nariTranscriptionModel = .off
                isUsingAzureMAI = false
                openAITranscriptionModel = .off
                openAITranslationModel = .off
                geminiTranslationModel = .off
                metaTranscriptionModel = .off
                selectedModel = .appleSystem
                isTranscriptLintEnabled = false
                restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
            }
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
            if oldValue.isEnabled, !isRunning, !isStarting,
               captureStartFailureMessage == QwenCopy.configurationRequired(for: oldValue) {
                if qwenTranslationModel.isEnabled && !hasQwenConfiguration {
                    presentCaptureStartFailure(
                        QwenCopy.configurationRequired(for: qwenTranslationModel),
                        recoveryAction: .apiKeys
                    )
                } else {
                    dismissCaptureStartFailure()
                    if statusMessage == QwenCopy.configurationRequired(for: oldValue) { captureStatusCopy = .ready }
                }
            }
        }
    }
    var isFinishingQwenTranslation = false
    var isReconnectingQwenTranslation = false
    private var qwenVoiceOutputEnabled: Bool {
        get { false }
        set { }
    }
    @ObservationIgnored private var qwenTranslator = QwenRealtimeTranslationService()
    @ObservationIgnored private var qwenTransitionTask: Task<Void, Never>?
    @ObservationIgnored private var qwenCaptionTurns = QwenCaptionTurns()
    @ObservationIgnored private var qwenCaptionOrder: [UUID: Int] = [:]

    var isUsingQwenTranslation: Bool { qwenTranslationModel.isEnabled }
    var hasQwenConfiguration: Bool {
        let model = qwenTranslationModel.isEnabled ? qwenTranslationModel : preferredQwenModel
        let hasRequiredWorkspace = model == .audio31RealtimePlus || QwenTranslationModel.isValidWorkspaceID(qwenWorkspaceID)
        return hasQwenAPIKey && hasRequiredWorkspace
    }

    var hasGrokAPIKey = GrokAPIKeyStore.hasAPIKey()
    var grokTranscriptionModel = GrokTranscriptionModel.off {
        didSet {
            if grokTranscriptionModel.isEnabled {
                qwenTranslationModel = .off
                nariTranscriptionModel = .off
                isUsingAzureMAI = false
                openAITranscriptionModel = .off
                openAITranslationModel = .off
                geminiTranslationModel = .off
                metaTranscriptionModel = .off
                isTranscriptLintEnabled = false
            }
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
            if oldValue.isEnabled, !grokTranscriptionModel.isEnabled,
               !isRunning, !isStarting,
               let failure = captureStartFailureMessage,
               failure == GrokCopy.configurationRequired || failure == GrokCopy.languageUnsupported {
                dismissCaptureStartFailure()
                if statusMessage == failure { captureStatusCopy = .ready }
            }
        }
    }
    var isGrokSourceAutoDetectionEnabled = true {
        didSet { persistSelectedSettings() }
    }
    var isFinishingGrokSTT = false
    var isReconnectingGrokSTT = false
    @ObservationIgnored private var grokTranscriber = GrokRealtimeTranscriber()
    @ObservationIgnored private var grokTransitionTask: Task<Void, Never>?
#if DEBUG
    var grokTranslationForTesting: (@MainActor (String) async throws -> String)?
#endif
    private var grokTurnLineIDs: [String: UUID] = [:]
    private var grokFinalizedItemIDs: Set<String> = []
    private var grokItemOrder: [String] = []
    private var grokSavedTranscriptText = ""
    private var selectedAzureTranscriptionModel = AzureTranscriptionModel.transcribe2
    var azureTranscriptionModel: AzureTranscriptionModel {
        get { selectedAzureTranscriptionModel }
        set {
            guard !isRunning, !isStarting, selectedAzureTranscriptionModel != newValue else { return }
            selectedAzureTranscriptionModel = newValue
            persistSelectedSettings()
        }
    }
    var maiStreamingEndpoint = "" { didSet { persistSelectedSettings() } }
    var maiStreamingDeployment = "" { didSet { persistSelectedSettings() } }
    var azureSelectedEndpoint: String { azureTranscriptionModel.isStreaming ? maiStreamingEndpoint : azureSpeechEndpoint }
    var hasValidAzureEndpoint: Bool { (try? azureTranscriptionModel.validateEndpoint(azureSelectedEndpoint)) != nil }
    var hasAzureConfiguration: Bool {
        hasValidAzureEndpoint && (!azureTranscriptionModel.isStreaming || !maiStreamingDeployment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    var maiVoiceName = "" {
        didSet { persistSelectedSettings(); stopSpeaking() }
    }
    private(set) var availableMAIVoices: [String] = []
    private(set) var maiVoiceCatalogMessage: String?

    func refreshMAIVoices() async {
        guard CredentialProvider.openRouter.isAvailable, speechSynthesisModel.isMAIVoice else { return }
        let model = speechSynthesisModel
        let languageID = targetLanguage.id
        maiVoiceCatalogMessage = MAIVoiceCopy.loadingVoices
        availableMAIVoices = []
        do {
            let voices = try await MAIVoiceCatalog.shared.voices(for: model)
            guard !Task.isCancelled, model == speechSynthesisModel, languageID == targetLanguage.id else { return }
            availableMAIVoices = MAIVoiceCatalog.matchingVoices(voices, languageID: languageID)
                .map { $0.split(separator: ":").first.map(String.init) ?? $0 }
            maiVoiceCatalogMessage = availableMAIVoices.isEmpty ? MAIVoiceCopy.languageUnsupported : nil
        } catch {
            guard !Task.isCancelled, model == speechSynthesisModel, languageID == targetLanguage.id else { return }
            maiVoiceCatalogMessage = MAIVoiceCopy.catalogFailed
        }
    }

    var azureSpeechEndpoint = "" {
        didSet { persistSelectedSettings() }
    }
    var isUsingAzureMAI = false {
        didSet {
            if isUsingAzureMAI {
                qwenTranslationModel = .off
                grokTranscriptionModel = .off
                nariTranscriptionModel = .off
                selectedModel = .appleSystem
                openAITranscriptionModel = .off
                openAITranslationModel = .off
                geminiTranslationModel = .off
                metaTranscriptionModel = .off
                isTranscriptLintEnabled = false
            }
            persistSelectedSettings()
            refreshModelAvailability()
        }
    }
    var isFinishingAzureMAI = false
    @ObservationIgnored private var azureMAITranscriber = AzureMAITranscriber()
    @ObservationIgnored private var azureFinishTask: Task<Void, Never>?
    private var azureSavedTranscriptText = ""
    private var azurePartialLineID: UUID?
#if DEBUG
    var azureTranslationForTesting: (@MainActor (String) async throws -> String)?
#endif
    var hasMetaAPIKey = MetaAPIKeyStore.hasAPIKey()
    var requestedSettingsCategoryID: String?
    var requestedAPIKeyProvider: CredentialProvider?
    private(set) var preferredOpenAIOutputMode = LiveOutputMode.translation {
        didSet { persistSelectedSettings() }
    }

    var openAIOutputMode: LiveOutputMode {
        isUsingOpenAIRealtime ? liveOutputMode : preferredOpenAIOutputMode
    }

    var openAITranscriptionModel = OpenAIRealtimeTranscriptionModel.off {
        didSet {
            if openAITranscriptionModel.isEnabled {
                qwenTranslationModel = .off
                grokTranscriptionModel = .off
                nariTranscriptionModel = .off
                isUsingAzureMAI = false
                isTranscriptLintEnabled = false
                geminiTranslationModel = .off
                metaTranscriptionModel = .off
            }
            persistSelectedSettings()
            resetTranslationCache()
            refreshModelAvailability()
        }
    }
    var openAITranslationModel = OpenAIRealtimeTranslationModel.off {
        didSet {
            if openAITranslationModel.isEnabled {
                qwenTranslationModel = .off
                grokTranscriptionModel = .off
                nariTranscriptionModel = .off
                isUsingAzureMAI = false
                guard openAITranslationModel.isSupportedLiveTranslationModel || openAITranslationModel.usesTextTranslation else {
                    openAITranslationModel = .gptRealtimeTranslate
                    return
                }
                isTranscriptLintEnabled = false
                geminiTranslationModel = .off
                metaTranscriptionModel = .off
            }
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
        }
    }
    var geminiTranslationModel = GeminiTranslationModel.off {
        didSet {
            if geminiTranslationModel.isEnabled {
                qwenTranslationModel = .off
                grokTranscriptionModel = .off
                nariTranscriptionModel = .off
                isUsingAzureMAI = false
                isTranscriptLintEnabled = false
                selectedModel = .appleSystem
                openAITranscriptionModel = .off
                openAITranslationModel = .off
                metaTranscriptionModel = .off
                preferredGeminiModel = geminiTranslationModel
                if geminiTranslationModel.isTranscription {
                    prepareTranscribeOnlyPresentation()
                } else {
                    restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
                }
            }
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
        }
    }
    private(set) var preferredGeminiModel = GeminiTranslationModel.gemini35LiveTranslate
    var metaTranscriptionModel = MetaTranscriptionModel.off {
        didSet {
            if metaTranscriptionModel.isEnabled {
                qwenTranslationModel = .off
                grokTranscriptionModel = .off
                nariTranscriptionModel = .off
                isUsingAzureMAI = false
                isTranscriptLintEnabled = false
                selectedModel = .appleSystem
                openAITranscriptionModel = .off
                openAITranslationModel = .off
                geminiTranslationModel = .off
                restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
            }
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
        }
    }
    var isMetaSpeakerLabelsEnabled = true {
        didSet { persistSelectedSettings() }
    }
    var captionLatencyReadings: [CaptionLatencyReading] = []
    private var recognitionTimingByLineID: [UUID: (Double, Double)] = [:]
    func latencySummary() -> String {
        let readings = captionLatencyReadings
        func summary(_ values: [Double]) -> String {
            let sorted = values.filter { $0.isFinite && $0 >= 0 }.sorted()
            guard !sorted.isEmpty else { return "暂无有效样本" }
            let median = sorted[(sorted.count - 1) / 2]
            let p95 = sorted[min(sorted.count - 1, Int(ceil(Double(sorted.count) * 0.95)) - 1)]
            return String(format: "P50 %.0f ms · P95 %.0f ms · %d 个样本", median, p95, sorted.count)
        }
        let whisperReport = whisperRecognitionEnabled ? "\n\n" + whisperTranscriber.diagnosticsSummary() : ""
        return "识别引擎：\(recognitionEngineTitle)\n采集：\(audioOnlySystemCapture ? "纯音频 Tap" : "兼容方式")\n模型：\(localTranslation.activeModelID)\n语言：\(languageSummary)\n识别（音频帧末端→文字）：\(summary(readings.compactMap(\.recognitionMS)))\n排队：\(summary(readings.compactMap(\.queueMS)))\n翻译请求→首段译文：\(summary(readings.compactMap(\.translationFirstMS)))\n音频帧末端→首段译文：\(summary(readings.compactMap(\.frameToTranslationMS)))\n\n这是识别音频范围末端的时序估算，不是人工标注的句尾延迟。暂停、重启或切换模型后应清空再测。只保留最近 1000 条数字样本，不含音频、原文、译文或密钥。" + whisperReport
    }

    private var storedLocalTranslation = LocalTranslationConfiguration()
    var localTranslation: LocalTranslationConfiguration {
        get { storedLocalTranslation }
        set {
            guard !isRunning, !isStarting else { return }
            storedLocalTranslation = newValue
            resetTranslationCache()
            resetDubbingProgress()
            persistSelectedSettings()
            if !isRestoringSelectedSettings { refreshModelAvailability() }
        }
    }
    // Local translation only replaces the Apple workflow, never a cloud audio engine.
    var isUsingLocalTranslation: Bool {
        (localTranslation.enabled || localTranslation.usesOnlineIndex) && !isTranscribeOnlyMode
            && !openAITranslationModel.isEnabled && !openAITranscriptionModel.isEnabled
            && !geminiTranslationModel.isEnabled && !isUsingQwenTranslation
            && !isUsingAzureMAI && !isUsingMetaScribe && !isUsingNariSTT && !isUsingGrokSTT
    }
    func enableLocalTranslation(_ enabled: Bool) {
        guard !isRunning, !isStarting else { return }
        guard enabled || PlatformSupport.supportsAppleSpeech else { return }
        if enabled {
            useAppleDefaultMode()
            isJevSelectionEnabled = false
            speechSynthesisModel = .appleSystem
            isDubbingEnabled = false
        }
        localTranslation.enabled = enabled
    }

    var hasCloudflareConfiguration: Bool { (try? localTranslation.cloudflareConfiguration.validated()) != nil }
    func useCloudflareTranslation() {
        guard !isRunning, !isStarting else { return }
        useAppleDefaultMode()
        isJevSelectionEnabled = false
        localTranslation.enabled = true
        localTranslation.cloudflare = true
    }
    func saveCloudflareAPIKey(_ key: String) throws {
        guard !isRunning, !isStarting else { return }
        try CloudflareAPIKeyStore.saveAPIKey(key)
        hasCloudflareAPIKey = true
    }
    func removeCloudflareAPIKey() throws {
        guard !isRunning, !isStarting else { return }
        try CloudflareAPIKeyStore.deleteAPIKey()
        hasCloudflareAPIKey = false
    }

    func enableOnlineIndexTranslation() {
        guard !isRunning, !isStarting else { return }
        useAppleDefaultMode()
        isJevSelectionEnabled = false
        localTranslation.onlineIndex = true
    }

    func savedTranscriptAIModel(mediaTranslator: VideoSubtitleTranslator? = nil) -> TranscriptAIModel {
        if let mediaTranslator {
            return mediaTranslator.textModel(cloudflare: localTranslation.cloudflareConfiguration)
        }
        if isUsingLocalTranslation {
            if localTranslation.usesCloudflare { return .cloudflare(localTranslation.cloudflareConfiguration) }
            if localTranslation.usesOnlineIndex { return .index }
            return .local(localTranslation)
        }
        switch ProcessingEngine.current(for: self) {
        case .openAI:
            if openAITranslationModel.usesTextTranslation { return .openAI }
            return .unavailable("OpenAI · " + (openAITranscriptionModel.isEnabled ? openAITranscriptionModel.title : openAITranslationModel.title))
        case .gemini: return .unavailable(geminiTranslationModel.title)
        case .qwen: return .unavailable(qwenTranslationModel.title)
        case .grok: return .unavailable(grokTranscriptionModel.title)
        case .meta: return .unavailable(metaTranscriptionModel.title)
        case .azure: return .unavailable(azureTranscriptionModel.title)
        case .nari: return .unavailable(nariTranscriptionModel.title)
        case .apple, .indexOnline, .cloudflare:
            return .unavailable(isTranscribeOnlyMode ? recognitionEngineTitle : AppText.ui("Apple 翻译", "Apple Translation", "Apple 翻訳"))
        }
    }

    private var storedAppleTranslationQuality: AppleTranslationQuality = .realtime
    private(set) var isUsingAppleRealtimeFallback = false
    private(set) var didKeepOriginalForAppleProtectedTerms = false
    var appleTranslationQuality: AppleTranslationQuality {
        get { storedAppleTranslationQuality }
        set {
            guard !isRunning, !isStarting, newValue != storedAppleTranslationQuality else { return }
            storedAppleTranslationQuality = newValue
            isUsingAppleRealtimeFallback = false
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            if !isRestoringSelectedSettings { refreshModelAvailability() }
        }
    }
    private var storedAppleProtectedTermsText = ""
    var appleProtectedTermsText: String {
        get { storedAppleProtectedTermsText }
        set {
            guard !isRunning, !isStarting else { return }
            let bounded = String(newValue.prefix(8_000))
            guard bounded != storedAppleProtectedTermsText else { return }
            storedAppleProtectedTermsText = bounded
            didKeepOriginalForAppleProtectedTerms = false
            persistSelectedSettings()
            resetTranslationCache()
        }
    }
    var appleTranslationOptions: AppleTranslationOptions {
        AppleTranslationOptions(
            quality: appleTranslationQuality,
            protectedTerms: AppleTranslationOptions.parseProtectedTerms(appleProtectedTermsText)
        )
    }
    var supportsAppleTranslationOptions: Bool {
        if #available(macOS 26.4, *) { return true }
        return false
    }
    var isUsingAppleTextTranslation: Bool {
        !isUsingLocalTranslation && !isTranscribeOnlyMode && !openAITranslationModel.isEnabled
            && !geminiTranslationModel.isEnabled && !isUsingQwenTranslation
    }
    var isJevSelectionEnabled = false {
        didSet {
            persistSelectedSettings()
            jevSelectionStatus = JevCopy.ready
        }
    }
    var isJevSelectionAvailable: Bool {
        false // Jev is paused; legacy preferences must never activate requests.
    }
    var processingEngineTitle: String {
        let quality = isUsingAppleTextTranslation && appleTranslationOptions.effectiveQuality == .highQuality
            ? " · " + (isUsingAppleRealtimeFallback ? AppleTranslationCopy.fallbackTitle : AppleTranslationCopy.title(for: .highQuality)) : ""
        if isUsingLocalTranslation {
            let provider = localTranslation.usesCloudflare ? CloudflareCopy.title : localTranslation.usesOnlineIndex ? AppText.ui("Index 在线翻译", "Index Online Translation", "Index オンライン翻訳") : "LM Studio"
            return "\(recognitionEngineTitle) + \(provider) · \(localTranslation.activeModelID)"
        }
        if openAITranslationModel.usesTextTranslation {
            if isUsingGPTTranscriptionMode { return "GPT-Live-Transcribe + \(openAITranslationModel.title)" }
            return "\(recognitionEngineTitle) + OpenAI · \(openAITranslationModel.title)"
        }
        let engine = ProcessingEngine.current(for: self)
        if engine == .apple || engine == .indexOnline {
            if isTranscribeOnlyMode { return recognitionEngineTitle }
            if whisperRecognitionEnabled && isUsingAppleTextTranslation {
                let apple = AppText.ui("Apple 翻译", "Apple Translation", "Apple 翻訳")
                return "\(recognitionEngineTitle) + \(apple)" + quality
            }
        }
        return engine.title + (isUsingJevSelection ? " + Jev" : "") + quality
    }
    var isUsingJevSelection: Bool { !isUsingLocalTranslation && isJevSelectionEnabled && isJevSelectionAvailable }

    var isTranscriptLintEnabled = false {
        didSet { persistSelectedSettings() }
    }
    var isTranscriptPersistenceEnabled = false {
        didSet {
            persistSelectedSettings()
            guard !isTranscriptPersistenceEnabled else { return }

            transcriptCheckpointTask?.cancel()
            transcriptCheckpointTask = nil
            activeAutosaveSourceText = ""
            activeAutosaveTranslatedText = ""
            activeAutosaveBaseFileName = nil
        }
    }
    var savesTranscriptTimestamps = false {
        didSet { persistSelectedSettings() }
    }
    var floatingCaptionDisplayMode = FloatingCaptionDisplayMode.originalAndTranslation {
        didSet {
            if isTranscribeOnlyMode, floatingCaptionDisplayMode != .original {
                floatingCaptionDisplayMode = .original
                return
            }
            if oldValue != floatingCaptionDisplayMode { resetFloatingCaptionHistory() }
            persistSelectedSettings()
        }
    }
    var floatingCaptionTextSize = FloatingCaptionTextSize.medium {
        didSet { persistSelectedSettings() }
    }
    var floatingCaptionCustomPointSize = FloatingCaptionAppearance.defaultCustomPointSize {
        didSet {
            let clamped = FloatingCaptionAppearance.clampedCustomPointSize(floatingCaptionCustomPointSize)
            guard floatingCaptionCustomPointSize == clamped else {
                floatingCaptionCustomPointSize = clamped
                return
            }
            persistSelectedSettings()
        }
    }
    var floatingCaptionWindowWidth = FloatingCaptionAppearance.defaultWindowWidth {
        didSet {
            let width = FloatingCaptionAppearance.clampedWindowWidth(floatingCaptionWindowWidth)
            if floatingCaptionWindowWidth != width { floatingCaptionWindowWidth = width }
            if oldValue != width { persistSelectedSettings() }
        }
    }
    var floatingCaptionLineCount = FloatingCaptionLineCount.three {
        didSet { persistSelectedSettings() }
    }
    var keepsFloatingCaptionAboveOtherWindows = true {
        didSet { persistSelectedSettings() }
    }
    var floatingCaptionStability = FloatingCaptionStability.balanced {
        didSet { persistSelectedSettings() }
    }
    var floatingCaptionTextAlignment = FloatingCaptionTextAlignment.leading {
        didSet { persistSelectedSettings() }
    }
    var floatingCaptionStyle = FloatingCaptionStyle.standard {
        didSet { persistSelectedSettings() }
    }
    var isPreviewingFloatingCaptions = false {
        didSet {
            if oldValue != isPreviewingFloatingCaptions { resetFloatingCaptionHistory() }
        }
    }
    var floatingCaptionTextColorHex = FloatingCaptionAppearance.defaultTextColorHex {
        didSet { persistSelectedSettings() }
    }
    var floatingCaptionBackgroundColorHex = FloatingCaptionAppearance.defaultBackgroundColorHex {
        didSet { persistSelectedSettings() }
    }
    var floatingCaptionBackgroundOpacity = FloatingCaptionAppearance.defaultBackgroundOpacity {
        didSet {
            let clamped = FloatingCaptionAppearance.clampedOpacity(floatingCaptionBackgroundOpacity)
            guard floatingCaptionBackgroundOpacity == clamped else {
                floatingCaptionBackgroundOpacity = clamped
                return
            }
            persistSelectedSettings()
        }
    }
    /// Text width the floating window currently offers, reported by the view so
    /// captions wrap to the real width instead of a per-size estimate. `0` means
    /// unknown and falls back to the estimate.
    var floatingCaptionMeasuredTextWidth: CGFloat = 0
    /// Available caption content height reported by the floating window. Extreme
    /// font and line-count combinations reduce their effective line count to
    /// stay inside the current window instead of clipping a fixed block.
    var floatingCaptionMeasuredContentHeight: CGFloat = 0
    var paragraphBreakSilenceInterval = 5.0 {
        didSet { persistSelectedSettings() }
    }
    var savedTranscriptContentMode = SavedTranscriptContentMode.original {
        didSet { persistSelectedSettings() }
    }
    var sessionDurationMode = SessionDurationMode.standard {
        didSet { persistSelectedSettings() }
    }
    var isAppleSourceAutoDetectionEnabled = false {
        didSet {
            persistSelectedSettings()
            resetTranslationCache()
            resetDubbingProgress()
            refreshModelAvailability()
        }
    }
    var isPreparingWhisperModel = false
    var whisperRecognitionEnabled = false { didSet { persistSelectedSettings(); captionLatencyReadings.removeAll() } }
    var nemotronRecognitionEnabled = false { didSet { persistSelectedSettings(); captionLatencyReadings.removeAll() } }
    var nemotronRuntimeFolder = NemotronSpeechTranscriber.defaultRuntimeFolder { didSet { persistSelectedSettings() } }
    var multitalkerRecognitionEnabled = false { didSet { persistSelectedSettings(); captionLatencyReadings.removeAll() } }
    var speechActivity = SpeechActivitySettings.balanced { didSet { persistSelectedSettings() } }
    var qwenASRModel = "" { didSet { persistSelectedSettings(); captionLatencyReadings.removeAll() } }
    var localRecognitionEngine: String {
        get { multitalkerRecognitionEnabled && whisperRecognitionEnabled ? "multitalker" : !whisperRecognitionEnabled ? "apple" : (nemotronRecognitionEnabled ? (qwenASRModel.isEmpty ? "nemotron" : "qwen") : "whisper") }
        set {
            guard newValue != "apple" || PlatformSupport.supportsAppleSpeech else { return }
            multitalkerRecognitionEnabled = newValue == "multitalker"
            if newValue == "qwen" { if qwenASRModel.isEmpty { qwenASRModel = "Qwen/Qwen3-ASR-1.7B" } } else { qwenASRModel = "" }
            nemotronRecognitionEnabled = newValue == "nemotron" || newValue == "qwen" || newValue == "multitalker"
            whisperRecognitionEnabled = newValue != "apple"
        }
    }
    private var whisperModelFolders: [String: String] = [:]
    var whisperModel = "base" { didSet { persistSelectedSettings() } }
    var whisperModelFolder: String {
        get {
            if let path = whisperModelFolders[whisperModel],
               WhisperModelFiles.isUsable(folder: URL(fileURLWithPath: path), model: whisperModel) { return path }
            let cached = WhisperModelFiles.defaultFolder(base: whisperModelsDirectory, model: whisperModel)
            return WhisperModelFiles.isUsable(folder: cached, model: whisperModel) ? cached.path : ""
        }
        set {
            if newValue.isEmpty { whisperModelFolders[whisperModel] = nil }
            else if WhisperModelFiles.isUsable(folder: URL(fileURLWithPath: newValue), model: whisperModel) {
                whisperModelFolders[whisperModel] = newValue
            }
            persistSelectedSettings()
        }
    }
    var recognitionEngineTitle: String { multitalkerRecognitionEnabled && whisperRecognitionEnabled ? AppText.ui("Multitalker Parakeet · 0.6B（段尾校正）", "Multitalker Parakeet · 0.6B (Segment-End Correction)", "Multitalker Parakeet · 0.6B（区間確定時に補正）") : !whisperRecognitionEnabled ? "Apple Speech" : (nemotronRecognitionEnabled ? (qwenASRModel.isEmpty ? "Nemotron 3.5 · 0.6B" : "Qwen3-ASR · " + (qwenASRModel.contains("1.7B") ? "1.7B" : "0.6B")) : "WhisperKit · \(whisperModel)") }
    var whisperModelsDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AirTranslate/WhisperKit", isDirectory: true)
    }
    var audioOnlySystemCapture = false {
        didSet { persistSelectedSettings() }
    }
    var audioInputSource = AudioInputSource.systemAudio {
        didSet { persistSelectedSettings() }
    }
    var selectedMicrophoneInputDeviceID = MicrophoneInputDevice.systemDefaultID {
        didSet { persistSelectedSettings() }
    }
    var microphoneInputDevices = MicrophoneDeviceCatalog.availableInputDevices()
    private enum CaptureStatusCopy {
        case ready, stopped, paused, transcriptSaved
        case listening(AudioInputSource)

        var text: String {
            switch self {
            case .ready: AppText.ready
            case .stopped: AppText.stopped
            case .paused: AppText.paused
            case .transcriptSaved: AppText.transcriptSavedToast
            case let .listening(source): AppText.listeningForSpeech(from: source)
            }
        }
    }

    private var captureStatusCopy: CaptureStatusCopy? = .ready
    private var detailedStatusMessage = ""
    var statusMessage: String {
        get { captureStatusCopy?.text ?? detailedStatusMessage }
        set {
            captureStatusCopy = nil
            detailedStatusMessage = newValue
        }
    }
    var captureStartFailureMessage: String?
    var captureStartRecoveryAction: CaptureStartRecoveryAction?
    var toastMessage: String?
    var toastSequence = 0
    var floatingNoticeText: String?
    var lines: [CaptionLine] = []
    var savedTranscripts: [SavedTranscript] = []
    var selectedSavedTranscriptID: String?
    var savedDraftTitle = ""
    var isGeneratingSavedTitle = false
    var savedTitleMessage: String?
    private var savedTitleTask: Task<Void, Never>?
    private var savedTitleRequestID = UUID()
    private var savedTranscriptPolishTask: Task<Void, Never>?
    private var transcriptCleanupRequestID = UUID()
    var savedDraftSourceText = ""
    var savedDraftTranslationText = ""
    var pendingAutoDetectionLanguageChange: AutoDetectionLanguageChangeConfirmation?
    var isTranscriptCleanupRunning = false
#if DEBUG
    var transcriptAIServiceForTesting: TranscriptAIService?
    var transcriptAIKeyReaderForTesting: ((TranscriptAIModel) throws -> String?)?
#endif
    private(set) var latestAudioLevel: Float?
    var modelAvailabilityByModelID = Dictionary(
        uniqueKeysWithValues: IntelligenceModel.allCases.map {
            ($0.id, ModelAvailability.checking(for: $0))
        }
    )

    private let systemAudioCapture = SystemAudioCapture()
    private let microphoneAudioCapture = MicrophoneAudioCapture()
    @ObservationIgnored private var transcriber = LiveSpeechTranscriber()
    @ObservationIgnored private var whisperTranscriber: any LocalSpeechTranscriber = WhisperKitSpeechTranscriber()
    @ObservationIgnored private let floatingCaptionLayoutCache = FloatingCaptionLayoutCache()
    @ObservationIgnored private var openAITranscriber = OpenAIRealtimeTranscriber()
    @ObservationIgnored var videoTranscriptionContext: (@MainActor () async -> VideoTranscriptionContext?)?
    @ObservationIgnored private var geminiLiveTranslator = GeminiLiveTranslationService()
    @ObservationIgnored private var geminiSessionRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var metaVoiceTranscriber = MetaVoiceTranscribeService()
    @ObservationIgnored private var metaSessionRefreshTask: Task<Void, Never>?
    @ObservationIgnored nonisolated private let audioSamplePipelineRegistry = AudioSamplePipelineRegistry()
    @ObservationIgnored nonisolated private let openAITranscriptMailbox = OpenAITranscriptMailbox()
    private let translator: AppleTranslationService
    private let openAITranslator = OpenAITranslationService()
    private let speechOutput = TranslatedSpeechOutput()
    private let geminiSpeechOutput = GeminiSpeechOutput()
    private let maiSpeechOutput = MAIVoiceSpeechOutput()
    private let openAIRealtimeAudioOutput = OpenAIRealtimeAudioOutput()
    private let spellChecker = NSSpellChecker.shared
    private let spellDocumentTag = NSSpellChecker.uniqueSpellDocumentTag()
    private let modelAvailabilityProvider: ((LanguageOption, LanguageOption) async -> [String: ModelAvailability])?
    private let modelAssetDownloader: ((IntelligenceModel, LanguageOption, LanguageOption) async throws -> Void)?
    private let translationAssetDownloader = TranslationAssetDownloader()
    private let translationSessionPreparer: (
        @Sendable (LanguageOption, LanguageOption, IntelligenceModel) async throws -> Void
    )?
    private let transcriptsDirectoryOverride: URL?
    private let settingsDefaults: UserDefaults
    private var audioSampleCount = 0
    private var lastRecognizedText = ""
    private var lastRecognizedWasFinal = false
    private var lastRecognitionAt = Date.distantPast
    private var currentLineID: UUID?
    private var lastCaptionPresentationUpdateAt = Date.distantPast
    private var pendingCaptionPresentation: PendingCaptionPresentation?
    private var captionPresentationTask: Task<Void, Never>?
    private var pendingRecognizedCaption: PendingRecognizedCaption?
    private var recognizedCaptionDeliveryTask: Task<Void, Never>?
    private var lastRecognizedCaptionDeliveryAt = Date.distantPast
    private var isLargeTranscriptRecognitionCoalescingActive = false
#if DEBUG
    var usesManualCaptionDeliveryForTesting = false
    var jevSelectionForTesting: (@MainActor @Sendable (JevTranscriptSelectionInput) async throws -> JevTranscriptSelection)?
    var jevBatchSelectionForTesting: (@MainActor @Sendable ([JevTranscriptSelectionInput]) async throws -> [JevTranscriptSelection])?
    var bufferedJevSelectionCountForTesting: Int { bufferedJevSelections.count }
    var translationForTesting: (@MainActor @Sendable (TranslationInvocationForTesting) async throws -> String)?
    var translationEventForTesting: ((String, UUID, [String: Double]) -> Void)?

    var pendingTranslationSourceTextForTesting: String { pendingTranslationSourceText }
    @ObservationIgnored private(set) var floatingPresentationWorkCountForTesting = 0
    var floatingPresentationHasPendingTasksForTesting: Bool {
        floatingPresentationTask != nil || floatingTranslationHoldTask != nil || floatingHistoryExpiryTask != nil
    }
    var floatingHistoryHasPendingExpiryForTesting: Bool { floatingHistoryExpiryTask != nil }
    @ObservationIgnored private(set) var floatingHistoryExpirySchedulesForTesting = 0

    func completeFloatingHistoryExpiryForTesting(scheduledFor deadline: Date, now: Date) {
        completeFloatingHistoryExpiry(scheduledFor: deadline, now: now)
    }

    func receiveCaptionForTesting(_ text: String, metadata: AppleSpeechRecognitionMetadata? = nil) {
        enqueueRecognizedCaption(sourceText: text, recognizedLanguage: .english, confidence: 0.9, metadata: metadata)
    }

    func flushCaptionDeliveryForTesting() {
        flushPendingRecognizedCaption()
        flushPendingCaptionPresentation()
    }

    func completeAppleTranslationForTesting(_ text: String, requestedLine: CaptionLine, metadata: AppleSpeechRecognitionMetadata) {
        updateTranslation(text, for: requestedLine, matching: requestedLine.sourceText, appleIdentity: AppleTranslationRequestIdentity(
            lineID: requestedLine.id, sourceText: requestedLine.sourceText,
            segmentID: metadata.segmentID, revision: metadata.revision, isFinal: metadata.isFinal
        ))
    }

    func unspokenAppleTextForTesting(_ text: String, lineID: UUID) -> String? {
        unspokenTranslatedText(text, isFinal: true, appleLineID: lineID)
    }
#endif
    private var transcriptCleanupTask: Task<Void, Never>?
    private var punctuatedDisplayByLine: [UUID: (source: String, display: String)] = [:]
    var contextualCaptionCorrectionEnabled = true {
        didSet {
            if !contextualCaptionCorrectionEnabled { contextualCaptionCorrectionTask?.cancel() }
            persistSelectedSettings()
        }
    }
    @ObservationIgnored private var contextualCaptionCorrectionTask: Task<Void, Never>?
    @ObservationIgnored private var lastReviewedCaptionID: UUID?
    @ObservationIgnored private var lastCaptionReviewAt = ContinuousClock.Instant.now - .seconds(8)
    private var translationTask: Task<Void, Never>?
    private var translationDriverID: UUID?
    private var translationOperationTask: Task<String, Error>?
    private var activeTranslationRequest: ActiveTranslationRequest?
    private var translationTaskGeneration = 0
    private var translationSessionWarmupTask: Task<Void, Never>?
    private var translationSessionWarmupGeneration: UInt64?
    private var latestTranslationRequest: TranslationRequest?
    private var orderedTranslationRequests: [TranslationRequest] = []
    private var translationBurstStartedAt = Date.distantPast
    private var committedSourceText = ""
    private var currentPartialText = ""
    private var currentPartialLanguage: LanguageOption?
    private var appleRolloverReplayGuard: (lineID: UUID, units: [TranscriptUnit])?
    private var pendingParagraphBreakBeforePartial = false
    private(set) var isFloatingCaptionPresentationActive = false
    private(set) var floatingCaptionHistory = FloatingCaptionHistory()
    private var floatingRecognitionIdentity: FloatingCaptionIdentity?
    private var floatingPresentedSourceIdentity: FloatingCaptionIdentity?
    private var floatingQueuedSourceIdentity: FloatingCaptionIdentity?
    private var floatingDisplayTranslationIdentity: FloatingCaptionIdentity?
    private var floatingQueuedTranslationIdentity: FloatingCaptionIdentity?
    @ObservationIgnored private var floatingHistoryExpiryTask: Task<Void, Never>?
    @ObservationIgnored private var floatingHistoryScheduledExpiry: Date?
    private var floatingCommittedSourceText = ""
    private var floatingCurrentPartialText = ""
    private var pendingFloatingParagraphBreakBeforePartial = false
    private var floatingPresentedSourceText = ""
    private var floatingQueuedSourceText = ""
    private var floatingPresentedAt = Date.distantPast
    private var floatingPresentedUnreadLength = 0
    private var appleAutoDetectionPreferredLanguage: LanguageOption?
    private var floatingDisplayTranslationText = ""
    private var floatingDisplayTranslationSourceText = ""
    private var floatingQueuedTranslationText = ""
    private var floatingQueuedTranslationSourceText = ""
    private var floatingTranslationPresentedAt = Date.distantPast
    private var floatingTranslationUnreadLength = 0
    private var floatingTranslationHoldTask: Task<Void, Never>?
    private var floatingPresentationTask: Task<Void, Never>?
    private var sourceLanguageByLineID: [UUID: LanguageOption] = [:]
    private var pendingTranslationSourceText = ""
    private var translationSegmentCache = TranslationSegmentCache(
        capacity: TranslationSessionStore.maxTranslationCacheEntries
    )
    private var appleRecognitionTranslationPolicy: AppleRecognitionTranslationPolicy {
        isUsingLocalTranslation
            ? AppleRecognitionTranslationPolicy(partialCadence: 0.25, smallPartialSilenceFallback: 0.25)
            : AppleRecognitionTranslationPolicy()
    }
    private var appleRecognitionTranslationState = AppleRecognitionTranslationPolicy.State()
    private var appleSpeechSegmentIDByLineID: [UUID: String] = [:]
    private var appleSpeechRevisionByLineID: [UUID: Int] = [:]
    private var appleSmallPartialFlushTask: Task<Void, Never>?
    private var openAISystemAudioDraft: (text: String, language: LanguageOption)?
    private var openAISystemAudioDraftTask: Task<Void, Never>?
    private var realtimeTranslationSourceText = ""
    private var realtimeTranslationOnlyText = ""
    private var realtimeTranslationParagraphs = RealtimeTranslationParagraphs()
    private var geminiLiveParagraphs = RealtimeTranslationParagraphs()
    private var geminiLiveInputTranscriptText = ""
    private var geminiLiveOutputTranscriptText = ""
    private var metaActiveTurnID: Int32?
    private var metaTurnLineIDs: [Int32: UUID] = [:]
    private var metaTurnSpeakerLabels: [Int32: String] = [:]
    private var metaSavedTranscriptText = ""
    private var activeAutosaveSourceText = ""
    private var activeAutosaveTranslatedText = ""
    private var activeAutosaveBaseFileName: String?
    private var transcriptStartedAt: Date?
    private var transcriptCheckpointTask: Task<Void, Never>?
    private let transcriptCheckpointInterval: TimeInterval
    private var isRestoringSelectedSettings = false
    private var isUpdatingLanguagePair = false
    private var modelAvailabilityTask: Task<Void, Never>?
    private var modelAssetDownloadTask: Task<Void, Never>?
    private var modelAssetDownloadRequest: ModelAssetDownloadRequest?

    private struct ModelAssetDownloadRequest {
        let id = UUID()
        let model: IntelligenceModel
        let configuration: StartConfiguration
        let startsAfterDownload: Bool

        var affectedModels: [IntelligenceModel] {
            model == .appleSystem ? [.appleSystem, .appleSpeechOnly, .appleOnDevice] : [model, .appleSystem]
        }
    }

    var isDownloadingModelAssets: Bool { modelAssetDownloadRequest != nil }
    private var toastDismissTask: Task<Void, Never>?
    private var transcribeOnlyNoticeDismissTask: Task<Void, Never>?
    private var captureStartTask: Task<Void, Never>?
    private var activeCaptureStartGeneration: UInt64?
#if DEBUG
    private var permissionSuspendedStartContinuations: [UInt64: CheckedContinuation<Void, Never>] = [:]
#endif
    private var captureStopTask: Task<Void, Never>?
    private var localTranslationFinishTask: Task<Void, Never>?
    private var openAITranscriptionFinishTask: Task<Void, Never>?
    var isFinishingLocalTranslation: Bool { localTranslationFinishTask != nil }
    var isFinishingOpenAITranscription: Bool { openAITranscriptionFinishTask != nil }
    private var pipelineLifecycle = PipelineLifecycleState()
    private var activeCaptionerGeneration: UInt64?
    private var dubbingSpeechProgress = DubbingSpeechProgress()
    private var appleDubbingProgressByLineID: [UUID: DubbingSpeechProgress] = [:]
    private var appleDubbingLineOrder: [UUID] = []
    private var hasShownTranscribeOnlyNoticeForCurrentActivation = false
    private var floatingCaptionDisplayModeBeforeTranscribeOnly: FloatingCaptionDisplayMode?
    private var appleVoiceOutputEnabled: Bool {
        get { false }
        set { }
    }
    private var providerVoiceOutputEnabled: Bool {
        get { false }
        set { }
    }
    private var isApplyingVoiceOutputDefault = false

    private enum SavedTranscriptPart {
        case original
        case translation
    }

    private var usesLongSessionMode: Bool {
        sessionDurationMode == .thirtyMinutesOrMore
    }

    var shouldCoalesceTranscriptAutoScroll: Bool {
        isRunning || usesLongSessionMode
    }

    var isUsingOpenAIRealtime: Bool {
        openAITranscriptionModel.isEnabled || openAITranslationModel.isSupportedLiveTranslationModel
    }

    var isUsingGPTTranscriptionMode: Bool {
        openAITranscriptionModel == .gptLiveTranscribe
    }

    var isUsingOpenAIRealtimeTranslation: Bool {
        openAITranslationModel.usesRealtimeAudioTranslation
    }

    var isUsingGeminiTranslation: Bool {
        geminiTranslationModel.isTranslation
    }

    var isUsingGemini: Bool {
        geminiTranslationModel.isEnabled
    }

    var isUsingGeminiTranscriptionMode: Bool {
        geminiTranslationModel.isTranscription
    }

    var isUsingMetaScribe: Bool {
        metaTranscriptionModel.isEnabled
    }

    var isUsingNariSTT: Bool {
        nariTranscriptionModel.isEnabled
    }

    var isUsingGrokSTT: Bool {
        grokTranscriptionModel.isEnabled
    }

    private var usesAppleCaptionRollover: Bool {
        isRunning
            && !isUsingOpenAIRealtime
            && !isUsingGeminiTranscriptionMode
            && !isUsingMetaScribe
            && !isUsingAzureMAI
            && !isUsingNariSTT
            && !isUsingGrokSTT
            && !isUsingQwenTranslation
    }

    var isUsingProviderTranscriptionMode: Bool {
        (isUsingGPTTranscriptionMode && !openAITranslationModel.usesTextTranslation) || isUsingGeminiTranscriptionMode
    }

    var isUsingProviderRealtimeTranslation: Bool {
        isUsingQwenTranslation || isUsingOpenAIRealtimeTranslation || isUsingGeminiTranslation
    }

    var isTranscribeOnlyMode: Bool {
        selectedModel == .appleSpeechOnly || isUsingProviderTranscriptionMode
    }

    var liveOutputMode: LiveOutputMode {
        isTranscribeOnlyMode ? .transcription : .translation
    }

    private struct SavedTranscriptFile {
        let fileName: String
        let previewText: String
        let updatedAt: Date
    }

    private struct PartialSavedTranscript {
        var original: SavedTranscriptFile?
        var translation: SavedTranscriptFile?
    }

    init(
        appleTranslationService: AppleTranslationService = AppleTranslationService(),
        modelAvailabilityProvider: ((LanguageOption, LanguageOption) async -> [String: ModelAvailability])? = nil,
        modelAssetDownloader: ((IntelligenceModel, LanguageOption, LanguageOption) async throws -> Void)? = nil,
        translationSessionPreparer: (
            @Sendable (LanguageOption, LanguageOption, IntelligenceModel) async throws -> Void
        )? = nil,
        settingsDefaults: UserDefaults = .standard,
        transcriptsDirectoryURL: URL? = nil,
        transcriptCheckpointInterval: TimeInterval = TranslationSessionStore.defaultTranscriptCheckpointInterval,
        usesOpenAILiveByDefault: Bool = false
    ) {
        self.translator = appleTranslationService
        self.modelAvailabilityProvider = modelAvailabilityProvider
        self.modelAssetDownloader = modelAssetDownloader
        self.translationSessionPreparer = translationSessionPreparer
        self.settingsDefaults = settingsDefaults
        self.transcriptsDirectoryOverride = transcriptsDirectoryURL
        self.transcriptCheckpointInterval = transcriptCheckpointInterval
        let usesNewLiveDefault = usesOpenAILiveByDefault && [
            SettingsKey.selectedModelID, SettingsKey.openAITranscriptionModelID, SettingsKey.openAITranslationModelID,
            SettingsKey.geminiTranslationModelID, SettingsKey.metaTranscriptionModelID,
            SettingsKey.grokTranscriptionModelID, SettingsKey.nariTranscriptionModelID,
            "qwenTranslationModelID", "localTranslationConfiguration"
        ].allSatisfy { settingsDefaults.object(forKey: $0) == nil }
        restoreSelectedSettings()
        if usesNewLiveDefault {
            useGPTLiveTranslationMode()
        }
        if settingsDefaults.bool(forKey: "graniteRecognitionEnabled") {
            if whisperRecognitionEnabled { localRecognitionEngine = "nemotron" }
            settingsDefaults.removeObject(forKey: "graniteRecognitionEnabled")
        }
        if !PlatformSupport.supportsAudioTap { audioOnlySystemCapture = false }
        if !PlatformSupport.supportsAppleSpeech {
            if !whisperRecognitionEnabled { localRecognitionEngine = "nemotron" }
            storedLocalTranslation.enabled = true
        }
        geminiSpeechOutput.onFailure = { [weak self] in
            self?.statusMessage = AppText.geminiSpeechOutputFailed
        }
        maiSpeechOutput.onFailure = { [weak self] error in
            self?.statusMessage = error.localizedDescription
        }
        applyTranslatedVoiceVolume()
        syncLiveOutputModeWithLanguagePair()
        systemAudioCapture.delegate = self
        microphoneAudioCapture.delegate = self
        transcriber.delegate = self
        openAITranscriber.delegate = self
        configureOpenAITranscriptDelivery(for: openAITranscriber)
        geminiLiveTranslator.delegate = self
        metaVoiceTranscriber.delegate = self
        loadSavedTranscripts()
        loadProductHuntScreenshotDemoIfRequested()
        refreshModelAvailability()
    }

    private func loadProductHuntScreenshotDemoIfRequested() {
        guard ProcessInfo.processInfo.environment["AIRTRANSLATE_PRODUCT_HUNT_SCREENSHOTS"] == "1" else {
            return
        }

        let now = Date()
        hasOpenAIAPIKey = false
        lines = [
            CaptionLine(
                sourceText: "The speaker is explaining how the product roadmap changes when customers need live translation during meetings.",
                translatedText: "The speaker is explaining how the product roadmap changes when customers need live translation during meetings.",
                translatedSourceText: "The speaker is explaining how the product roadmap changes when customers need live translation during meetings.",
                createdAt: now.addingTimeInterval(-12),
                isFinal: true
            ),
            CaptionLine(
                sourceText: "AirTranslate keeps captions visible while you watch a lecture, interview, stream, or video on your Mac.",
                translatedText: "AirTranslate keeps captions visible while you watch a lecture, interview, stream, or video on your Mac.",
                translatedSourceText: "AirTranslate keeps captions visible while you watch a lecture, interview, stream, or video on your Mac.",
                createdAt: now,
                isFinal: true
            ),
        ]

        let demoTranscript = SavedTranscript(
            id: "product-hunt-demo",
            sourceFileName: "product-hunt-demo_original.txt",
            translationFileName: "product-hunt-demo_translation.txt",
            sourceText: "AirTranslate keeps captions visible while you watch a lecture, interview, stream, or video on your Mac.",
            translatedText: "AirTranslate keeps captions visible while you watch a lecture, interview, stream, or video on your Mac.",
            updatedAt: now
        )
        savedTranscripts = [demoTranscript]
        selectedSavedTranscriptID = demoTranscript.id
        savedDraftSourceText = demoTranscript.sourceText
        savedDraftTranslationText = demoTranscript.translatedText ?? ""
    }

    func start() {
        guard !isRunning, !isStarting else { return }
        cancelSavedTitleGeneration()
        cancelTranscriptCleanup()

        if whisperRecognitionEnabled && usesAppleSpeechTranscriber(for: currentStartConfiguration()) {
            if multitalkerRecognitionEnabled && !sourceLanguage.id.lowercased().hasPrefix("en") {
                presentCaptureStartFailure(
                    AppText.ui("Multitalker Parakeet 仅支持英语，请切换源语言或识别引擎。", "Multitalker Parakeet supports English only. Change the source language or engine.", "Multitalker Parakeet は英語のみ対応しています。原文の言語またはエンジンを変更してください。"),
                    recoveryAction: .generalSettings
                )
                return
            }
            guard isUsingLocalTranslation || isTranscribeOnlyMode || openAITranslationModel.usesTextTranslation || PlatformSupport.supportsAppleSpeech else {
                presentCaptureStartFailure(
                    AppText.ui("使用本地识别时，请选择本地模型翻译、Index 在线翻译或仅转写。", "Choose local model translation, Index online translation, or transcription only with this recognition engine.", "この認識エンジンを使用する場合は、ローカルモデル翻訳、Index オンライン翻訳、または文字起こしのみを選んでください。"),
                    recoveryAction: .generalSettings
                )
                return
            }
            guard !isPreparingWhisperModel, !ASRModelManager.shared.isBusy else {
                presentCaptureStartFailure(
                    AppText.ui("请等待模型操作完成，或先取消下载。", "Wait for the model operation to finish or cancel the download.", "モデルの処理が終わるまで待つか、ダウンロードをキャンセルしてください。"),
                    recoveryAction: .generalSettings
                )
                return
            }
            if nemotronRecognitionEnabled {
                do {
                    if multitalkerRecognitionEnabled { try NemotronSpeechTranscriber.validateMultitalker(folder: nemotronRuntimeFolder) }
                    else { try ManagedASRRuntime.validate(ManagedASRRuntime.modelID(qwen: qwenASRModel)) }
                } catch {
                    presentCaptureStartFailure(error.localizedDescription, recoveryAction: .generalSettings)
                    return
                }
            } else if whisperModelFolder.isEmpty {
                presentCaptureStartFailure(
                    AppText.ui("请先在 General 的识别引擎设置中下载或选择 WhisperKit 模型。", "Download or choose a WhisperKit model in Settings → General.", "「設定 → 一般」で WhisperKit モデルをダウンロードするか選択してください。"),
                    recoveryAction: .generalSettings
                )
                return
            }
        }
        if isUsingLocalTranslation {
            do {
                if localTranslation.usesCloudflare && !hasCloudflareAPIKey { throw CloudflareTranslationError.missingKey }
                _ = try localTranslation.validatedBaseURL()
                try localTranslation.validateModel()
            } catch {
                presentCaptureStartFailure(error.localizedDescription,
                    recoveryAction: localTranslation.usesCloudflare ? .cloudflareSettings : .generalSettings)
                return
            }
        }
        let readiness = startReadinessAssessment()
        guard readiness.canStart else {
            if readiness.issue == .localAssetsDownloadRequired,
               let model = requiredLocalModelForStart {
                dismissCaptureStartFailure()
                downloadRequiredModelAssetsThenStart(model)
                return
            }
            presentCaptureStartFailure(
                statusMessage(for: readiness),
                recoveryAction: recoveryAction(for: readiness)
            )
            return
        }

        isPreviewingFloatingCaptions = false
        captureStartFailureMessage = nil
        captureStartRecoveryAction = nil
        invalidateCaptureStartAttempt()
        let configuration = currentStartConfiguration()
        let generation = pipelineLifecycle.beginStart(configuration: configuration)
        activeCaptureStartGeneration = generation
        isPaused = false
        setCaptionersPaused(false)
        isStarting = true
        statusMessage = configuration.audioInputSource == .microphone
            ? AppText.checkingMicrophonePermission
            : (configuration.audioOnlySystemCapture ? AppText.ui("准备纯音频采集…", "Preparing audio-only capture…", "音声のみの収録を準備中…") : AppText.checkingScreenPermission)

        captureStartTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.completeCaptureStartAttempt(generation: generation) }
            do {
                if let captureStopTask {
                    await captureStopTask.value
                    self.captureStopTask = nil
                }
                try validatePipelineStart(generation: generation, configuration: configuration)
                if configuration.openAITranslationModel.isEnabled || configuration.openAITranscriptionModel.isEnabled {
                    statusMessage = AppText.ui("正在读取 OpenAI 密钥…", "Reading the OpenAI key…", "OpenAI キーを読み取り中…")
                    // Resolve authorization before starting audio capture. Translation requests
                    // reuse the in-memory credential instead of prompting for each caption.
                    try await Task.detached(priority: .userInitiated) {
                        guard let key = try OpenAIAPIKeyStore.readAPIKey(retryAfterFailure: true), !key.isEmpty else {
                            throw OpenAITranslationError.missingAPIKey
                        }
                    }.value
                    try validatePipelineStart(generation: generation, configuration: configuration)
                }
                if configuration.audioInputSource == .systemAudio && !configuration.audioOnlySystemCapture {
                    try systemAudioCapture.requestScreenRecordingAccess()
                }
                try validatePipelineStart(generation: generation, configuration: configuration)
                if configuration.isUsingGPTTranscriptionMode {
                    statusMessage = AppText.connectingGPTTranscription
                } else if configuration.geminiTranslationModel.isEnabled {
                    statusMessage = AppText.connectingGeminiLiveTranslation
                } else if configuration.metaTranscriptionModel.isEnabled {
                    statusMessage = AppText.connectingMetaScribe
                } else if configuration.qwenTranslationModel.isEnabled {
                    statusMessage = QwenCopy.connecting
                } else if configuration.grokTranscriptionModel.isEnabled {
                    statusMessage = GrokCopy.connecting
                } else if configuration.nariTranscriptionModel.isEnabled {
                    statusMessage = NariCopy.connecting
                } else {
                    statusMessage = AppText.checkingSpeechPermission
                }
                try await startCaptioners(
                    configuration: configuration,
                    generation: generation
                )
                try validatePipelineStart(generation: generation, configuration: configuration)
                audioSamplePipelineRegistry.publish(
                    generation: generation,
                    transcriber: transcriber,
                    whisperTranscriber: whisperTranscriber,
                    openAITranscriber: openAITranscriber,
                    geminiLiveTranslator: geminiLiveTranslator,
                    metaVoiceTranscriber: metaVoiceTranscriber,
                    azureMAITranscriber: azureMAITranscriber,
                    grokTranscriber: grokTranscriber,
                    nariTranscriber: nariTranscriber,
                    qwenTranslator: qwenTranslator
                )

                statusMessage = AppText.startingCapture(for: configuration.audioInputSource)
                switch configuration.audioInputSource {
                case .systemAudio:
                    try await systemAudioCapture.start(
                        sampleRate: configuration.sampleRate,
                        generation: generation,
                        audioOnly: configuration.audioOnlySystemCapture
                    )
                case .microphone:
                    try await microphoneAudioCapture.start(
                        sampleRate: configuration.sampleRate,
                        deviceUniqueID: configuration.microphoneDeviceUniqueID,
                        generation: generation
                    )
                }
                try validatePipelineStart(generation: generation, configuration: configuration)
                let promotion = pipelineLifecycle.markRunning(
                    generation: generation,
                    currentConfiguration: currentStartConfiguration()
                )
                switch promotion {
                case .valid:
                    break
                case .configurationChanged:
                    throw PipelineStartError.configurationChanged
                case .staleGeneration:
                    throw CancellationError()
                }
                resetLiveSessionState(clearsVisibleLines: true)
                isRunning = true
                isStarting = false
                captureStartFailureMessage = nil
                captureStartRecoveryAction = nil
                captureStatusCopy = .listening(configuration.audioInputSource)
                warmTranslationSession()
            } catch let error as CancellationError {
                await handleCancelledCaptureStart(
                    generation: generation,
                    error: error
                )
            } catch let error as PipelineStartError {
                await handlePipelineStartError(
                    error,
                    generation: generation
                )
            } catch {
                await handleCaptureStartFailure(
                    error,
                    generation: generation,
                    configuration: configuration
                )
            }
        }
    }

    func stop() {
        guard (isRunning || isStarting), !isFinishingLocalTranslation, !isFinishingOpenAITranscription else { return }
        if isUsingGPTTranscriptionMode, isRunning {
            statusMessage = AppText.finishingCapture
            audioSamplePipelineRegistry.clear()
            let service = openAITranscriber
            openAITranscriptionFinishTask = Task { @MainActor [weak self] in
                guard let self else { return }
                await stopCapture()
                await service.finishLiveTranscription()
                guard !Task.isCancelled, service === openAITranscriber, isRunning else { return }
                service.stop()
                flushOpenAITranscriptMailbox()
                finishOpenAISystemAudioDraft()
                flushPendingRecognizedCaption()
                flushPendingCaptionPresentation()
                if !isTranscribeOnlyMode {
                    // Give completed turns time to finish translating before saving the TXT files.
                    let deadline = ContinuousClock.now.advanced(by: .seconds(15))
                    while translationTask != nil, ContinuousClock.now < deadline {
                        do { try await Task.sleep(for: .milliseconds(20)) }
                        catch { return }
                    }
                }
                pipelineLifecycle.stop()
                finishPipeline(statusOverride: nil, openAITranscriberAlreadyStopped: true)
            }
            return
        }
        if isUsingQwenTranslation, isRunning {
            finishQwenCapture()
            return
        }
        if isUsingGrokSTT, isRunning {
            finishGrokCapture()
            return
        }
        if isUsingNariSTT, isRunning {
            finishNariCapture()
            return
        }
        if isUsingAzureMAI, isRunning {
            guard !isFinishingAzureMAI else { return }
            isFinishingAzureMAI = true
            statusMessage = AzureMAICopy.finishing
            audioSamplePipelineRegistry.clear()
            let service = azureMAITranscriber
            azureFinishTask = Task { @MainActor [weak self] in
                guard let self else { return }
                await stopCapture()
                await service.finish()
                guard !Task.isCancelled, service === azureMAITranscriber, isRunning else { return }
                let translated: Bool
                do { translated = try await drainAzureTranslations() }
                catch { return }
                guard !Task.isCancelled, service === azureMAITranscriber, isRunning else { return }
                isFinishingAzureMAI = false
                pipelineLifecycle.stop()
                finishPipeline(statusOverride: translated ? nil : AzureMAICopy.translationFinishTimedOut)
                azureFinishTask = nil
            }
            return
        }
        pipelineLifecycle.stop()
        if isRunning, isUsingLocalTranslation, finishLocalCaptionRefinementsIfNeeded() {
            return
        }
        finishPipeline(statusOverride: nil)
    }

    private func finishLocalCaptionRefinementsIfNeeded() -> Bool {
        let configuration = localTranslation
        guard !configuration.usesOnlineIndex, !configuration.usesCloudflare,
              configuration.activeModelID.lowercased().contains("index-translate") else { return false }

        flushPendingRecognizedCaption()
        flushPendingCaptionPresentation()

        let target = targetLanguage
        let candidates = lines.compactMap { line -> (CaptionLine, LanguageOption)? in
            guard line.isFinal,
                  let source = sourceLanguageByLineID[line.id],
                  IncrementalLocalTranslator.canRefineAfterCapture(
                      line.sourceText, source: source.id, target: target.id, configuration: configuration
                  ) else { return nil }
            return (line, source)
        }
        guard !candidates.isEmpty,
              case .success(let apiKey) = Result(catching: { try LocalTranslationAPIKeyStore.readAPIKey() })
        else { return false }

        statusMessage = AppText.finishingCapture
        transcriptCheckpointTask?.cancel()
        transcriptCheckpointTask = nil
        cancelTranslationSessionWarmup()
        let liveTranslation = translationTask
        cancelTranslationRequests()

        localTranslationFinishTask = Task { @MainActor in
            await stopCapture()

            // This is a best-effort pass. Keep the live results if the model is slow or unavailable.
            let refinement = Task { @MainActor in
                await liveTranslation?.value
                let translator = IncrementalLocalTranslator.shared
                for (line, source) in candidates {
                    guard !Task.isCancelled else { break }
                    guard let translated = try? await translator.refineAfterCapture(
                        line.sourceText, source: source.id, target: target.id, configuration: configuration, apiKey: apiKey
                    ) else { continue }
                    guard !Task.isCancelled,
                          let index = lines.firstIndex(where: { $0.id == line.id && $0.sourceText == line.sourceText })
                    else { continue }
                    let text = Self.organizedTranslationSegment(translated, language: target, options: .init())
                    guard !text.isEmpty else { continue }
                    var refined = CaptionLine(
                        id: line.id, sourceText: line.sourceText, translatedText: text,
                        translatedSourceText: line.sourceText, createdAt: line.createdAt,
                        isFinal: true, isTranslationComplete: true, revision: line.revision + 1,
                        speakerLabel: line.speakerLabel, usesLongSessionDisplay: usesLongSessionMode
                    )
                    refined.sourceDisplayText = line.sourceDisplayText
                    lines[index] = refined
                    // Multi-line recordings are assembled from lines by the save path.
                    if lines.count == 1 { activeAutosaveTranslatedText = text }
                }
            }
            let timeout = Task { @MainActor in
                do { try await Task.sleep(for: .seconds(20)) }
                catch { return }
                finishPipeline(statusOverride: nil)
            }
            await withTaskCancellationHandler {
                await refinement.value
            } onCancel: {
                refinement.cancel()
            }
            timeout.cancel()
            guard !Task.isCancelled else { return }
            localTranslationFinishTask = nil
            finishPipeline(statusOverride: nil)
        }
        return true
    }

    private func drainAzureTranslations() async throws -> Bool {
        guard !isTranscribeOnlyMode else { return true }
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while translationTask != nil, ContinuousClock.now < deadline {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(20))
        }
        return translationTask == nil
    }

    private func finishPipeline(statusOverride: String?, openAITranscriberAlreadyStopped: Bool = false) {
        openAITranscriptionFinishTask?.cancel()
        openAITranscriptionFinishTask = nil
        localTranslationFinishTask?.cancel()
        localTranslationFinishTask = nil
        isFinishingQwenTranslation = false
        isReconnectingQwenTranslation = false
        isFinishingGrokSTT = false
        isReconnectingGrokSTT = false
        isFinishingNariSTT = false
        isReconnectingNariSTT = false
        isFinishingAzureMAI = false
        invalidateCaptureStartAttempt()
        cancelTranslationSessionWarmup()
        if cancelModelAssetDownload() {
            refreshModelAvailability()
        }
        transcriptCheckpointTask?.cancel()
        transcriptCheckpointTask = nil
        if !openAITranscriberAlreadyStopped {
            openAITranscriber.stop()
        }
        flushOpenAITranscriptMailbox()
        finishOpenAISystemAudioDraft()
        flushPendingRecognizedCaption()
        flushPendingCaptionPresentation()
        if isUsingLocalTranslation {
            for index in lines.indices where !lines[index].hasConfirmedTranslation {
                if !lines[index].isTranslationInterrupted {
                    lines[index].isTranslationInterrupted = true
                }
            }
        }
        let hadTranscriptToSave = isTranscriptPersistenceEnabled
            && (!visibleTranscript().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !activeAutosaveSourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
        let didSaveTranscript = flushPendingTranscriptSave()
        resetLiveSessionState(clearsVisibleLines: false)
        isPaused = false
        setCaptionersPaused(false)
        isStarting = false
        isRunning = false
        if let statusOverride {
            statusMessage = statusOverride
        } else if didSaveTranscript {
            captureStatusCopy = .transcriptSaved
        } else if !hadTranscriptToSave {
            captureStatusCopy = .stopped
        }
        stopCaptioners(openAITranscriberAlreadyStopped: true)
        if didSaveTranscript {
            showToast(AppText.transcriptSavedToast)
        }

        let previousStopTask = captureStopTask
        captureStopTask = Task { @MainActor in
            if let previousStopTask {
                await previousStopTask.value
            }
            await stopCapture()
        }
    }

    private func invalidateCaptureStartAttempt() {
        activeCaptureStartGeneration = nil
        captureStartTask?.cancel()
        captureStartTask = nil
    }

    private func completeCaptureStartAttempt(generation: UInt64) {
        guard activeCaptureStartGeneration == generation else { return }
        activeCaptureStartGeneration = nil
        captureStartTask = nil
        if !isRunning {
            isStarting = false
        }
    }

    private func handleCancelledCaptureStart(
        generation: UInt64,
        error: Error
    ) async {
        guard pipelineLifecycle.fail(generation: generation) else {
            // stop() may have invalidated this task while a permission prompt
            // was suspended. It must not affect a newer generation, but it can
            // still have resumed and initialized the old captioners.
            stopCaptionersIfOwned(by: generation)
            return
        }

        isStarting = false
        isRunning = false
        stopCaptioners()
        await stopCapture()
        statusMessage = AppText.startFailed(error.localizedDescription)
    }

    private func handlePipelineStartError(
        _ error: PipelineStartError,
        generation: UInt64
    ) async {
        if pipelineLifecycle.isActive(generation: generation) {
            _ = pipelineLifecycle.fail(generation: generation)
        }
        guard activeCaptureStartGeneration == generation else {
            stopCaptionersIfOwned(by: generation)
            return
        }

        isStarting = false
        isRunning = false
        stopCaptioners()
        await stopCapture()
        presentCaptureStartFailure(
            AppText.startFailed(error.localizedDescription),
            recoveryAction: .retry
        )
    }

    private func stopCaptionersIfOwned(by generation: UInt64) {
        guard activeCaptionerGeneration == generation else { return }
        stopCaptioners()
    }

    private func currentStartConfiguration() -> StartConfiguration {
        StartConfiguration(
            audioInputSource: audioInputSource,
            whisperRecognitionEnabled: whisperRecognitionEnabled,
            whisperModelFolder: whisperModelFolder,
            nemotronRecognitionEnabled: nemotronRecognitionEnabled,
            multitalkerRecognitionEnabled: multitalkerRecognitionEnabled,
            speechActivity: speechActivity,
            qwenASRModel: qwenASRModel,
            nemotronRuntimeFolder: nemotronRuntimeFolder,
            audioOnlySystemCapture: audioOnlySystemCapture,
            microphoneDeviceUniqueID: selectedMicrophoneDevice.uniqueID,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            selectedModel: selectedModel,
            openAITranscriptionModel: openAITranscriptionModel,
            openAITranslationModel: openAITranslationModel,
            geminiTranslationModel: geminiTranslationModel,
            metaTranscriptionModel: metaTranscriptionModel,
            qwenTranslationModel: qwenTranslationModel,
            qwenWorkspaceID: qwenWorkspaceID,
            qwenAudioOutputEnabled: isUsingQwenTranslation && isDubbingEnabled,
            grokTranscriptionModel: grokTranscriptionModel,
            usesGrokSourceAutoDetection: isGrokSourceAutoDetectionEnabled,
            nariTranscriptionModel: nariTranscriptionModel,
            usesNariSourceAutoDetection: isNariSourceAutoDetectionEnabled,
            azureMAIEnabled: isUsingAzureMAI,
            azureSpeechEndpoint: azureSpeechEndpoint,
            azureTranscriptionModel: azureTranscriptionModel,
            maiStreamingEndpoint: maiStreamingEndpoint,
            maiStreamingDeployment: maiStreamingDeployment,
            usesMetaSpeakerLabels: isMetaSpeakerLabelsEnabled,
            usesAppleSourceAutoDetection: isUsingAppleSourceAutoDetection,
            usesJevSelection: isUsingJevSelection,
            appleTranslationOptions: appleTranslationOptions,
            localTranslation: localTranslation
        )
    }

    private func validatePipelineStart(
        generation: UInt64,
        configuration: StartConfiguration
    ) throws {
        guard !Task.isCancelled, isStarting else {
            throw CancellationError()
        }

        switch pipelineLifecycle.validateStart(
            generation: generation,
            currentConfiguration: currentStartConfiguration()
        ) {
        case .valid:
            guard configuration == currentStartConfiguration() else {
                throw PipelineStartError.configurationChanged
            }
        case .staleGeneration:
            throw CancellationError()
        case .configurationChanged:
            throw PipelineStartError.configurationChanged
        }
    }

    private func handleFatalPipelineError(
        _ error: Error,
        generation: UInt64? = nil
    ) {
        let didEndLifecycle: Bool
        if let generation {
            didEndLifecycle = pipelineLifecycle.fail(generation: generation)
        } else {
            didEndLifecycle = pipelineLifecycle.failCurrent()
        }
        guard didEndLifecycle, isRunning || isStarting else { return }

        finishPipeline(statusOverride: error.localizedDescription)
    }

    private func handleSystemAudioCaptureStoppedByUser(generation: UInt64) {
        if isUsingQwenTranslation, isRunning, pipelineLifecycle.acceptsSample(generation: generation) {
            finishQwenCapture()
            return
        }
        if isUsingGrokSTT, isRunning, pipelineLifecycle.acceptsSample(generation: generation) {
            finishGrokCapture()
            return
        }
        if isUsingNariSTT, isRunning, pipelineLifecycle.acceptsSample(generation: generation) {
            finishNariCapture()
            return
        }
        guard pipelineLifecycle.fail(generation: generation),
              isRunning || isStarting
        else {
            return
        }

        finishPipeline(statusOverride: nil)
    }

    private func handleCaptureStartFailure(
        _ error: Error,
        generation: UInt64,
        configuration: StartConfiguration
    ) async {
        if configuration.audioInputSource == .systemAudio,
           SystemAudioCapture.isUserStoppedError(error) {
            handleSystemAudioCaptureStoppedByUser(generation: generation)
            return
        }

        guard pipelineLifecycle.fail(generation: generation) else {
            // A capture/provider callback already ended this generation.
            return
        }
        isStarting = false
        isRunning = false
        stopCaptioners()
        await stopCapture()
        presentCaptureStartFailure(
            AppText.startFailed(error.localizedDescription),
            recoveryAction: .forFailure(error, audioInputSource: configuration.audioInputSource)
        )
    }

    func startReadinessAssessment() -> StartReadinessAssessment {
        if isUsingQwenTranslation, !hasQwenConfiguration {
            return .init(issue: .qwenConfigurationMissing)
        }
        if isUsingGrokSTT {
            if !hasGrokAPIKey { return .init(issue: .grokAPIKeyMissing) }
            if !isGrokSourceAutoDetectionEnabled, GrokTranscriptionModel.languageCode(for: sourceLanguage) == nil {
                return .init(issue: .grokLanguageUnsupported)
            }
        }
        if isUsingNariSTT {
            if nariTranscriptionModel.isLegacyFreeEndpoint {
                return StartReadinessAssessment(issue: .nariLegacyFreeModelSelected)
            }
            if !hasNariAPIKey {
                return StartReadinessAssessment(issue: .nariAPIKeyMissing)
            }
            if !isNariSourceAutoDetectionEnabled,
               NariTranscriptionModel.languageCode(for: sourceLanguage) == nil {
                return StartReadinessAssessment(issue: .nariLanguageUnsupported)
            }
        }
        if isUsingAzureMAI, !hasAzureSpeechAPIKey || !hasAzureConfiguration {
            return StartReadinessAssessment(issue: .azureConfigurationMissing)
        }
        return StartReadinessPolicy.assess(
            requiresOpenAIAPIKey: openAITranscriptionModel.isEnabled || openAITranslationModel.isEnabled,
            hasOpenAIAPIKey: hasOpenAIAPIKey,
            requiresGeminiAPIKey: isUsingGemini,
            hasGeminiAPIKey: hasGeminiAPIKey,
            requiresMetaAPIKey: isUsingMetaScribe,
            hasMetaAPIKey: hasMetaAPIKey,
            requiredLocalModelAvailability: requiredLocalModelForStart.map { modelAvailability(for: $0) }
        )
    }

    private var requiredLocalModelForStart: IntelligenceModel? {
        if whisperRecognitionEnabled && usesAppleSpeechTranscriber(for: currentStartConfiguration()) {
            // This recognition engine needs no Apple speech assets. Apple text translation
            // still needs the language pack for the selected pair.
            return isUsingLocalTranslation || isTranscribeOnlyMode || openAITranslationModel.usesTextTranslation ? nil : .appleOnDevice
        }
        if isUsingGPTTranscriptionMode { return nil }
        if isUsingLocalTranslation || openAITranslationModel.usesTextTranslation { return .appleSpeechOnly }
        if isUsingQwenTranslation { return nil }
        if isUsingNariSTT || isUsingGrokSTT {
            return isTranscribeOnlyMode ? nil : .appleOnDevice
        }
        if openAITranslationModel.usesRealtimeAudioTranslation {
            return nil
        }
        if openAITranscriptionModel.isEnabled {
            return isTranscribeOnlyMode ? nil : .appleOnDevice
        }
        if isUsingMetaScribe || isUsingAzureMAI {
            return .appleOnDevice
        }
        if isUsingGemini {
            return nil
        }
        return selectedModel
    }

    private func statusMessage(for readiness: StartReadinessAssessment) -> String {
        switch readiness.issue {
        case nil:
            return AppText.ready
        case .openAIAPIKeyMissing:
            return AppText.openAIAPIKeyRequiredForGPTMode
        case .geminiAPIKeyMissing:
            return AppText.geminiAPIKeyMissing
        case .azureConfigurationMissing:
            return AzureMAICopy.configurationRequired
        case .metaAPIKeyMissing:
            return AppText.metaAPIKeyMissing
        case .qwenConfigurationMissing:
            return QwenCopy.configurationRequired(for: qwenTranslationModel)
        case .grokAPIKeyMissing:
            return GrokCopy.configurationRequired
        case .grokLanguageUnsupported:
            return GrokCopy.languageUnsupported
        case .nariAPIKeyMissing:
            return NariCopy.configurationRequired
        case .nariLanguageUnsupported:
            return NariCopy.languageUnsupported
        case .nariLegacyFreeModelSelected:
            return NariCopy.legacyFreeModelEnded
        case .localAssetsChecking:
            return AppText.startBlockedLocalAssetsChecking
        case .localAssetsDownloadRequired:
            return AppText.startBlockedLocalAssetsDownloadRequired
        case .localAssetsUnavailable(let detail):
            return AppText.startBlockedLocalAssetsUnavailable(detail)
        }
    }

    private func recoveryAction(for readiness: StartReadinessAssessment) -> CaptureStartRecoveryAction? {
        CaptureStartRecoveryAction.forReadiness(readiness)
    }

    func dismissCaptureStartFailure() {
        captureStartFailureMessage = nil
        captureStartRecoveryAction = nil
    }

    private func presentCaptureStartFailure(
        _ message: String,
        recoveryAction: CaptureStartRecoveryAction?
    ) {
        statusMessage = message
        captureStartFailureMessage = message
        captureStartRecoveryAction = recoveryAction
    }

    func pause() {
        guard isRunning, !isPaused, !isFinishingLocalTranslation, !isFinishingOpenAITranscription,
              !isFinishingAzureMAI, !isFinishingNariSTT, !isFinishingGrokSTT, !isFinishingQwenTranslation, !isReconnectingQwenTranslation else { return }

        if isUsingQwenTranslation {
            pauseQwenCapture()
            return
        }
        if isUsingGrokSTT {
            pauseGrokCapture()
            return
        }
        if isUsingNariSTT {
            pauseNariCapture()
            return
        }

        contextualCaptionCorrectionTask?.cancel()
        flushPendingRecognizedCaption()
        flushPendingCaptionPresentation()
        transcriptCleanupTask?.cancel()
        transcriptCleanupTask = nil
        if !isUsingGPTTranscriptionMode {
            commitCurrentPartial()
            organizeCurrentTranscript(sourceTextOverride: visibleTranscript())
        }
        _ = checkpointPendingTranscriptSave()
        setCaptionersPaused(true)
        stopSpeaking()
        isPaused = true
        captureStatusCopy = .paused
    }

    func resume() {
        guard isRunning, isPaused, !isFinishingLocalTranslation, !isFinishingOpenAITranscription,
              !isFinishingAzureMAI, !isFinishingNariSTT, !isReconnectingNariSTT, !isFinishingGrokSTT, !isReconnectingGrokSTT, !isFinishingQwenTranslation, !isReconnectingQwenTranslation else { return }
        if isUsingQwenTranslation {
            resumeQwenCapture()
            return
        }
        if isUsingGrokSTT {
            resumeGrokCapture()
            return
        }
        if isUsingNariSTT {
            resumeNariCapture()
            return
        }
        pendingAutoDetectionLanguageChange = nil

        setCaptionersPaused(false)
        isPaused = false
        lastRecognitionAt = Date()
        captureStatusCopy = .listening(audioInputSource)
    }

    func confirmAutoDetectionLanguageChange() {
        guard let pendingAutoDetectionLanguageChange else { return }

        self.pendingAutoDetectionLanguageChange = nil
        let detectedLanguage = pendingAutoDetectionLanguageChange.detectedLanguage
        let bufferedSourceText = pendingAutoDetectionLanguageChange.sourceText
        let bufferedConfidence = pendingAutoDetectionLanguageChange.confidence
        let didSaveTranscript = flushPendingTranscriptSave()

        resetLiveSessionState(clearsVisibleLines: true)
        appleAutoDetectionPreferredLanguage = detectedLanguage
        setCaptionersPaused(false)
        isPaused = false
        lastRecognitionAt = Date()
        captureStatusCopy = .listening(audioInputSource)

        if didSaveTranscript {
            showToast(AppText.transcriptSavedToast)
        }

        Task { @MainActor in
            appendCaption(
                sourceText: bufferedSourceText,
                recognizedLanguage: detectedLanguage,
                confidence: bufferedConfidence,
                isFinal: false
            )
        }
    }

    func keepCurrentAutoDetectionLanguage() {
        guard pendingAutoDetectionLanguageChange != nil else { return }

        pendingAutoDetectionLanguageChange = nil
        setCaptionersPaused(false)
        isPaused = false
        lastRecognitionAt = Date()
        captureStatusCopy = .listening(audioInputSource)
    }

    func showAppleSourceAutoDetectionUnavailableNotice() {
        isAppleSourceAutoDetectionEnabled = false
        showToast(AppText.appleAutoLanguageModeUnavailableToast)
    }

    func prepareForTermination() {
        localTranslationFinishTask?.cancel()
        cancelModelAssetDownload()
        cancelTranslationSessionWarmup()
        transcriptCheckpointTask?.cancel()
        transcriptCheckpointTask = nil
        flushPendingRecognizedCaption()
        flushPendingCaptionPresentation()
        _ = flushPendingTranscriptSave()
    }

    func openPrivacySettings() {
        openPrivacySettings(audioInputSource == .microphone ? .microphone : (audioOnlySystemCapture ? .systemAudioRecording : .screenRecording))
    }

    func openPrivacySettings(_ pane: PrivacySettingsPane) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane.anchor)") else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    var selectedMicrophoneDevice: MicrophoneInputDevice {
        microphoneInputDevices.first { $0.id == selectedMicrophoneInputDeviceID }
            ?? .systemDefault
    }

    func refreshMicrophoneInputDevices() {
        microphoneInputDevices = MicrophoneDeviceCatalog.availableInputDevices()
        if !microphoneInputDevices.contains(where: { $0.id == selectedMicrophoneInputDeviceID }) {
            selectedMicrophoneInputDeviceID = MicrophoneInputDevice.systemDefaultID
        }
    }

    func saveOpenAIAPIKey(_ key: String) throws {
        try OpenAIAPIKeyStore.saveAPIKey(key)
        hasOpenAIAPIKey = true
        statusMessage = AppText.openAIAPIKeySaved
        refreshModelAvailability()
    }

    func removeOpenAIAPIKey() throws {
        try OpenAIAPIKeyStore.deleteAPIKey()
        hasOpenAIAPIKey = false
        statusMessage = AppText.openAIAPIKeyRemoved
        refreshModelAvailability()
    }

    func saveGeminiAPIKey(_ key: String) throws {
        try GeminiAPIKeyStore.saveAPIKey(key)
        hasGeminiAPIKey = true
        statusMessage = AppText.geminiAPIKeySaved
        refreshModelAvailability()
    }

    func removeGeminiAPIKey() throws {
        try GeminiAPIKeyStore.deleteAPIKey()
        hasGeminiAPIKey = false
        statusMessage = AppText.geminiAPIKeyRemoved
        refreshModelAvailability()
    }

    func saveMetaAPIKey(_ key: String) throws {
        try MetaAPIKeyStore.saveAPIKey(key)
        hasMetaAPIKey = true
        statusMessage = AppText.metaAPIKeySaved
        refreshModelAvailability()
    }

    func removeMetaAPIKey() throws {
        try MetaAPIKeyStore.deleteAPIKey()
        hasMetaAPIKey = false
        statusMessage = AppText.metaAPIKeyRemoved
        refreshModelAvailability()
    }

    func openTranscriptsFolder() {
        do {
            try FileManager.default.createDirectory(
                at: transcriptsDirectoryURL,
                withIntermediateDirectories: true
            )
            NSWorkspace.shared.open(transcriptsDirectoryURL)
        } catch {
            statusMessage = AppText.saveLibraryFailed(error.localizedDescription)
        }
    }

    var languageSummary: String {
        if isUsingQwenTranslation { return AppText.openAILanguageSummary(target: targetLanguage.localizedTitle) }
        if isUsingGeminiTranscriptionMode || (isUsingNariSTT && isNariSourceAutoDetectionEnabled) || (isUsingGrokSTT && isGrokSourceAutoDetectionEnabled) {
            return AppText.localized(
                english: "Automatic language detection",
                korean: "입력 언어 자동 감지",
                japanese: "入力言語を自動検出",
                chineseSimplified: "自动检测输入语言"
            )
        }
        if isTranscribeOnlyMode {
            return AppText.transcribeLanguageSummary(source: sourceLanguage.localizedTitle)
        }
        if isUsingOpenAIRealtimeTranslation {
            return AppText.openAILanguageSummary(target: targetLanguage.localizedTitle)
        }
        if isUsingAppleSourceAutoDetection {
            return AppText.openAILanguageSummary(target: targetLanguage.localizedTitle)
        }
        return AppText.languageSummary(source: sourceLanguage.localizedTitle, target: targetLanguage.localizedTitle)
    }

    var isUsingAppleSourceAutoDetection: Bool {
        !whisperRecognitionEnabled && isAppleSourceAutoDetectionAvailable
            && isAppleSourceAutoDetectionEnabled
            && !openAITranscriptionModel.isEnabled
            && !openAITranslationModel.isEnabled
            && !isUsingGeminiTranslation
            && !isUsingQwenTranslation
    }

    var isAppleSourceAutoDetectionAvailable: Bool {
        !Self.isAppleSourceAutoDetectionTemporarilyDisabled
    }

    func usePreferredLanguageForOpenAIOutput() {
        let preferredLanguage = LanguageOption.preferredSystemLanguage(fallback: targetLanguage)
        if targetLanguage != preferredLanguage {
            targetLanguage = preferredLanguage
        }
    }

    func useQuickSourceLanguage(_ language: LanguageOption) {
        guard !isRunning else { return }
        guard !isTranscribeOnlyMode else {
            sourceLanguage = language
            return
        }

        let previousSourceLanguage = sourceLanguage
        let nextTargetLanguage = language == targetLanguage
            ? fallbackTargetLanguage(excluding: language, preferred: previousSourceLanguage)
            : targetLanguage
        updateLanguagePair(source: language, target: nextTargetLanguage)
    }

    func useQuickTargetLanguage(_ language: LanguageOption) {
        guard !isRunning else { return }
        guard !isTranscribeOnlyMode else { return }
        guard isUsingQwenTranslation || language != sourceLanguage else {
            showToast(AppText.sameLanguageTranslationUnavailable)
            return
        }

        updateLanguagePair(source: sourceLanguage, target: language)
    }

    func swapQuickLanguagePair() {
        guard !isRunning, !isTranscribeOnlyMode else { return }

        updateLanguagePair(
            source: targetLanguage,
            target: fallbackTargetLanguage(excluding: targetLanguage, preferred: sourceLanguage)
        )
    }

    func requestAPIKeySettings(provider: CredentialProvider? = nil) {
        guard provider?.isAvailable != false else { return }
        requestedAPIKeyProvider = provider
        requestedSettingsCategoryID = "apiKeys"
    }

    func requestGeneralSettings() {
        requestedAPIKeyProvider = nil
        requestedSettingsCategoryID = "general"
    }

    func useAppleDefaultMode() {
        qwenTranslationModel = .off
        grokTranscriptionModel = .off
        nariTranscriptionModel = .off
        isUsingAzureMAI = false
        clearTranscribeOnlyNotice(resetActivation: true)
        selectedModel = .appleSystem
        openAITranscriptionModel = .off
        openAITranslationModel = .off
        geminiTranslationModel = .off
        metaTranscriptionModel = .off
        applyAppleVoiceOutputDefault()
        restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
        if localTranslation.usesOnlineIndex { localTranslation.onlineIndex = nil }
        if localTranslation.usesCloudflare { localTranslation.cloudflare = nil; localTranslation.enabled = false }
    }

    // 제공자는 OpenAI로 유지하고 출력 목적에 맞는 기존 음성 모델을 선택한다.
    func useOpenAIMode(_ mode: LiveOutputMode? = nil) {
        guard !isRunning, !isStarting else { return }
        let mode = mode ?? openAIOutputMode
        let wasUsingOpenAI = isUsingOpenAIRealtime
        if preferredOpenAIOutputMode != mode {
            preferredOpenAIOutputMode = mode
        }
        guard !wasUsingOpenAI || liveOutputMode != mode else { return }
        switch mode {
        case .translation:
            useGPTLiveTranslationMode()
        case .transcription:
            useGPTTranscriptionMode()
        }
    }

    private func useGPTLiveTranslationMode() {
        preferredOpenAIOutputMode = .translation
        clearTranscribeOnlyNotice(resetActivation: true)
        selectedModel = .appleSystem
        openAITranslationModel = .gpt6Luna
        openAITranscriptionModel = .gptLiveTranscribe
        restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
        if sourceLanguage == targetLanguage {
            targetLanguage = fallbackTargetLanguage(excluding: sourceLanguage, preferred: .korean)
        }
    }

    func useOpenAIOnDeviceRecognition(_ enabled: Bool) {
        guard !isRunning, !isStarting else { return }
        if !enabled {
            useGPTLiveTranslationMode()
            return
        }
        useAppleDefaultMode()
        preferredOpenAIOutputMode = .translation
        openAITranscriptionModel = .off
        openAITranslationModel = .gpt6Luna
        if !PlatformSupport.supportsAppleSpeech && !whisperRecognitionEnabled {
            localRecognitionEngine = "nemotron"
        }
        restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
    }

    func useGPTRealtimeMode() {
        useGPTRealtimeMode(model: openAITranslationModel.isEnabled ? openAITranslationModel : .gptRealtimeTranslate)
    }

    func useGPTRealtimeMode(model: OpenAIRealtimeTranslationModel, preservePreferences: Bool = false) {
        preferredOpenAIOutputMode = .translation
        let selectedOpenAIModel = model.isSupportedLiveTranslationModel ? model : .gptRealtimeTranslate
        clearTranscribeOnlyNotice(resetActivation: true)
        selectedModel = .appleSystem
        geminiTranslationModel = .off
        metaTranscriptionModel = .off
        openAITranscriptionModel = .off
        isTranscriptLintEnabled = false
        if openAITranslationModel != selectedOpenAIModel {
            openAITranslationModel = selectedOpenAIModel
        }
        if preservePreferences {
            applyRestoredVoiceOutputPreference()
        } else {
            applyProviderVoiceOutputDefault()
        }
        restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
        if !preservePreferences { usePreferredLanguageForOpenAIOutput() }
    }

    func useGPTTranscriptionMode() {
        preferredOpenAIOutputMode = .transcription
        if floatingCaptionDisplayModeBeforeTranscribeOnly == nil {
            floatingCaptionDisplayModeBeforeTranscribeOnly = floatingCaptionDisplayMode
        }
        selectedModel = .appleSpeechOnly
        geminiTranslationModel = .off
        metaTranscriptionModel = .off
        openAITranslationModel = .off
        if openAITranscriptionModel != .gptLiveTranscribe {
            openAITranscriptionModel = .gptLiveTranscribe
        }
        isTranscriptLintEnabled = false
        floatingCaptionDisplayMode = .original
        isDubbingEnabled = false
        clearTranscribeOnlyNotice(resetActivation: true)
    }

    func useGeminiTranslationMode() {
        useGeminiMode(.gemini35LiveTranslate)
    }

    func usePreferredGeminiMode() {
        useGeminiMode(preferredGeminiModel)
    }

    func useGeminiMode(_ model: GeminiTranslationModel) {
        guard !isRunning, !isStarting else { return }
        guard model.isEnabled else { return }
        clearTranscribeOnlyNotice(resetActivation: true)
        selectedModel = .appleSystem
        openAITranscriptionModel = .off
        openAITranslationModel = .off
        metaTranscriptionModel = .off
        if model.isTranscription {
            prepareTranscribeOnlyPresentation()
        }
        if geminiTranslationModel != model {
            geminiTranslationModel = model
        } else if model.isTranslation {
            restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
        }
        if model.isTranslation {
            applyProviderVoiceOutputDefault()
        } else {
            applyVoiceOutputDefault(false)
        }
    }

    func useAzureMAIMode() {
        guard ProcessingEngine.azure.isAvailable, !isRunning, !isStarting else { return }
        clearTranscribeOnlyNotice(resetActivation: true)
        isUsingAzureMAI = true
        applyAppleVoiceOutputDefault()
        restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
    }

    func useNariSTTMode() {
        guard ProcessingEngine.nari.isAvailable, !isRunning, !isStarting else { return }
        selectedModel = .appleSpeechOnly
        if !isUsingNariSTT {
            nariTranscriptionModel = .qwen3ASRFast
        }
        prepareTranscribeOnlyPresentation()
        clearTranscribeOnlyNotice(resetActivation: true)
    }

    func saveNariAPIKey(_ key: String) throws {
        guard !isRunning, !isStarting else { return }
        try NariAPIKeyStore.saveAPIKey(key)
        hasNariAPIKey = true
    }

    func removeNariAPIKey() throws {
        guard !isRunning, !isStarting else { return }
        try NariAPIKeyStore.deleteAPIKey()
        hasNariAPIKey = false
    }

    func useQwenTranslationMode() {
        guard !isRunning, !isStarting else { return }
        if !qwenTranslationModel.isEnabled {
            qwenTranslationModel = preferredQwenModel
        }
        clearTranscribeOnlyNotice(resetActivation: true)
        applyVoiceOutputDefault(qwenVoiceOutputEnabled)
    }

    func saveQwenAPIKey(_ key: String) throws {
        guard !isRunning, !isStarting else { return }
        try QwenAPIKeyStore.saveAPIKey(key)
        hasQwenAPIKey = true
    }

    func removeQwenAPIKey() throws {
        guard !isRunning, !isStarting else { return }
        try QwenAPIKeyStore.deleteAPIKey()
        hasQwenAPIKey = false
    }

    func useGrokSTTMode() {
        guard !isRunning, !isStarting else { return }
        selectedModel = .appleSpeechOnly
        if !isUsingGrokSTT {
            grokTranscriptionModel = .voiceTranscribe2
        }
        prepareTranscribeOnlyPresentation()
        clearTranscribeOnlyNotice(resetActivation: true)
    }

    func saveGrokAPIKey(_ key: String) throws {
        guard !isRunning, !isStarting else { return }
        try GrokAPIKeyStore.saveAPIKey(key)
        hasGrokAPIKey = true
    }

    func removeGrokAPIKey() throws {
        guard !isRunning, !isStarting else { return }
        try GrokAPIKeyStore.deleteAPIKey()
        hasGrokAPIKey = false
    }

    func saveJevAPIKey(_ key: String) throws {
        guard !isRunning && !isStarting else { return }
        try JevAPIKeyStore.saveAPIKey(key)
        hasJevAPIKey = true
        jevSelectionStatus = JevCopy.ready
    }

    func removeJevAPIKey() throws {
        guard !isRunning && !isStarting else { return }
        try JevAPIKeyStore.deleteAPIKey()
        hasJevAPIKey = false
        jevSelectionStatus = JevCopy.keyRequired
    }

    func saveOpenRouterAPIKey(_ key: String) throws {
        try OpenRouterAPIKeyStore.saveAPIKey(key)
        hasOpenRouterAPIKey = true
        statusMessage = AzureMAICopy.keySaved
    }

    func removeOpenRouterAPIKey() throws {
        maiSpeechOutput.stop()
        try OpenRouterAPIKeyStore.deleteAPIKey()
        hasOpenRouterAPIKey = false
        statusMessage = MAIVoiceCopy.keyRequired
    }

    func saveAzureSpeechAPIKey(_ key: String) throws {
        try AzureSpeechAPIKeyStore.saveAPIKey(key)
        hasAzureSpeechAPIKey = true
    }

    func removeAzureSpeechAPIKey() throws {
        try AzureSpeechAPIKeyStore.deleteAPIKey()
        hasAzureSpeechAPIKey = false
    }

    func useMetaScribeMode() {
        guard !isRunning, !isStarting else { return }
        clearTranscribeOnlyNotice(resetActivation: true)
        selectedModel = .appleSystem
        openAITranscriptionModel = .off
        openAITranslationModel = .off
        geminiTranslationModel = .off
        if metaTranscriptionModel != .museVoiceTranscribe {
            metaTranscriptionModel = .museVoiceTranscribe
        }
        applyAppleVoiceOutputDefault()
        restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
    }

    func useLiveOutputMode(_ mode: LiveOutputMode) {
        guard !isRunning, !isStarting else { return }
        if isUsingOpenAIRealtime {
            useOpenAIMode(mode)
            return
        }
        switch mode {
        case .translation:
            useTranslationMode()
        case .transcription:
            useTranscribeOnlyMode()
        }
    }

    func useTranslationMode() {
        clearTranscribeOnlyNotice(resetActivation: true)
        if isTranscribeOnlyMode {
            selectedModel = .appleSystem
        }
        if (isUsingNariSTT || isUsingGrokSTT), sourceLanguage == targetLanguage {
            updateLanguagePair(source: sourceLanguage, target: fallbackTargetLanguage(excluding: sourceLanguage, preferred: .korean))
        }
        if openAITranscriptionModel.isEnabled || openAITranslationModel.isEnabled {
            if !openAITranslationModel.isEnabled {
                useGPTLiveTranslationMode()
            }
            applyProviderVoiceOutputDefault()
        }
        restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
    }

    func useTranscribeOnlyMode() {
        qwenTranslationModel = .off
        isUsingAzureMAI = false
        if floatingCaptionDisplayModeBeforeTranscribeOnly == nil {
            floatingCaptionDisplayModeBeforeTranscribeOnly = floatingCaptionDisplayMode
        }
        floatingCaptionDisplayMode = .original
        if openAITranslationModel.isEnabled {
            openAITranslationModel = .off
        }
        if openAITranscriptionModel.isEnabled {
            openAITranscriptionModel = .off
        }
        if geminiTranslationModel.isEnabled {
            geminiTranslationModel = .off
        }
        if metaTranscriptionModel.isEnabled {
            metaTranscriptionModel = .off
        }
        isDubbingEnabled = false
        selectedModel = .appleSpeechOnly
        clearTranscribeOnlyNotice(resetActivation: true)
    }

    private func syncLiveOutputModeWithLanguagePair() {
        guard !isRestoringSelectedSettings, !isUpdatingLanguagePair, !isRunning else { return }

        // OpenAI 전사는 번역 대상 언어를 숨길 뿐, 다음 번역에 쓸 선택을 지우지 않는다.
        guard !isUsingGPTTranscriptionMode else { return }

        if selectedModel == .appleSpeechOnly {
            if targetLanguage != sourceLanguage {
                targetLanguage = sourceLanguage
            }
            return
        }

        guard !isUsingProviderRealtimeTranslation else { return }

        if sourceLanguage == targetLanguage {
            useTranscribeOnlyMode()
            return
        }
    }

    private func updateLanguagePair(source: LanguageOption, target: LanguageOption) {
        isUpdatingLanguagePair = true
        sourceLanguage = source
        targetLanguage = target
        isUpdatingLanguagePair = false
        syncLiveOutputModeWithLanguagePair()
    }

    private func fallbackTargetLanguage(excluding excludedLanguage: LanguageOption, preferred: LanguageOption) -> LanguageOption {
        if preferred != excludedLanguage {
            return preferred
        }
        return LanguageOption.supported.first { $0 != excludedLanguage } ?? preferred
    }

    private func applyAppleVoiceOutputDefault() {
        appleVoiceOutputEnabled = false
        applyVoiceOutputDefault(false)
    }

    private func applyProviderVoiceOutputDefault() {
        providerVoiceOutputEnabled = true
        applyVoiceOutputDefault(true)
    }

    private func applyRestoredVoiceOutputPreference() {
        applyVoiceOutputDefault(isUsingQwenTranslation ? qwenVoiceOutputEnabled : (isUsingProviderRealtimeTranslation ? providerVoiceOutputEnabled : appleVoiceOutputEnabled))
    }

    private func applyVoiceOutputDefault(_ isEnabled: Bool) {
        isApplyingVoiceOutputDefault = true
        isDubbingEnabled = isEnabled
        isApplyingVoiceOutputDefault = false
    }

    private func rememberVoiceOutputPreference(_ isEnabled: Bool) {
        if isUsingQwenTranslation {
            qwenVoiceOutputEnabled = isEnabled
            return
        }
        if isUsingProviderRealtimeTranslation {
            providerVoiceOutputEnabled = isEnabled
        } else if !isTranscribeOnlyMode {
            appleVoiceOutputEnabled = isEnabled
        }
    }

    private func restoreFloatingCaptionDisplayModeAfterTranscribeOnly() {
        guard let previousMode = floatingCaptionDisplayModeBeforeTranscribeOnly else { return }

        floatingCaptionDisplayModeBeforeTranscribeOnly = nil
        floatingCaptionDisplayMode = previousMode
    }

    private func prepareTranscribeOnlyPresentation() {
        if floatingCaptionDisplayModeBeforeTranscribeOnly == nil {
            floatingCaptionDisplayModeBeforeTranscribeOnly = floatingCaptionDisplayMode
        }
        floatingCaptionDisplayMode = .original
        isDubbingEnabled = false
    }

    private func showTranscribeOnlyNoticeForCurrentActivation() {
        guard isTranscribeOnlyMode,
              !hasShownTranscribeOnlyNoticeForCurrentActivation
        else {
            return
        }

        hasShownTranscribeOnlyNoticeForCurrentActivation = true
        floatingNoticeText = AppText.translationDisabledForSpeechOnly
        statusMessage = AppText.translationDisabledForSpeechOnly
        transcribeOnlyNoticeDismissTask?.cancel()

        transcribeOnlyNoticeDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(Self.transcribeOnlyNoticeDisplayDuration * 1_000)))
            guard !Task.isCancelled else { return }

            if floatingNoticeText == AppText.translationDisabledForSpeechOnly {
                floatingNoticeText = nil
            }
            if statusMessage == AppText.translationDisabledForSpeechOnly {
                captureStatusCopy = isRunning ? .listening(audioInputSource) : .ready
            }
            transcribeOnlyNoticeDismissTask = nil
        }
    }

    private func clearTranscribeOnlyNotice(resetActivation: Bool) {
        transcribeOnlyNoticeDismissTask?.cancel()
        transcribeOnlyNoticeDismissTask = nil
        if floatingNoticeText == AppText.translationDisabledForSpeechOnly {
            floatingNoticeText = nil
        }
        if resetActivation {
            hasShownTranscribeOnlyNoticeForCurrentActivation = false
        }
    }

    func modelAvailability(for model: IntelligenceModel) -> ModelAvailability {
        modelAvailabilityByModelID[model.id] ?? ModelAvailability.checking(for: model)
    }

    func downloadModelAssets(for model: IntelligenceModel) {
        beginModelAssetDownload(model, startsAfterDownload: false)
    }

    private func downloadRequiredModelAssetsThenStart(_ model: IntelligenceModel) {
        beginModelAssetDownload(model, startsAfterDownload: true)
    }

    private func beginModelAssetDownload(_ model: IntelligenceModel, startsAfterDownload: Bool) {
        guard modelAssetDownloadRequest == nil,
              modelAvailability(for: model).state.canDownload else { return }

        let request = ModelAssetDownloadRequest(
            model: model, configuration: currentStartConfiguration(), startsAfterDownload: startsAfterDownload
        )
        modelAvailabilityTask?.cancel()
        modelAssetDownloadRequest = request
        markModelAssetsDownloading(request)
        if startsAfterDownload {
            isPaused = false
            setCaptionersPaused(false)
            isStarting = true
            statusMessage = "\(AppText.modelStatusDownloading): \(model.title)"
        }

        modelAssetDownloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                let source = request.configuration.sourceLanguage
                let target = request.configuration.targetLanguage
                if let modelAssetDownloader {
                    try await modelAssetDownloader(model, source, target)
                } else {
                    try await ModelAvailabilityChecker.downloadAssets(
                        for: model, source: source, target: target,
                        translationDownloader: { [translationAssetDownloader] source, target in
                            try await translationAssetDownloader.download(
                                source: source, target: target,
                                quality: request.configuration.appleTranslationOptions.effectiveQuality
                            )
                        }
                    )
                }
                try Task.checkCancellation()
                let availability = await fetchModelAvailability(
                    source: source, target: target,
                    quality: request.configuration.appleTranslationOptions.effectiveQuality
                )
                try Task.checkCancellation()
                guard isCurrentModelAssetDownload(request) else { return }
                modelAvailabilityTask?.cancel()
                modelAssetDownloadRequest = nil
                modelAssetDownloadTask = nil
                modelAvailabilityByModelID = availability
                guard startsAfterDownload else { return }
                isStarting = false
                let readiness = startReadinessAssessment()
                guard readiness.canStart else {
                    presentCaptureStartFailure(statusMessage(for: readiness), recoveryAction: recoveryAction(for: readiness))
                    return
                }
                start()
            } catch {
                guard isCurrentModelAssetDownload(request) else { return }
                if error is CancellationError || Task.isCancelled {
                    modelAssetDownloadRequest = nil
                    modelAssetDownloadTask = nil
                    if startsAfterDownload { isStarting = false }
                    if startsAfterDownload { captureStatusCopy = .ready }
                    refreshModelAvailability()
                } else {
                    // 다른 자산 행도 다운로드 중 표시에서 벗어나도록 현재 상태를 다시 읽는다.
                    let availability = await fetchModelAvailability(
                        source: request.configuration.sourceLanguage, target: request.configuration.targetLanguage,
                        quality: request.configuration.appleTranslationOptions.effectiveQuality
                    )
                    guard !Task.isCancelled, isCurrentModelAssetDownload(request) else { return }
                    modelAvailabilityTask?.cancel()
                    modelAssetDownloadRequest = nil
                    modelAssetDownloadTask = nil
                    if startsAfterDownload { isStarting = false }
                    modelAvailabilityByModelID = availability
                    modelAvailabilityByModelID[model.id] = ModelAvailability(
                        state: .failed, detail: error.localizedDescription
                    )
                    if startsAfterDownload {
                        presentCaptureStartFailure(AppText.startFailed(error.localizedDescription), recoveryAction: .retry)
                    }
                }
            }
        }
    }

    private func isCurrentModelAssetDownload(_ request: ModelAssetDownloadRequest) -> Bool {
        guard modelAssetDownloadRequest?.id == request.id else { return false }
        guard request.configuration == currentStartConfiguration() else {
            cancelModelAssetDownload()
            refreshModelAvailability()
            return false
        }
        return true
    }

    private func markModelAssetsDownloading(_ request: ModelAssetDownloadRequest) {
        for model in request.affectedModels {
            modelAvailabilityByModelID[model.id] = ModelAvailability(state: .downloading, detail: model.detail)
        }
    }

    @discardableResult
    private func cancelModelAssetDownload() -> Bool {
        guard let request = modelAssetDownloadRequest else { return false }
        modelAssetDownloadRequest = nil
        modelAssetDownloadTask?.cancel()
        modelAssetDownloadTask = nil
        translationAssetDownloader.cancel()
        if request.startsAfterDownload {
            isStarting = false
            captureStatusCopy = .ready
        }
        return true
    }

    func setFloatingCaptionPresentationActive(_ active: Bool) {
        guard active != isFloatingCaptionPresentationActive else { return }
        isFloatingCaptionPresentationActive = active
        floatingCaptionLayoutCache.removeAll()
        resetFloatingCaptionHistory(seedsCurrent: false)
        floatingRecognitionIdentity = nil
        floatingPresentedSourceIdentity = nil
        floatingQueuedSourceIdentity = nil
        floatingDisplayTranslationIdentity = nil
        floatingPresentationTask?.cancel()
        floatingPresentationTask = nil
        floatingTranslationHoldTask?.cancel()
        floatingTranslationHoldTask = nil
        floatingCommittedSourceText = ""
        floatingCurrentPartialText = ""
        pendingFloatingParagraphBreakBeforePartial = false
        floatingPresentedSourceText = ""
        floatingQueuedSourceText = ""
        floatingPresentedAt = .distantPast
        floatingPresentedUnreadLength = 0
        floatingDisplayTranslationText = ""
        floatingDisplayTranslationSourceText = ""
        clearQueuedFloatingTranslation()
        floatingTranslationPresentedAt = .distantPast
        floatingTranslationUnreadLength = 0
        if active {
            rehydrateFloatingCaptionDisplayFromCurrentLine()
        }
        PipelineDiagnostics.record("floating.activity", values: ["active": active ? 1 : 0])
    }

    var floatingSourceText: String {
        guard isFloatingCaptionPresentationActive else { return "" }
        let displayText = floatingPresentedSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !displayText.isEmpty {
            return floatingCaptionText(from: displayText, usesPrimaryFont: floatingSourceUsesPrimaryFont)
        }

        let liveDisplayText = floatingVisibleSourceTranscript()
        if !liveDisplayText.isEmpty {
            return floatingCaptionText(from: liveDisplayText, usesPrimaryFont: floatingSourceUsesPrimaryFont)
        }

        return floatingCaptionText(from: lines.last?.sourceText, usesPrimaryFont: floatingSourceUsesPrimaryFont)
    }

    var floatingTranslationText: String {
        guard isFloatingCaptionPresentationActive else { return "" }
        let displaySourceText = floatingPresentedSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !displaySourceText.isEmpty {
            let translatedText = floatingDisplayTranslationText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !translatedText.isEmpty, translatedText != AppText.translating else {
                return ""
            }

            // A translation whose source has already been replaced stays on
            // screen until its replacement arrives (or the hold times out) so the
            // translation line never blinks empty between sentences.
            return floatingCaptionText(from: translatedText)
        }

        guard let lineTranslatedText = lines.last?.translatedText.trimmingCharacters(in: .whitespacesAndNewlines),
              lineTranslatedText != AppText.translating
        else {
            return ""
        }

        return floatingCaptionText(from: lineTranslatedText)
    }

    var hasFloatingCaptionContent: Bool {
        !floatingSourceText.isEmpty || !floatingTranslationText.isEmpty
    }

    var hasTranscriptContent: Bool {
        !lines.isEmpty
    }

    var shouldShowTranscript: Bool {
        isRunning || !lines.isEmpty
    }

    var shouldShowTranslationPane: Bool {
        !isTranscribeOnlyMode
    }

    var availableFloatingCaptionDisplayModes: [FloatingCaptionDisplayMode] {
        isTranscribeOnlyMode ? [.original] : FloatingCaptionDisplayMode.allCases
    }

    var floatingCaptionPrimaryPointSize: CGFloat {
        floatingCaptionCustomPointSize > 0
            ? floatingCaptionCustomPointSize
            : 23
    }

    var floatingCaptionSecondaryPointSize: CGFloat {
        floatingCaptionCustomPointSize > 0
            ? floatingCaptionCustomPointSize * 18 / 23
            : 18
    }

    var floatingCaptionPrimaryFont: Font {
        .system(size: floatingCaptionPrimaryPointSize, weight: .medium)
    }

    var floatingCaptionSecondaryFont: Font {
        .system(size: floatingCaptionSecondaryPointSize, weight: .regular)
    }

    var floatingCaptionPrimaryLineHeight: CGFloat {
        floatingCaptionPrimaryPointSize * 1.24
    }

    var floatingCaptionSecondaryLineHeight: CGFloat {
        floatingCaptionSecondaryPointSize * 1.28
    }

    var floatingCaptionEffectiveLineCount: Int {
        floatingCaptionHistoryLayout.currentLines
    }

    var floatingCaptionHistoryLayout: FloatingCaptionHistoryLayout {
        FloatingCaptionHistoryLayout(
            configuredLines: floatingCaptionLineCount.rawValue,
            primaryLineHeight: floatingCaptionPrimaryLineHeight,
            secondaryLineHeight: floatingCaptionSecondaryLineHeight,
            lineSpacing: floatingCaptionStyle.lineSpacing.points,
            usesTwoPanes: floatingCaptionDisplayMode == .originalAndTranslation,
            availableHeight: floatingCaptionMeasuredContentHeight
        )
    }

    var floatingCaptionMinimumWindowHeight: CGFloat {
        let textHeight = FloatingCaptionHistoryLayout.height(
            current: 1, history: 1, primary: floatingCaptionPrimaryLineHeight,
            secondary: floatingCaptionSecondaryLineHeight, spacing: floatingCaptionStyle.lineSpacing.points,
            twoPanes: floatingCaptionDisplayMode == .originalAndTranslation
        )
        return max(90, textHeight + FloatingCaptionAppearance.windowVerticalPadding)
    }

    var floatingCaptionPreferredWindowHeight: CGFloat {
        // 측정된 창 높이를 희망 높이에 다시 넣지 않아 자동 확장의 순환을 막는다.
        let layout = FloatingCaptionHistoryLayout(
            configuredLines: floatingCaptionLineCount.rawValue,
            primaryLineHeight: floatingCaptionPrimaryLineHeight,
            secondaryLineHeight: floatingCaptionSecondaryLineHeight,
            lineSpacing: floatingCaptionStyle.lineSpacing.points,
            usesTwoPanes: floatingCaptionDisplayMode == .originalAndTranslation,
            availableHeight: 720 - FloatingCaptionAppearance.windowVerticalPadding
        )
        return min(720, max(90, layout.contentHeight + FloatingCaptionAppearance.windowVerticalPadding))
    }

    var floatingCaptionMinimumWindowSize: NSSize {
        NSSize(width: FloatingCaptionAppearance.windowWidthRange.lowerBound, height: floatingCaptionMinimumWindowHeight)
    }

    var floatingCaptionTextColor: Color {
        FloatingCaptionAppearance.color(
            hex: floatingCaptionTextColorHex,
            fallback: FloatingCaptionAppearance.defaultTextColorHex
        )
    }

    var floatingCaptionBackgroundColor: Color {
        FloatingCaptionAppearance.color(
            hex: floatingCaptionBackgroundColorHex,
            fallback: FloatingCaptionAppearance.defaultBackgroundColorHex
        )
    }

    func resetFloatingCaptionAppearance() {
        floatingCaptionStyle = .standard
        floatingCaptionTextSize = .medium
        floatingCaptionLineCount = .three
        floatingCaptionStability = .balanced
        floatingCaptionTextAlignment = .leading
        floatingCaptionCustomPointSize = FloatingCaptionAppearance.defaultCustomPointSize
        floatingCaptionWindowWidth = FloatingCaptionAppearance.defaultWindowWidth
        floatingCaptionTextColorHex = FloatingCaptionAppearance.defaultTextColorHex
        floatingCaptionBackgroundColorHex = FloatingCaptionAppearance.defaultBackgroundColorHex
        floatingCaptionBackgroundOpacity = FloatingCaptionAppearance.defaultBackgroundOpacity
    }

    func selectFloatingCaptionTextSizePreset(_ size: FloatingCaptionTextSize) {
        floatingCaptionTextSize = size
        floatingCaptionCustomPointSize = FloatingCaptionAppearance.defaultCustomPointSize
    }

    var selectedFloatingCaptionPreset: FloatingCaptionPreset? {
        FloatingCaptionPreset.allCases.first {
            floatingCaptionStyle.captionTextMatches($0.style) && floatingCaptionTextSize == $0.textSize
                && floatingCaptionCustomPointSize == 0 && floatingCaptionLineCount == $0.lineCount
                && floatingCaptionTextAlignment == $0.alignment
                && floatingCaptionTextColorHex.uppercased() == $0.textColorHex
        }
    }

    func applyFloatingCaptionPreset(_ preset: FloatingCaptionPreset) {
        let wasRestoring = isRestoringSelectedSettings
        isRestoringSelectedSettings = true
        defer {
            isRestoringSelectedSettings = wasRestoring
            persistSelectedSettings()
        }
        let retainedBackgroundShape = floatingCaptionStyle.backgroundShape
        floatingCaptionStyle = preset.style
        floatingCaptionStyle.backgroundShape = retainedBackgroundShape
        selectFloatingCaptionTextSizePreset(preset.textSize)
        floatingCaptionLineCount = preset.lineCount
        floatingCaptionTextAlignment = preset.alignment
        floatingCaptionTextColorHex = preset.textColorHex
    }

    func requestFloatingCaptionSettings() {
        requestedSettingsCategoryID = "floatingCaptions"
    }

    var effectiveSavedTranscriptContentMode: SavedTranscriptContentMode {
        isTranscribeOnlyMode ? .original : savedTranscriptContentMode
    }

    var availableSavedTranscriptContentModes: [SavedTranscriptContentMode] {
        isTranscribeOnlyMode ? [.original] : SavedTranscriptContentMode.allCases
    }

    var selectedSavedTranscript: SavedTranscript? {
        guard let selectedSavedTranscriptID else { return nil }
        return savedTranscripts.first { $0.id == selectedSavedTranscriptID }
    }

    func selectSavedTranscript(_ id: String) {
        guard let transcript = savedTranscripts.first(where: { $0.id == id }) else { return }

        cancelSavedTitleGeneration()
        cancelTranscriptCleanup()
        savedTitleMessage = nil
        selectedSavedTranscriptID = id
        savedDraftTitle = transcript.title
        savedDraftSourceText = loadTranscriptText(fileName: transcript.sourceFileName) ?? transcript.sourceText
        if let translationFileName = transcript.translationFileName,
           let translatedText = loadTranscriptText(fileName: translationFileName) {
            savedDraftTranslationText = translatedText
        } else {
            savedDraftTranslationText = transcript.translatedText ?? ""
        }
    }

    func saveSelectedTranscriptEdits() {
        guard let selectedTranscript = selectedSavedTranscript else { return }
        guard !isRunning, !isStarting else {
            savedTitleMessage = AppText.ui("请先停止监听，再保存记录和文件名。", "Stop listening before saving the transcript and filename.", "記録とファイル名を保存する前に、聞き取りを停止してください。"); return
        }
        cancelSavedTitleGeneration()
        cancelTranscriptCleanup()

        let sourceText = savedDraftSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourceText.isEmpty else { return }

        if selectedTranscript.isOriginalAndTranslation,
           let translationFileName = selectedTranscript.translationFileName {
            let translatedText = savedDraftTranslationText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard writeEditedTranscriptIfChanged(sourceText, fileName: selectedTranscript.sourceFileName),
                  writeEditedTranscriptIfChanged(translatedText, fileName: translationFileName)
            else {
                return
            }
        } else {
            guard writeEditedTranscriptIfChanged(sourceText, fileName: selectedTranscript.sourceFileName) else { return }
        }

        do {
            let selectedID: String
            if SavedTranscriptTitleStore.normalized(savedDraftTitle) != selectedTranscript.title {
                let renamed = try SavedTranscriptFileRenamer.rename(selectedTranscript, title: savedDraftTitle, directory: transcriptsDirectoryURL)
                selectedID = renamed.id
            } else {
                try SavedTranscriptTitleStore(directory: transcriptsDirectoryURL).set(savedDraftTitle, for: savedTitleKey(selectedTranscript))
                selectedID = selectedTranscript.id
            }
            loadSavedTranscripts()
            selectSavedTranscript(selectedID)
        } catch { savedTitleMessage = AppText.ui("保存文件名失败：", "Could not save the filename: ", "ファイル名を保存できませんでした：") + error.localizedDescription }
    }

    func revealSelectedTranscriptInFinder() {
        guard let record = selectedSavedTranscript else { return }
        let files = ([record.sourceFileName] + (record.translationFileName.map { [$0] } ?? []))
            .map { transcriptURL(fileName: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        if files.isEmpty { openTranscriptsFolder() }
        else { NSWorkspace.shared.activateFileViewerSelecting(files) }
    }

    private func writeEditedTranscriptIfChanged(_ text: String, fileName: String) -> Bool {
        // A title-only edit must not trim the original file or change its modification date.
        if let previous = loadTranscriptText(fileName: fileName),
           previous.trimmingCharacters(in: .whitespacesAndNewlines) == text { return true }
        return writeTranscriptText(text, fileName: fileName)
    }

    private func savedTitleKey(_ record: SavedTranscript) -> String {
        transcriptVariantInfo(record.sourceFileName)?.baseFileName ?? record.id
    }

    func cancelSavedTitleGeneration() {
        savedTitleRequestID = UUID()
        savedTitleTask?.cancel(); savedTitleTask = nil; isGeneratingSavedTitle = false
    }

    private var transcriptAIService: TranscriptAIService {
#if DEBUG
        if let service = transcriptAIServiceForTesting { return service }
#endif
        return .shared
    }

    private func transcriptAIKey(for model: TranscriptAIModel) throws -> String? {
#if DEBUG
        if let reader = transcriptAIKeyReaderForTesting { return try reader(model) }
#endif
        return try model.readAPIKey()
    }

    func generateSavedTranscriptTitle(using selectedAI: TranscriptAIModel? = nil) {
        guard !isRunning, !isStarting, !isGeneratingSavedTitle, !isTranscriptCleanupRunning, let record = selectedSavedTranscript else { return }
        let original = savedDraftSourceText
        let translation = savedDraftTranslationText
        let initialTitle = savedDraftTitle
        let text = translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? original : translation + "\n原文参考：\n" + original
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let model = selectedAI ?? savedTranscriptAIModel()
        do { try model.validate() }
        catch { savedTitleMessage = error.localizedDescription; return }
        let requestID = UUID(); savedTitleRequestID = requestID
        isGeneratingSavedTitle = true; savedTitleMessage = nil
        savedTitleTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.savedTitleRequestID == requestID { self.isGeneratingSavedTitle = false; self.savedTitleTask = nil } }
            do {
                let title = try await self.transcriptAIService.title(text, model: model, apiKey: self.transcriptAIKey(for: model))
                try Task.checkCancellation()
                guard self.savedTitleRequestID == requestID, self.selectedSavedTranscriptID == record.id else { return }
                guard self.savedDraftTitle == initialTitle, self.savedDraftSourceText == original,
                      self.savedDraftTranslationText == translation else {
                    self.savedTitleMessage = AppText.ui("草稿已修改，未覆盖当前标题。需要时可重新生成。", "The draft changed, so the current title was kept. You can generate a new title.", "下書きが変更されたため、現在のタイトルを保持しました。必要なら再生成できます。"); return
                }
                self.savedDraftTitle = SavedTranscriptTitleStore.normalized(title)
                self.savedTitleMessage = AppText.ui("已使用 \(model.title) 生成标题，可修改后点击「保存修改」。", "Title generated with \(model.title). Edit it if needed and click Save Edits.", "\(model.title) でタイトルを生成しました。必要に応じて編集し、「変更を保存」を押してください。")
            } catch is CancellationError { }
            catch { if self.savedTitleRequestID == requestID { self.savedTitleMessage = AppText.ui("\(model.title) 标题生成失败：", "Title generation with \(model.title) failed: ", "\(model.title) によるタイトル生成に失敗しました：") + error.localizedDescription } }
        }
    }

    func cancelTranscriptCleanup() {
        transcriptCleanupRequestID = UUID()
        savedTranscriptPolishTask?.cancel(); savedTranscriptPolishTask = nil
        isTranscriptCleanupRunning = false
    }

    func polishSelectedTranscriptDraft(using selectedAI: TranscriptAIModel? = nil) {
        guard !isRunning, !isStarting, !isTranscriptCleanupRunning, !isGeneratingSavedTitle,
              let record = selectedSavedTranscript else { return }
        let source = savedDraftSourceText, translation = savedDraftTranslationText
        guard !(source + translation).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let model = selectedAI ?? savedTranscriptAIModel()
        do { try model.validate() }
        catch { savedTitleMessage = error.localizedDescription; return }
        let requestID = UUID(); transcriptCleanupRequestID = requestID
        isTranscriptCleanupRunning = true
        savedTitleMessage = AppText.transcriptCleanupRunning(model.title)
        savedTranscriptPolishTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.transcriptCleanupRequestID == requestID { self.isTranscriptCleanupRunning = false; self.savedTranscriptPolishTask = nil } }
            do {
                let key = try self.transcriptAIKey(for: model)
                let cleanedSource = try await self.transcriptAIService.polish(source, model: model, apiKey: key)
                let cleanedTranslation = record.isOriginalAndTranslation
                    ? try await self.transcriptAIService.polish(translation, model: model, apiKey: key) : translation
                try Task.checkCancellation()
                guard self.transcriptCleanupRequestID == requestID, self.selectedSavedTranscriptID == record.id else { return }
                guard self.savedDraftSourceText == source, self.savedDraftTranslationText == translation else {
                    self.savedTitleMessage = AppText.ui("草稿已修改，未覆盖当前正文。需要时可重新整理。", "The draft changed, so its text was kept. You can format it again.", "下書きが変更されたため、現在の本文を保持しました。必要なら再度整形できます。"); return
                }
                self.savedDraftSourceText = cleanedSource
                self.savedDraftTranslationText = cleanedTranslation
                self.savedTitleMessage = AppText.transcriptCleanupComplete
            } catch is CancellationError { }
            catch { if self.transcriptCleanupRequestID == requestID { self.savedTitleMessage = AppText.transcriptCleanupFailed(model.title, reason: error.localizedDescription) } }
        }
    }

    func deleteSelectedTranscript() {
        guard let selectedTranscript = selectedSavedTranscript else { return }

        cancelSavedTitleGeneration()
        cancelTranscriptCleanup()
        try? SavedTranscriptTitleStore(directory: transcriptsDirectoryURL).set("", for: savedTitleKey(selectedTranscript))
        savedDraftTitle = ""; savedTitleMessage = nil
        savedTranscripts.removeAll { $0.id == selectedTranscript.id }
        try? FileManager.default.removeItem(at: transcriptURL(fileName: selectedTranscript.sourceFileName))
        if let translationFileName = selectedTranscript.translationFileName {
            try? FileManager.default.removeItem(at: transcriptURL(fileName: translationFileName))
        }
        self.selectedSavedTranscriptID = nil
        savedDraftSourceText = ""
        savedDraftTranslationText = ""
    }

    func deleteAllSavedTranscripts() {
        cancelSavedTitleGeneration()
        cancelTranscriptCleanup()
        do {
            try SavedTranscriptTitleStore(directory: transcriptsDirectoryURL).clear()
            savedDraftTitle = ""; savedTitleMessage = nil
            try FileManager.default.createDirectory(
                at: transcriptsDirectoryURL,
                withIntermediateDirectories: true
            )
            let fileURLs = try FileManager.default.contentsOfDirectory(
                at: transcriptsDirectoryURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            for fileURL in fileURLs where fileURL.pathExtension == "txt" {
                try FileManager.default.removeItem(at: fileURL)
            }
            savedTranscripts.removeAll()
            selectedSavedTranscriptID = nil
            savedDraftSourceText = ""
            savedDraftTranslationText = ""
            activeAutosaveSourceText = ""
            activeAutosaveTranslatedText = ""
            activeAutosaveBaseFileName = nil
        } catch {
            statusMessage = AppText.saveLibraryFailed(error.localizedDescription)
        }
    }

    private func startCaptioners(
        configuration: StartConfiguration,
        generation: UInt64
    ) async throws {
        if usesAppleSpeechTranscriber(for: configuration) {
            if configuration.whisperRecognitionEnabled {
                if configuration.nemotronRecognitionEnabled {
                    try await startNemotronSpeechTranscriber(configuration: configuration, generation: generation)
                } else {
                    try await startWhisperSpeechTranscriber(configuration: configuration, generation: generation)
                }
                return
            }
            try await startAppleSpeechTranscriber(
                configuration: configuration,
                generation: generation
            )
            return
        }

        stopCaptioners()
        transcriber = LiveSpeechTranscriber()
        transcriber.delegate = self
        openAITranscriber = OpenAIRealtimeTranscriber()
        openAITranscriber.delegate = self
        configureOpenAITranscriptDelivery(for: openAITranscriber)
        openAITranscriber.onAudioTransportDegraded = { [weak self, weak openAITranscriber] degradation in
            Task { @MainActor in
                guard let self,
                      let openAITranscriber,
                      openAITranscriber === self.openAITranscriber
                else {
                    return
                }
                self.handleFatalPipelineError(
                    RealtimeAudioTransportError(degradation: degradation),
                    generation: generation
                )
            }
        }
        geminiLiveTranslator = GeminiLiveTranslationService()
        geminiLiveTranslator.delegate = self
        geminiLiveTranslator.onAudioTransportDegraded = { [weak self, weak geminiLiveTranslator] degradation in
            Task { @MainActor in
                guard let self,
                      let geminiLiveTranslator,
                      geminiLiveTranslator === self.geminiLiveTranslator
                else {
                    return
                }
                self.handleFatalPipelineError(
                    RealtimeAudioTransportError(degradation: degradation),
                    generation: generation
                )
            }
        }
        geminiLiveTranslator.onSessionReconnectRecommended = {
            [weak self, weak geminiLiveTranslator] resumptionHandle in
            Task { @MainActor in
                guard let self,
                      let geminiLiveTranslator,
                      geminiLiveTranslator === self.geminiLiveTranslator,
                      self.pipelineLifecycle.acceptsSample(generation: generation),
                      self.currentStartConfiguration() == configuration
                else {
                    return
                }
                self.scheduleGeminiSessionReconnect(
                    service: geminiLiveTranslator,
                    configuration: configuration,
                    generation: generation,
                    resumptionHandle: resumptionHandle
                )
            }
        }
        metaVoiceTranscriber = MetaVoiceTranscribeService()
        metaVoiceTranscriber.delegate = self
        metaVoiceTranscriber.onAudioTransportDegraded = { [weak self, weak metaVoiceTranscriber] degradation in
            Task { @MainActor in
                guard let self,
                      let metaVoiceTranscriber,
                      metaVoiceTranscriber === self.metaVoiceTranscriber
                else {
                    return
                }
                self.handleFatalPipelineError(
                    RealtimeAudioTransportError(degradation: degradation),
                    generation: generation
                )
            }
        }
        metaVoiceTranscriber.onSessionClosed = { [weak self, weak metaVoiceTranscriber] code, reason in
            Task { @MainActor in
                guard let self,
                      let metaVoiceTranscriber,
                      metaVoiceTranscriber === self.metaVoiceTranscriber,
                      self.pipelineLifecycle.acceptsSample(generation: generation),
                      self.currentStartConfiguration() == configuration
                else {
                    return
                }
                if code == 1011 || code == 1013 {
                    self.scheduleMetaSessionReconnect(
                        service: metaVoiceTranscriber,
                        configuration: configuration,
                        generation: generation,
                        delay: code == 1013 ? 5 : 2
                    )
                } else if code == 1008 {
                    self.handleFatalPipelineError(
                        MetaVoiceTranscribeError.invalidRequest,
                        generation: generation
                    )
                } else if code != 1000 {
                    self.handleFatalPipelineError(
                        MetaVoiceTranscribeError.connectionFailed,
                        generation: generation
                    )
                }
                _ = reason
            }
        }
        activeCaptionerGeneration = generation

        if configuration.openAITranscriptionModel.isEnabled {
            let context = configuration.isUsingGPTTranscriptionMode ? await videoTranscriptionContext?() : nil
            try validatePipelineStart(generation: generation, configuration: configuration)
            try await openAITranscriber.start(
                language: configuration.sourceLanguage,
                model: configuration.openAITranscriptionModel,
                videoContext: context
            )
        } else if configuration.geminiTranslationModel.isEnabled {
            try await geminiLiveTranslator.start(
                targetLanguage: configuration.targetLanguage,
                model: configuration.geminiTranslationModel
            )
            scheduleGeminiSessionRefresh(
                service: geminiLiveTranslator,
                configuration: configuration,
                generation: generation
            )
        } else if configuration.qwenTranslationModel.isEnabled {
            qwenTranslator = QwenRealtimeTranslationService()
            configureQwenCallbacks(service: qwenTranslator, generation: generation)
            try await qwenTranslator.start(workspaceID: configuration.qwenWorkspaceID,
                targetLanguage: configuration.targetLanguage, audioOutputEnabled: configuration.qwenAudioOutputEnabled,
                model: configuration.qwenTranslationModel)
        } else if configuration.nariTranscriptionModel.isEnabled {
            nariTranscriber = NariRealtimeTranscriber()
            configureNariCallbacks(service: nariTranscriber, generation: generation)
            try await nariTranscriber.start(
                model: configuration.nariTranscriptionModel,
                sourceLanguage: configuration.sourceLanguage,
                autoDetectLanguage: configuration.usesNariSourceAutoDetection
            )
        } else if configuration.grokTranscriptionModel.isEnabled {
            grokTranscriber = GrokRealtimeTranscriber()
            configureGrokCallbacks(service: grokTranscriber, generation: generation)
            try await grokTranscriber.start(
                model: configuration.grokTranscriptionModel,
                sourceLanguage: configuration.sourceLanguage,
                autoDetectLanguage: configuration.usesGrokSourceAutoDetection
            )
        } else if configuration.azureMAIEnabled {
            azureMAITranscriber = AzureMAITranscriber()
            let service = azureMAITranscriber
            let key = try AzureSpeechAPIKeyStore.readAPIKey() ?? ""
            let language = configuration.sourceLanguage.id.split(separator: "-").first.map(String.init)
            let handler: @Sendable (Result<String, AzureMAIError>) async -> Void = { [weak self, weak service] result in
                await self?.receiveAzureMAI(result, service: service, generation: generation)
            }
            if configuration.azureTranscriptionModel.isStreaming {
                try await service.startStreaming(
                    endpoint: configuration.maiStreamingEndpoint, key: key,
                    deployment: configuration.maiStreamingDeployment, language: language,
                    handler: handler
                ) { [weak self, weak service] text in
                    await self?.receiveAzureMAIPartial(text, service: service, generation: generation)
                }
            } else {
                try service.start(endpoint: configuration.azureSpeechEndpoint, key: key,
                                  language: language, handler: handler)
            }
        } else if configuration.metaTranscriptionModel.isEnabled {
            try await metaVoiceTranscriber.start(
                model: configuration.metaTranscriptionModel,
                sourceLanguage: configuration.sourceLanguage,
                usesSpeakerLabels: configuration.usesMetaSpeakerLabels,
                languageBias: configuration.usesAppleSourceAutoDetection
                    ? nil
                    : configuration.sourceLanguage.metaLanguageBiasName.map { [$0] },
                keywords: []
            )
            scheduleMetaSessionRefresh(
                service: metaVoiceTranscriber,
                configuration: configuration,
                generation: generation
            )
        } else if configuration.openAITranslationModel.usesRealtimeAudioTranslation {
            try await openAITranscriber.startRealtimeTranslationOnly(
                language: configuration.targetLanguage,
                model: configuration.openAITranslationModel
            )
        }
    }

    private func usesAppleSpeechTranscriber(for configuration: StartConfiguration) -> Bool {
        !configuration.openAITranscriptionModel.isEnabled
            && !configuration.geminiTranslationModel.isEnabled
            && !configuration.metaTranscriptionModel.isEnabled
            && !configuration.nariTranscriptionModel.isEnabled
            && !configuration.qwenTranslationModel.isEnabled
            && !configuration.grokTranscriptionModel.isEnabled
            && !configuration.azureMAIEnabled
            && !configuration.openAITranslationModel.usesRealtimeAudioTranslation
    }

    private func startNemotronSpeechTranscriber(configuration: StartConfiguration, generation: UInt64) async throws {
        stopCaptioners()
        let candidate = NemotronSpeechTranscriber(qwenModel: configuration.qwenASRModel, multitalker: configuration.multitalkerRecognitionEnabled, speechActivity: configuration.speechActivity)
        let language = configuration.sourceLanguage
        do {
            statusMessage = configuration.multitalkerRecognitionEnabled ? AppText.ui("正在加载 Multitalker Parakeet…", "Loading Multitalker Parakeet…", "Multitalker Parakeet を読み込み中…") : configuration.qwenASRModel.isEmpty ? AppText.ui("正在加载 Nemotron 本地识别模型…", "Loading the local Nemotron model…", "ローカルの Nemotron モデルを読み込み中…") : AppText.ui("正在加载 Qwen3-ASR 本地识别模型…", "Loading the local Qwen3-ASR model…", "ローカルの Qwen3-ASR モデルを読み込み中…")
            try await candidate.start(folder: configuration.nemotronRuntimeFolder, language: language,
                update: { [weak self, weak candidate] text, metadata in
                    guard let self, let candidate, candidate === self.whisperTranscriber,
                          self.pipelineLifecycle.acceptsSample(generation: generation), self.isRunning, !self.isPaused else { return }
                    self.enqueueRecognizedCaption(sourceText: text, recognizedLanguage: language, confidence: 0.8, metadata: metadata)
                }, recovery: { [weak self, weak candidate] in
                    Task { @MainActor in
                        guard let self, let candidate, candidate === self.whisperTranscriber,
                              self.pipelineLifecycle.acceptsSample(generation: generation), self.isRunning else { return }
                        self.showToast(AppText.ui("本地识别音频队列已恢复，较早的部分音频可能遗漏。", "The recognition queue recovered. Some earlier audio may have been missed.", "認識キューが復旧しました。以前の音声の一部が欠落している可能性があります。"))
                    }
                }, failure: { [weak self, weak candidate] error in
                    Task { @MainActor in
                        guard let self, let candidate, candidate === self.whisperTranscriber else { return }
                        self.handleFatalPipelineError(error, generation: generation)
                    }
                })
            try validatePipelineStart(generation: generation, configuration: configuration)
            whisperTranscriber = candidate
            activeCaptionerGeneration = generation
        } catch { candidate.stop(); throw error }
    }

    private func startWhisperSpeechTranscriber(configuration: StartConfiguration, generation: UInt64) async throws {
        stopCaptioners()
        let candidate = WhisperKitSpeechTranscriber()
        let language = configuration.sourceLanguage
        do {
            statusMessage = AppText.ui("正在加载 WhisperKit 模型（首次可能需要较长时间）…", "Loading WhisperKit. The first load may take a while…", "WhisperKit を読み込み中です。初回は時間がかかる場合があります…")
            try await candidate.start(folder: configuration.whisperModelFolder, base: whisperModelsDirectory,
                model: whisperModel, language: language, update: { [weak self, weak candidate] text, metadata in
                        guard let self, let candidate, candidate === self.whisperTranscriber,
                              self.pipelineLifecycle.acceptsSample(generation: generation), self.isRunning, !self.isPaused else { return }
                        self.enqueueRecognizedCaption(sourceText: text, recognizedLanguage: language,
                            confidence: 0.8, metadata: metadata)
                }, recovery: { [weak self, weak candidate] in
                    Task { @MainActor in
                        guard let self, let candidate, candidate === self.whisperTranscriber,
                              self.pipelineLifecycle.acceptsSample(generation: generation), self.isRunning, !self.isPaused else { return }
                        self.showToast(AppText.ui("已跳过较早的待确认音频，继续实时识别；部分内容可能遗漏。", "Skipped older pending audio to resume live recognition. Some content may be missing.", "以前の未確定音声をスキップしてリアルタイム認識を再開しました。一部の内容が欠落している可能性があります。"))
                    }
                }, failure: { [weak self, weak candidate] error in
                    Task { @MainActor in
                        guard let self, let candidate, candidate === self.whisperTranscriber else { return }
                        self.handleFatalPipelineError(error, generation: generation)
                    }
                })
            try validatePipelineStart(generation: generation, configuration: configuration)
            whisperTranscriber = candidate
            activeCaptionerGeneration = generation
        } catch { candidate.stop(); throw error }
    }

    private func startAppleSpeechTranscriber(
        configuration: StartConfiguration,
        generation: UInt64
    ) async throws {
        // Keep this candidate entirely local until all cancellation and
        // generation checks pass. A non-cooperative speech-permission callback
        // from an older start must never replace or stop a newer pipeline.
        let candidate = LiveSpeechTranscriber()
        candidate.delegate = self
        do {
            // stopCaptioners() intentionally returns synchronously so Stop
            // never blocks MainActor. Before a replacement can reserve Speech
            // assets, suspend until the old analyzer has cancelled and all of
            // its locales have been released.
            await transcriber.stopAndWaitForCleanup()
            try Task.checkCancellation()
            try validatePipelineStart(generation: generation, configuration: configuration)

            let languages = await appleSpeechLanguages(for: configuration)
            try Task.checkCancellation()
            try await candidate.start(languages: languages, includesAlternatives: configuration.usesJevSelection && !configuration.isTranscribeOnlyMode)
            try validatePipelineStart(generation: generation, configuration: configuration)

            stopCaptioners()
            transcriber = candidate
            transcriber.delegate = self
            activeCaptionerGeneration = generation
        } catch {
            candidate.delegate = nil
            candidate.stop()
            throw error
        }
    }

    private func appleSpeechLanguages(for configuration: StartConfiguration) async -> [LanguageOption] {
        guard configuration.usesAppleSourceAutoDetection else {
            return [configuration.sourceLanguage]
        }

        let candidates = LanguageOption.prioritizedAutoDetectionCandidates(
            sourceLanguage: configuration.sourceLanguage,
            targetLanguage: configuration.targetLanguage
        )
        let installedCandidates = await LiveSpeechTranscriber.installedSupportedLanguages(from: candidates)
        let selectedCandidates = installedCandidates.isEmpty
            ? [candidates.first ?? configuration.sourceLanguage]
            : installedCandidates
        appleAutoDetectionPreferredLanguage = selectedCandidates.first
        return selectedCandidates
    }

    func prioritizedAutoDetectionLanguages() -> [LanguageOption] {
        LanguageOption.prioritizedAutoDetectionCandidates(
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage
        )
    }

    private func stopCaptioners(openAITranscriberAlreadyStopped: Bool = false) {
        qwenTransitionTask?.cancel()
        qwenTransitionTask = nil
        qwenTranslator.onCaptionEvent = nil
        qwenTranslator.onAudio = nil
        qwenTranslator.onError = nil
        qwenTranslator.stop()
        grokTransitionTask?.cancel()
        grokTransitionTask = nil
        nariTransitionTask?.cancel()
        nariTransitionTask = nil
        geminiSessionRefreshTask?.cancel()
        geminiSessionRefreshTask = nil
        metaSessionRefreshTask?.cancel()
        metaSessionRefreshTask = nil
        audioSamplePipelineRegistry.clear()
        whisperTranscriber.stop()
        activeCaptionerGeneration = nil
        openAITranscriber.onAudioTransportDegraded = nil
        geminiLiveTranslator.onAudioTransportDegraded = nil
        geminiLiveTranslator.onSessionReconnectRecommended = nil
        metaVoiceTranscriber.onAudioTransportDegraded = nil
        metaVoiceTranscriber.onSessionClosed = nil
        transcriber.delegate = nil
        openAITranscriber.delegate = nil
        geminiLiveTranslator.delegate = nil
        metaVoiceTranscriber.delegate = nil
        transcriber.stop()
        if !openAITranscriberAlreadyStopped {
            openAITranscriber.stop()
        }
        geminiLiveTranslator.stop()
        metaVoiceTranscriber.stop()
        azureMAITranscriber.stop()
        grokTranscriber.onTranscript = nil
        grokTranscriber.onError = nil
        grokTranscriber.stop()
        nariTranscriber.onTranscript = nil
        nariTranscriber.onError = nil
        nariTranscriber.stop()
    }

    private func scheduleGeminiSessionRefresh(
        service: GeminiLiveTranslationService,
        configuration: StartConfiguration,
        generation: UInt64
    ) {
        geminiSessionRefreshTask?.cancel()
        geminiSessionRefreshTask = Task { @MainActor [weak self, weak service] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.geminiSessionRefreshInterval))
                guard !Task.isCancelled,
                      let self,
                      let service,
                      service === self.geminiLiveTranslator,
                      self.pipelineLifecycle.acceptsSample(generation: generation),
                      self.currentStartConfiguration() == configuration
                else {
                    return
                }

                do {
                    let resumptionHandle = service.latestSessionResumptionHandle
                    try await service.start(
                        targetLanguage: configuration.targetLanguage,
                        model: configuration.geminiTranslationModel,
                        resumptionHandle: resumptionHandle
                    )
                    service.setPaused(self.isPaused)
                } catch is CancellationError {
                    return
                } catch {
                    self.handleFatalPipelineError(error, generation: generation)
                    return
                }
            }
        }
    }

    private func scheduleGeminiSessionReconnect(
        service: GeminiLiveTranslationService,
        configuration: StartConfiguration,
        generation: UInt64,
        resumptionHandle: String?
    ) {
        geminiSessionRefreshTask?.cancel()
        geminiSessionRefreshTask = Task { @MainActor [weak self, weak service] in
            guard !Task.isCancelled,
                  let self,
                  let service,
                  service === self.geminiLiveTranslator,
                  self.pipelineLifecycle.acceptsSample(generation: generation),
                  self.currentStartConfiguration() == configuration
            else {
                return
            }

            do {
                try await service.start(
                    targetLanguage: configuration.targetLanguage,
                    model: configuration.geminiTranslationModel,
                    resumptionHandle: resumptionHandle
                )
                service.setPaused(self.isPaused)
                self.scheduleGeminiSessionRefresh(
                    service: service,
                    configuration: configuration,
                    generation: generation
                )
            } catch is CancellationError {
                return
            } catch {
                self.handleFatalPipelineError(error, generation: generation)
            }
        }
    }

    private func scheduleMetaSessionRefresh(
        service: MetaVoiceTranscribeService,
        configuration: StartConfiguration,
        generation: UInt64
    ) {
        metaSessionRefreshTask?.cancel()
        metaSessionRefreshTask = Task { @MainActor [weak self, weak service] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.metaSessionRefreshInterval))
                guard !Task.isCancelled,
                      let self,
                      let service,
                      service === self.metaVoiceTranscriber,
                      self.pipelineLifecycle.acceptsSample(generation: generation),
                      self.currentStartConfiguration() == configuration
                else {
                    return
                }
                do {
                    try await self.restartMetaSession(
                        service,
                        configuration: configuration
                    )
                    service.setPaused(self.isPaused)
                } catch is CancellationError {
                    return
                } catch {
                    self.handleFatalPipelineError(error, generation: generation)
                    return
                }
            }
        }
    }

    private func scheduleMetaSessionReconnect(
        service: MetaVoiceTranscribeService,
        configuration: StartConfiguration,
        generation: UInt64,
        delay: TimeInterval
    ) {
        metaSessionRefreshTask?.cancel()
        metaSessionRefreshTask = Task { @MainActor [weak self, weak service] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled,
                  let self,
                  let service,
                  service === self.metaVoiceTranscriber,
                  self.pipelineLifecycle.acceptsSample(generation: generation),
                  self.currentStartConfiguration() == configuration
            else {
                return
            }
            do {
                try await self.restartMetaSession(service, configuration: configuration)
                service.setPaused(self.isPaused)
                self.scheduleMetaSessionRefresh(
                    service: service,
                    configuration: configuration,
                    generation: generation
                )
            } catch is CancellationError {
                return
            } catch {
                self.handleFatalPipelineError(error, generation: generation)
            }
        }
    }

    private func restartMetaSession(
        _ service: MetaVoiceTranscribeService,
        configuration: StartConfiguration
    ) async throws {
        try await service.start(
            model: configuration.metaTranscriptionModel,
            sourceLanguage: configuration.sourceLanguage,
            usesSpeakerLabels: configuration.usesMetaSpeakerLabels,
            languageBias: configuration.usesAppleSourceAutoDetection
                ? nil
                : configuration.sourceLanguage.metaLanguageBiasName.map { [$0] },
            keywords: []
        )
    }

    private func flushOpenAITranscriptMailbox() {
        openAITranscriptMailbox.drain().forEach { transcript in
            guard transcript.transcriber === openAITranscriber,
                  isRunning || isStarting
            else {
                return
            }
            if isUsingGPTTranscriptionMode {
                receiveGPTLiveTranscript(transcript)
            } else {
                enqueueRecognizedCaption(
                    sourceText: transcript.text,
                    recognizedLanguage: transcript.language,
                    confidence: transcript.confidence
                )
            }
        }
    }

    private func configureOpenAITranscriptDelivery(
        for transcriber: OpenAIRealtimeTranscriber
    ) {
        let mailbox = openAITranscriptMailbox
        let enqueue: @Sendable (String, LanguageOption, Double, Bool) -> Void = {
            [weak self, weak transcriber] text, language, confidence, isFinal in
            guard let transcriber else { return }
            mailbox.append(
                OpenAITranscriptUpdate(
                    text: text,
                    language: language,
                    confidence: confidence,
                    isFinal: isFinal,
                    transcriber: transcriber
                )
            )
            Task { @MainActor [weak self] in
                self?.flushOpenAITranscriptMailbox()
            }
        }
        if isUsingGPTTranscriptionMode {
            transcriber.onPartialTranscriptReady = { enqueue($0, $1, 0.5, false) }
        }
        transcriber.onTerminalTranscriptReady = { enqueue($0, $1, $2, true) }
    }

    private func receiveGPTLiveTranscript(_ update: OpenAITranscriptUpdate) {
        guard isRunning, update.isFinal || !isPaused else { return }
        let text = update.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        guard audioInputSource == .systemAudio, !isTranscribeOnlyMode else {
            presentGPTLiveTranscript(text, language: update.language, isFinal: update.isFinal)
            return
        }

        let language = translationDirection(recognizedLanguage: update.language).source
        if let draft = openAISystemAudioDraft, draft.language != language {
            finishOpenAISystemAudioDraft()
        }
        openAISystemAudioDraftTask?.cancel()
        openAISystemAudioDraftTask = nil

        let source: String
        if let draft = openAISystemAudioDraft {
            let bothASCII = draft.text.last?.isASCII == true && text.first?.isASCII == true
            let usesUnspacedScript = ["ja", "zh", "th"].contains { language.id.hasPrefix($0) }
            let startsWithPunctuation = text.first.map { ".,!?;:。！？、，；：".contains($0) } == true
            let joinsWithoutSpace = (usesUnspacedScript && !bothASCII) || startsWithPunctuation
            source = draft.text + (joinsWithoutSpace ? "" : " ") + text
        } else {
            source = text
        }

        // A completed audio item can still be a fragment of the current sentence.
        let lastWord = source.trimmingCharacters(in: CharacterSet(charactersIn: "\"'」』）】”’"))
        let endsSentence = lastWord.last.map { ".!?。！？".contains($0) } == true
        let completesCaption = update.isFinal && (endsSentence || source.count >= 160 || isPaused)
        if completesCaption {
            openAISystemAudioDraft = nil
        } else if update.isFinal {
            openAISystemAudioDraft = (source, language)
            openAISystemAudioDraftTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(2)) }
                catch { return }
                self?.finishOpenAISystemAudioDraft()
            }
        }
        presentGPTLiveTranscript(source, language: language, isFinal: completesCaption, translatesPreview: false)
    }

    private func finishOpenAISystemAudioDraft() {
        openAISystemAudioDraftTask?.cancel()
        openAISystemAudioDraftTask = nil
        guard let draft = openAISystemAudioDraft else { return }
        openAISystemAudioDraft = nil
        presentGPTLiveTranscript(draft.text, language: draft.language, isFinal: true)
    }

    private func presentGPTLiveTranscript(
        _ text: String, language: LanguageOption, isFinal: Bool, translatesPreview: Bool = true
    ) {
        let index = currentLineID.flatMap { id in lines.lastIndex { $0.id == id } }
        let previous = index.map { lines[$0] }
        guard isFinal || previous?.sourceText != text else { return }
        let shouldTranslate = !isTranscribeOnlyMode && (isFinal || translatesPreview)
        let previousTranslation = previous.flatMap {
            Self.isCompatibleLiveSource(current: text, requested: $0.translatedSourceText)
                ? $0 : nil
        }
        let line = CaptionLine(
            id: previous?.id ?? UUID(),
            sourceText: text,
            translatedText: previousTranslation?.translatedText ?? (shouldTranslate ? AppText.translating : ""),
            translatedSourceText: previousTranslation?.translatedSourceText ?? "",
            createdAt: previous?.createdAt ?? Date(),
            isFinal: isFinal,
            isTranslationComplete: previous?.isTranslationComplete == true && previous?.translatedSourceText == text,
            revision: (previous?.revision ?? 0) + 1,
            usesLongSessionDisplay: usesLongSessionMode
        )
        if let index { lines[index] = line } else { lines.append(line) }
        let direction = translationDirection(recognizedLanguage: language)
        sourceLanguageByLineID[line.id] = direction.source
        currentLineID = isFinal ? nil : line.id
        lastRecognitionAt = Date()
        presentFloatingSourceText(text, identity: floatingIdentity(for: line.id))
        stageTranscriptForSave(text)
        guard shouldTranslate else { return }

        if isFinal {
            // The final for this turn belongs in the ordered queue. Retire any previews
            // for the same row so they cannot run after it and overwrite its translation.
            if let preview = latestTranslationRequest, preview.line.id == line.id {
                recordTranslationEvent("translation.superseded", request: preview)
                latestTranslationRequest = nil
                pendingTranslationSourceText = ""
            }
            if let preview = activeTranslationRequest?.request,
               preview.line.id == line.id, !preview.preservesOrdering, preview.sourceText != text {
                finishActiveTranslationRequest("translation.superseded", request: preview)
                translationOperationTask?.cancel()
            }
            guard !line.hasConfirmedTranslation else { return }
            if activeTranslationRequest?.request.line.id == line.id,
               activeTranslationRequest?.request.sourceText == text,
               activeTranslationRequest?.terminalStage == nil {
                activeTranslationRequest?.hasCoalescedFinal = true
                return
            }
        }
        requestTranslation(
            for: line, source: direction.source, target: direction.target,
            preservesOrdering: isFinal, bypassesDebounce: isFinal
        )
    }

    private func setCaptionersPaused(_ isPaused: Bool) {
        whisperTranscriber.setPaused(isPaused)
        transcriber.setPaused(isPaused)
        openAITranscriber.setPaused(isPaused)
        geminiLiveTranslator.setPaused(isPaused)
        metaVoiceTranscriber.setPaused(isPaused)
        azureMAITranscriber.setPaused(isPaused)
        grokTranscriber.setPaused(isPaused)
        nariTranscriber.setPaused(isPaused)
        qwenTranslator.setPaused(isPaused)
    }

    private func configureNariCallbacks(service: NariRealtimeTranscriber, generation: UInt64) {
        service.onTranscript = { [weak self, weak service] update in
            await self?.receiveNariTranscript(update, service: service, generation: generation)
        }
        service.onError = { [weak self, weak service] error in
            await self?.receiveNariError(error, service: service, generation: generation)
        }
    }

    private func receiveNariError(_ error: Error, service: NariRealtimeTranscriber?, generation: UInt64) {
        guard let service, service === nariTranscriber else { return }
        // 시작 오류는 start()의 throw 경로가 복구 버튼과 함께 표시한다.
        guard !isStarting else { return }
        handleFatalPipelineError(error, generation: generation)
    }

    private func pauseNariCapture() {
        audioSamplePipelineRegistry.clear()
        nariTranscriber.setPaused(true)
        isPaused = true
        stopSpeaking()
        captureStatusCopy = .paused
        let service = nariTranscriber
        let generation = pipelineLifecycle.generation
        nariTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await service.finish()
                guard !Task.isCancelled, service === nariTranscriber,
                      pipelineLifecycle.acceptsSample(generation: generation) else { return }
                _ = checkpointPendingTranscriptSave()
            } catch is CancellationError {
            } catch {
                receiveNariError(error, service: service, generation: generation)
            }
        }
    }

    private func resumeNariCapture() {
        isReconnectingNariSTT = true
        statusMessage = NariCopy.reconnecting
        let previousTransition = nariTransitionTask
        let service = nariTranscriber
        let configuration = currentStartConfiguration()
        let generation = pipelineLifecycle.generation
        nariTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if let previousTransition { await previousTransition.value }
            guard !Task.isCancelled, service === nariTranscriber, isPaused,
                  pipelineLifecycle.acceptsSample(generation: generation),
                  configuration == currentStartConfiguration() else { return }
            do {
                try await service.start(
                    model: configuration.nariTranscriptionModel,
                    sourceLanguage: configuration.sourceLanguage,
                    autoDetectLanguage: configuration.usesNariSourceAutoDetection
                )
                guard !Task.isCancelled, service === nariTranscriber,
                      pipelineLifecycle.acceptsSample(generation: generation),
                      configuration == currentStartConfiguration() else { return }
                audioSamplePipelineRegistry.publish(
                    generation: generation, transcriber: transcriber,
                    openAITranscriber: openAITranscriber, geminiLiveTranslator: geminiLiveTranslator,
                    metaVoiceTranscriber: metaVoiceTranscriber, azureMAITranscriber: azureMAITranscriber,
                    grokTranscriber: grokTranscriber,
                    nariTranscriber: service,
                    qwenTranslator: qwenTranslator
                )
                isReconnectingNariSTT = false
                isPaused = false
                captureStatusCopy = .listening(audioInputSource)
            } catch is CancellationError {
            } catch {
                receiveNariError(error, service: service, generation: generation)
            }
        }
    }

    private func finishNariCapture() {
        guard !isFinishingNariSTT else { return }
        if isReconnectingNariSTT {
            nariTransitionTask?.cancel()
            pipelineLifecycle.stop()
            finishPipeline(statusOverride: nil)
            return
        }
        isFinishingNariSTT = true
        statusMessage = NariCopy.finishing
        audioSamplePipelineRegistry.clear()
        nariTranscriber.setPaused(true)
        let previousTransition = nariTransitionTask
        let service = nariTranscriber
        let generation = pipelineLifecycle.generation
        nariTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await stopCapture()
            if let previousTransition { await previousTransition.value }
            guard !Task.isCancelled, service === nariTranscriber,
                  pipelineLifecycle.acceptsSample(generation: generation) else { return }
            do {
                try await service.finish()
                try await drainNariTranslations()
                guard !Task.isCancelled, service === nariTranscriber,
                      pipelineLifecycle.acceptsSample(generation: generation) else { return }
                pipelineLifecycle.stop()
                finishPipeline(statusOverride: nil)
            } catch is CancellationError {
            } catch {
                receiveNariError(error, service: service, generation: generation)
            }
        }
    }

    private func drainNariTranslations() async throws {
        guard !isTranscribeOnlyMode else { return }
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while translationTask != nil, ContinuousClock.now < deadline {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func configureGrokCallbacks(service: GrokRealtimeTranscriber, generation: UInt64) {
        service.onTranscript = { [weak self, weak service] update in
            await self?.receiveGrokTranscript(update, service: service, generation: generation)
        }
        service.onError = { [weak self, weak service] error in
            await self?.receiveGrokError(error, service: service, generation: generation)
        }
    }

    private func configureQwenCallbacks(service: QwenRealtimeTranslationService, generation: UInt64) {
        service.onCaptionEvent = { [weak self, weak service] event in
            await self?.receiveQwenCaptionEvent(event, service: service, generation: generation)
        }
        service.onAudio = { [weak self, weak service] audio in
            await self?.receiveQwenAudio(audio, service: service, generation: generation)
        }
        service.onError = { [weak self, weak service] error in
            await self?.receiveQwenError(error, service: service, generation: generation)
        }
    }

    private func receiveQwenCaptionEvent(_ event: QwenCaptionEvent, service: QwenRealtimeTranslationService?, generation: UInt64) {
        guard let service, service === qwenTranslator, isUsingQwenTranslation, isRunning,
              pipelineLifecycle.acceptsSample(generation: generation),
              let turn = qwenCaptionTurns.receive(event) else { return }
        // Final events can still arrive while the session drains on pause or stop.
        updateQwenCaptionLine(turn)
    }

    private func receiveQwenAudio(_ audio: Data, service: QwenRealtimeTranslationService?, generation: UInt64) {
        guard let service, service === qwenTranslator, isUsingQwenTranslation,
              pipelineLifecycle.acceptsSample(generation: generation), isRunning, !isPaused, isDubbingEnabled else { return }
        openAIRealtimeAudioOutput.playPCM16Base64(audio.base64EncodedString(), sampleRate: 24_000)
    }

    private func updateQwenCaptionLine(_ turn: QwenCaptionTurn) {
        let source = turn.source.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let translated = turn.translation.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let index = qwenCaptionOrder[turn.id].flatMap { _ in lines.lastIndex { $0.id == turn.id } }
        if source.isEmpty && translated.isEmpty {
            guard let index else { return }
            let wasLatest = index == lines.count - 1
            lines.remove(at: index)
            qwenCaptionOrder.removeValue(forKey: turn.id)
            sourceLanguageByLineID.removeValue(forKey: turn.id)
            if wasLatest { rehydrateFloatingCaptionDisplayFromCurrentLine() }
            return
        }

        let line = CaptionLine(
            id: turn.id, sourceText: source, isSourcePlaceholder: source.isEmpty,
            translatedText: translated, translatedSourceText: source, createdAt: turn.createdAt,
            isFinal: turn.source.isFinal,
            isTranslationComplete: turn.translation.isFinal && !translated.isEmpty,
            revision: (index.map { lines[$0].revision } ?? 0) + 1,
            usesLongSessionDisplay: usesLongSessionMode
        )
        if let index {
            lines[index] = line
        } else if let latest = lines.last, (qwenCaptionOrder[latest.id] ?? -1) > turn.order {
            // Source lifecycle order stays fixed when a previous translation arrives late.
            let insertionIndex = lines.firstIndex { (qwenCaptionOrder[$0.id] ?? -1) > turn.order } ?? lines.endIndex
            lines.insert(line, at: insertionIndex)
        } else {
            lines.append(line)
        }
        qwenCaptionOrder[turn.id] = turn.order
        sourceLanguageByLineID[line.id] = sourceLanguage
        lastRecognizedText = source.isEmpty ? translated : source
        lastRecognitionAt = Date()
        transcriptCleanupTask?.cancel()
        if turn.source.isFinal { scheduleTranscriptCheckpointIfNeeded() }
        guard lines.last?.id == line.id, isFloatingCaptionPresentationActive else { return }
        if source.isEmpty {
            rehydrateFloatingCaptionDisplayFromCurrentLine()
            return
        }
        let identity = floatingIdentity(for: line.id)
        if floatingPresentedSourceIdentity != identity || floatingPresentedSourceText != source {
            presentFloatingSourceText(source, identity: identity)
        }
        if translated.isEmpty {
            setFloatingDisplayTranslation("", sourceText: "", resetsDwell: true)
        } else {
            updateFloatingTranslationPresentation(translated, sourceText: source, identity: identity)
        }
    }

    private func receiveQwenError(_ error: Error, service: QwenRealtimeTranslationService?, generation: UInt64) {
        guard let service, service === qwenTranslator else { return }
        // 시작 오류는 start()의 throw 경로가 복구 버튼과 함께 표시한다.
        guard !isStarting else { return }
        handleFatalPipelineError(error, generation: generation)
    }

    private func pauseQwenCapture() {
        audioSamplePipelineRegistry.clear()
        qwenTranslator.setPaused(true)
        isPaused = true
        stopSpeaking()
        captureStatusCopy = .paused
        let service = qwenTranslator
        let generation = pipelineLifecycle.generation
        qwenTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await service.finish()
                guard !Task.isCancelled, service === qwenTranslator,
                      pipelineLifecycle.acceptsSample(generation: generation) else { return }
                _ = checkpointPendingTranscriptSave()
            } catch is CancellationError {
            } catch {
                receiveQwenError(error, service: service, generation: generation)
            }
        }
    }

    private func resumeQwenCapture() {
        isReconnectingQwenTranslation = true
        statusMessage = QwenCopy.reconnecting
        let previousTransition = qwenTransitionTask
        let service = qwenTranslator
        let configuration = currentStartConfiguration()
        let generation = pipelineLifecycle.generation
        qwenTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if let previousTransition { await previousTransition.value }
            guard !Task.isCancelled, service === qwenTranslator, isPaused,
                  pipelineLifecycle.acceptsSample(generation: generation),
                  configuration == currentStartConfiguration() else { return }
            do {
                qwenCaptionTurns.beginConnection()
                try await service.start(
                    workspaceID: configuration.qwenWorkspaceID,
                    targetLanguage: configuration.targetLanguage,
                    audioOutputEnabled: configuration.qwenAudioOutputEnabled,
                    model: configuration.qwenTranslationModel
                )
                guard !Task.isCancelled, service === qwenTranslator,
                      pipelineLifecycle.acceptsSample(generation: generation),
                      configuration == currentStartConfiguration() else { return }
                audioSamplePipelineRegistry.publish(
                    generation: generation, transcriber: transcriber,
                    openAITranscriber: openAITranscriber, geminiLiveTranslator: geminiLiveTranslator,
                    metaVoiceTranscriber: metaVoiceTranscriber, azureMAITranscriber: azureMAITranscriber,
                    grokTranscriber: grokTranscriber,
                    nariTranscriber: nariTranscriber,
                    qwenTranslator: service
                )
                isReconnectingQwenTranslation = false
                isPaused = false
                captureStatusCopy = .listening(audioInputSource)
            } catch is CancellationError {
            } catch {
                receiveQwenError(error, service: service, generation: generation)
            }
        }
    }

    private func finishQwenCapture() {
        guard !isFinishingQwenTranslation else { return }
        if isReconnectingQwenTranslation {
            qwenTransitionTask?.cancel()
            pipelineLifecycle.stop()
            finishPipeline(statusOverride: nil)
            return
        }
        isFinishingQwenTranslation = true
        statusMessage = QwenCopy.finishing
        audioSamplePipelineRegistry.clear()
        qwenTranslator.setPaused(true)
        let previousTransition = qwenTransitionTask
        let service = qwenTranslator
        let generation = pipelineLifecycle.generation
        qwenTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await stopCapture()
            if let previousTransition { await previousTransition.value }
            guard !Task.isCancelled, service === qwenTranslator,
                  pipelineLifecycle.acceptsSample(generation: generation) else { return }
            do {
                try await service.finish()
                guard !Task.isCancelled, service === qwenTranslator,
                      pipelineLifecycle.acceptsSample(generation: generation) else { return }
                pipelineLifecycle.stop()
                finishPipeline(statusOverride: nil)
            } catch is CancellationError {
            } catch {
                receiveQwenError(error, service: service, generation: generation)
            }
        }
    }

    private func receiveGrokError(_ error: Error, service: GrokRealtimeTranscriber?, generation: UInt64) {
        guard let service, service === grokTranscriber else { return }
        // 시작 오류는 start()의 throw 경로가 복구 버튼과 함께 표시한다.
        guard !isStarting else { return }
        handleFatalPipelineError(error, generation: generation)
    }

    private func pauseGrokCapture() {
        audioSamplePipelineRegistry.clear()
        grokTranscriber.setPaused(true)
        isPaused = true
        stopSpeaking()
        captureStatusCopy = .paused
        let service = grokTranscriber
        let generation = pipelineLifecycle.generation
        grokTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await service.finish()
                guard !Task.isCancelled, service === grokTranscriber,
                      pipelineLifecycle.acceptsSample(generation: generation) else { return }
                _ = checkpointPendingTranscriptSave()
            } catch is CancellationError {
            } catch {
                receiveGrokError(error, service: service, generation: generation)
            }
        }
    }

    private func resumeGrokCapture() {
        isReconnectingGrokSTT = true
        statusMessage = GrokCopy.reconnecting
        let previousTransition = grokTransitionTask
        let service = grokTranscriber
        let configuration = currentStartConfiguration()
        let generation = pipelineLifecycle.generation
        grokTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if let previousTransition { await previousTransition.value }
            guard !Task.isCancelled, service === grokTranscriber, isPaused,
                  pipelineLifecycle.acceptsSample(generation: generation),
                  configuration == currentStartConfiguration() else { return }
            do {
                try await service.start(
                    model: configuration.grokTranscriptionModel,
                    sourceLanguage: configuration.sourceLanguage,
                    autoDetectLanguage: configuration.usesGrokSourceAutoDetection
                )
                guard !Task.isCancelled, service === grokTranscriber,
                      pipelineLifecycle.acceptsSample(generation: generation),
                      configuration == currentStartConfiguration() else { return }
                audioSamplePipelineRegistry.publish(
                    generation: generation, transcriber: transcriber,
                    openAITranscriber: openAITranscriber, geminiLiveTranslator: geminiLiveTranslator,
                    metaVoiceTranscriber: metaVoiceTranscriber, azureMAITranscriber: azureMAITranscriber,
                    grokTranscriber: service,
                    nariTranscriber: nariTranscriber,
                    qwenTranslator: qwenTranslator
                )
                isReconnectingGrokSTT = false
                isPaused = false
                captureStatusCopy = .listening(audioInputSource)
            } catch is CancellationError {
            } catch {
                receiveGrokError(error, service: service, generation: generation)
            }
        }
    }

    private func finishGrokCapture() {
        guard !isFinishingGrokSTT else { return }
        if isReconnectingGrokSTT {
            grokTransitionTask?.cancel()
            pipelineLifecycle.stop()
            finishPipeline(statusOverride: nil)
            return
        }
        isFinishingGrokSTT = true
        statusMessage = GrokCopy.finishing
        audioSamplePipelineRegistry.clear()
        grokTranscriber.setPaused(true)
        let previousTransition = grokTransitionTask
        let service = grokTranscriber
        let generation = pipelineLifecycle.generation
        grokTransitionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await stopCapture()
            if let previousTransition { await previousTransition.value }
            guard !Task.isCancelled, service === grokTranscriber,
                  pipelineLifecycle.acceptsSample(generation: generation) else { return }
            do {
                try await service.finish()
                try await drainGrokTranslations()
                guard !Task.isCancelled, service === grokTranscriber,
                      pipelineLifecycle.acceptsSample(generation: generation) else { return }
                pipelineLifecycle.stop()
                finishPipeline(statusOverride: nil)
            } catch is CancellationError {
            } catch {
                receiveGrokError(error, service: service, generation: generation)
            }
        }
    }

    private func drainGrokTranslations() async throws {
        guard !isTranscribeOnlyMode else { return }
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while translationTask != nil, ContinuousClock.now < deadline {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(20))
        }
        if translationTask != nil { throw GrokTranscriptionError.finishTimeout }
    }

    private func resetLiveSessionState(clearsVisibleLines: Bool) {
        lastReviewedCaptionID = nil
        lastCaptionReviewAt = .now - .seconds(8)
        resetFloatingCaptionHistory(seedsCurrent: false)
        floatingRecognitionIdentity = nil
        floatingPresentedSourceIdentity = nil
        floatingQueuedSourceIdentity = nil
        floatingDisplayTranslationIdentity = nil
        floatingQueuedTranslationIdentity = nil
        cancelTranslationRequests()
        grokTurnLineIDs.removeAll()
        grokFinalizedItemIDs.removeAll()
        grokItemOrder.removeAll()
        if clearsVisibleLines { grokSavedTranscriptText = "" }
        nariTurnLineIDs.removeAll()
        nariFinalizedItemIDs.removeAll()
        nariItemOrder.removeAll()
        if clearsVisibleLines { nariSavedTranscriptText = "" }
        if clearsVisibleLines { azureSavedTranscriptText = "" }
        azurePartialLineID = nil
        audioSampleCount = 0
        latestAudioLevel = nil
        lastRecognizedText = ""
        lastRecognizedWasFinal = false
        currentLineID = nil
        openAISystemAudioDraft = nil
        openAISystemAudioDraftTask?.cancel()
        openAISystemAudioDraftTask = nil
        lastCaptionPresentationUpdateAt = Date.distantPast
        pendingCaptionPresentation = nil
        captionPresentationTask?.cancel()
        captionPresentationTask = nil
        pendingRecognizedCaption = nil
        recognizedCaptionDeliveryTask?.cancel()
        recognizedCaptionDeliveryTask = nil
        lastRecognizedCaptionDeliveryAt = Date.distantPast
        isLargeTranscriptRecognitionCoalescingActive = false
        appleRecognitionTranslationState = AppleRecognitionTranslationPolicy.State()
        appleSpeechSegmentIDByLineID.removeAll()
        appleSpeechRevisionByLineID.removeAll()
        appleDubbingProgressByLineID.removeAll()
        appleDubbingLineOrder.removeAll()
        appleSmallPartialFlushTask?.cancel()
        appleSmallPartialFlushTask = nil
        committedSourceText = ""
        currentPartialText = ""
        currentPartialLanguage = nil
        appleRolloverReplayGuard = nil
        appleAutoDetectionPreferredLanguage = nil
        pendingAutoDetectionLanguageChange = nil
        pendingParagraphBreakBeforePartial = false
        floatingPresentationTask?.cancel()
        floatingPresentationTask = nil
        floatingTranslationHoldTask?.cancel()
        floatingTranslationHoldTask = nil
        if clearsVisibleLines {
            sourceLanguageByLineID.removeAll()
            floatingCommittedSourceText = ""
            floatingCurrentPartialText = ""
            pendingFloatingParagraphBreakBeforePartial = false
            floatingPresentedSourceText = ""
            floatingQueuedSourceText = ""
            floatingPresentedAt = Date.distantPast
            floatingPresentedUnreadLength = 0
            floatingDisplayTranslationText = ""
            floatingDisplayTranslationSourceText = ""
            floatingQueuedTranslationText = ""
            floatingQueuedTranslationSourceText = ""
            floatingTranslationPresentedAt = Date.distantPast
            floatingTranslationUnreadLength = 0
        } else {
            rehydrateFloatingCaptionDisplayFromCurrentLine()
        }
        pendingTranslationSourceText = ""
        translationBurstStartedAt = Date.distantPast
        if !clearsVisibleLines {
            clearPendingTranslationPlaceholders(message: AppText.translationCancelled)
        }
        resetTranslationCache()
        qwenCaptionTurns = QwenCaptionTurns()
        qwenCaptionOrder.removeAll()
        realtimeTranslationSourceText = ""
        realtimeTranslationOnlyText = ""
        realtimeTranslationParagraphs = RealtimeTranslationParagraphs()
        geminiLiveParagraphs = RealtimeTranslationParagraphs()
        geminiLiveInputTranscriptText = ""
        geminiLiveOutputTranscriptText = ""
        metaActiveTurnID = nil
        metaTurnLineIDs = [:]
        metaTurnSpeakerLabels = [:]
        metaSavedTranscriptText = ""
        activeAutosaveSourceText = ""
        activeAutosaveTranslatedText = ""
        activeAutosaveBaseFileName = nil
        transcriptCheckpointTask?.cancel()
        transcriptCheckpointTask = nil
        transcriptStartedAt = clearsVisibleLines ? .now : nil
        stopSpeaking()
        dubbingSpeechProgress.reset()
        transcriptCleanupTask?.cancel()
        transcriptCleanupTask = nil
        clearTranscribeOnlyNotice(resetActivation: clearsVisibleLines)

        if clearsVisibleLines {
            lines.removeAll()
        }
    }

    private func clearPendingTranslationPlaceholders(message: String) {
        for index in lines.indices where lines[index].translatedText == AppText.translating && !lines[index].isTranslationInterrupted {
            let line = lines[index]
            lines[index] = CaptionLine(
                id: line.id,
                sourceText: line.sourceText,
                translatedText: message,
                translatedSourceText: line.sourceText,
                createdAt: line.createdAt,
                isFinal: line.isFinal,
                revision: line.revision + 1,
                speakerLabel: line.speakerLabel,
                usesLongSessionDisplay: usesLongSessionMode
            )
        }

        if floatingDisplayTranslationText == AppText.translating {
            floatingDisplayTranslationText = message
        }
        if floatingQueuedTranslationText == AppText.translating {
            floatingQueuedTranslationText = message
        }
    }

    private func warmTranslationSession() {
        cancelTranslationSessionWarmup()
        guard !isUsingLocalTranslation, !isUsingQwenTranslation, !openAITranslationModel.isEnabled, !geminiTranslationModel.isEnabled else { return }

        let warmSourceLanguage = sourceLanguage
        let warmTargetLanguage = targetLanguage
        let warmSelectedModel = selectedModel
        let warmGeneration = pipelineLifecycle.generation
        let warmConfiguration = currentStartConfiguration()

        translationSessionWarmupGeneration = warmGeneration
        translationSessionWarmupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if let translationSessionPreparer {
                    try await translationSessionPreparer(
                        warmSourceLanguage,
                        warmTargetLanguage,
                        warmSelectedModel
                    )
                } else {
                    try await translator.prepare(
                        source: warmSourceLanguage,
                        target: warmTargetLanguage,
                        model: warmSelectedModel,
                        options: warmConfiguration.appleTranslationOptions
                    )
                    let fellBack = await translator.usesRealtimeFallback(source: warmSourceLanguage, target: warmTargetLanguage)
                    if !Task.isCancelled, currentStartConfiguration() == warmConfiguration {
                        isUsingAppleRealtimeFallback = fellBack
                    }
                }
            } catch {
                guard !Task.isCancelled,
                      translationSessionWarmupGeneration == warmGeneration,
                      pipelineLifecycle.acceptsSample(generation: warmGeneration),
                      currentStartConfiguration() == warmConfiguration
                else {
                    return
                }
                statusMessage = error.localizedDescription
            }

            if translationSessionWarmupGeneration == warmGeneration {
                translationSessionWarmupTask = nil
                translationSessionWarmupGeneration = nil
            }
        }
    }

    private func cancelTranslationSessionWarmup() {
        translationSessionWarmupTask?.cancel()
        translationSessionWarmupTask = nil
        translationSessionWarmupGeneration = nil
    }

    private func fetchModelAvailability(
        source: LanguageOption, target: LanguageOption, quality: AppleTranslationQuality
    ) async -> [String: ModelAvailability] {
        if let modelAvailabilityProvider { return await modelAvailabilityProvider(source, target) }
        return await ModelAvailabilityChecker.availability(source: source, target: target, quality: quality)
    }

    func refreshModelAvailability() {
        if let request = modelAssetDownloadRequest,
           request.configuration != currentStartConfiguration() {
            cancelModelAssetDownload()
        }
        let sourceLanguage = sourceLanguage
        let targetLanguage = targetLanguage

        modelAvailabilityTask?.cancel()
        modelAvailabilityByModelID = Dictionary(
            uniqueKeysWithValues: IntelligenceModel.allCases.map {
                ($0.id, ModelAvailability.checking(for: $0))
            }
        )
        if let request = modelAssetDownloadRequest { markModelAssetsDownloading(request) }

        let quality = appleTranslationOptions.effectiveQuality
        modelAvailabilityTask = Task { @MainActor [weak self, sourceLanguage, targetLanguage] in
            let availabilityByModelID = await self?.fetchModelAvailability(
                source: sourceLanguage, target: targetLanguage, quality: quality
            ) ?? [:]
            guard !Task.isCancelled, let self,
                  sourceLanguage == self.sourceLanguage, targetLanguage == self.targetLanguage,
                  quality == self.appleTranslationOptions.effectiveQuality else { return }
            self.modelAvailabilityByModelID = availabilityByModelID
            if let request = self.modelAssetDownloadRequest { self.markModelAssetsDownloading(request) }
        }
    }

    private func restoreSelectedSettings() {
        isRestoringSelectedSettings = true
        defer { isRestoringSelectedSettings = false }

        let defaults = settingsDefaults
        // Migrate old enabled preferences without changing stored credentials or translation settings.
        for key in [SettingsKey.isDubbingEnabled, SettingsKey.appleVoiceOutputEnabled,
                    SettingsKey.providerVoiceOutputEnabled, "qwenVoiceOutputEnabled"] {
            defaults.set(false, forKey: key)
        }
        if let data = defaults.data(forKey: "localTranslationConfiguration"),
           let config = try? JSONDecoder().decode(LocalTranslationConfiguration.self, from: data) {
            storedLocalTranslation = config
        }
        if let sourceLanguageID = defaults.string(forKey: SettingsKey.sourceLanguageID),
           let language = LanguageOption.supported.first(where: { $0.id == sourceLanguageID }) {
            sourceLanguage = language
        }
        if let targetLanguageID = defaults.string(forKey: SettingsKey.targetLanguageID),
           let language = LanguageOption.supported.first(where: { $0.id == targetLanguageID }) {
            targetLanguage = language
        }
        if let modelID = defaults.string(forKey: SettingsKey.selectedModelID),
           let model = IntelligenceModel(rawValue: modelID) {
            selectedModel = model == .appleOnDevice ? .appleSystem : model
        }
        if let modelID = defaults.string(forKey: SettingsKey.openAITranscriptionModelID),
           let model = OpenAIRealtimeTranscriptionModel(rawValue: modelID) {
            openAITranscriptionModel = model
        }
        if defaults.string(forKey: SettingsKey.openAITranslationModelID) == "gpt-realtime-translate-only" {
            openAITranslationModel = .gptRealtimeTranslate
        } else if let modelID = defaults.string(forKey: SettingsKey.openAITranslationModelID),
                  ["gpt-4.1-mini", "gpt-4.1-mini-2025-04-14"].contains(modelID) {
            openAITranslationModel = .gpt6Luna
        } else if let modelID = defaults.string(forKey: SettingsKey.openAITranslationModelID),
                  let model = OpenAIRealtimeTranslationModel(rawValue: modelID) {
            openAITranslationModel = (model.isEnabled && !model.isSupportedLiveTranslationModel && !model.usesTextTranslation)
                ? .gptRealtimeTranslate
                : model
        }
        if let modelID = defaults.string(forKey: SettingsKey.geminiTranslationModelID),
           let model = GeminiTranslationModel(rawValue: modelID) {
            geminiTranslationModel = model
        }
        if let modelID = defaults.string(forKey: SettingsKey.preferredGeminiModelID),
           let model = GeminiTranslationModel(rawValue: modelID),
           model.isEnabled {
            preferredGeminiModel = model
        } else if geminiTranslationModel.isEnabled {
            preferredGeminiModel = geminiTranslationModel
        }
        if let modelID = defaults.string(forKey: SettingsKey.metaTranscriptionModelID),
           let model = MetaTranscriptionModel(rawValue: modelID) {
            metaTranscriptionModel = model
        }
        if defaults.object(forKey: SettingsKey.metaSpeakerLabelsEnabled) != nil {
            isMetaSpeakerLabelsEnabled = defaults.bool(forKey: SettingsKey.metaSpeakerLabelsEnabled)
        }
        if defaults.object(forKey: SettingsKey.appleVoiceOutputEnabled) != nil {
            appleVoiceOutputEnabled = defaults.bool(forKey: SettingsKey.appleVoiceOutputEnabled)
        }
        if defaults.object(forKey: SettingsKey.providerVoiceOutputEnabled) != nil {
            providerVoiceOutputEnabled = defaults.bool(forKey: SettingsKey.providerVoiceOutputEnabled)
        } else if defaults.object(forKey: SettingsKey.isDubbingEnabled) != nil {
            providerVoiceOutputEnabled = defaults.bool(forKey: SettingsKey.isDubbingEnabled)
        }
        if let modelID = defaults.string(forKey: SettingsKey.speechSynthesisModelID),
           let model = SpeechSynthesisModel(rawValue: modelID) {
            speechSynthesisModel = model.isMAIVoice ? .appleSystem : model
        }
        if defaults.object(forKey: SettingsKey.translatedVoiceVolume) != nil {
            translatedVoiceVolume = Self.clampedVolume(defaults.double(forKey: SettingsKey.translatedVoiceVolume))
        }
        appleTranslationQuality = defaults.string(forKey: SettingsKey.appleTranslationQuality)
            .flatMap(AppleTranslationQuality.init(rawValue:)) ?? .realtime
        appleProtectedTermsText = String((defaults.string(forKey: SettingsKey.appleProtectedTermsText) ?? "").prefix(8_000))
        isJevSelectionEnabled = false
        if defaults.object(forKey: SettingsKey.isTranscriptLintEnabled) != nil {
            isTranscriptLintEnabled = defaults.bool(forKey: SettingsKey.isTranscriptLintEnabled)
        }
        if defaults.object(forKey: SettingsKey.isTranscriptPersistenceEnabled) != nil {
            isTranscriptPersistenceEnabled = defaults.bool(forKey: SettingsKey.isTranscriptPersistenceEnabled)
        }
        savesTranscriptTimestamps = defaults.bool(forKey: SettingsKey.savesTranscriptTimestamps)
        if let modeID = defaults.string(forKey: SettingsKey.floatingCaptionDisplayMode),
           let mode = FloatingCaptionDisplayMode(rawValue: modeID) {
            if isTranscribeOnlyMode {
                floatingCaptionDisplayModeBeforeTranscribeOnly = mode
                floatingCaptionDisplayMode = .original
            } else {
                floatingCaptionDisplayMode = mode
            }
        }
        if let sizeID = defaults.string(forKey: SettingsKey.floatingCaptionTextSize),
           let size = FloatingCaptionTextSize(rawValue: sizeID) {
            floatingCaptionTextSize = size
        }
        if let lineCountID = defaults.string(forKey: SettingsKey.floatingCaptionLineCount),
           let rawValue = Int(lineCountID),
           let lineCount = FloatingCaptionLineCount(rawValue: rawValue) {
            floatingCaptionLineCount = lineCount
        }
        if defaults.object(forKey: SettingsKey.keepsFloatingCaptionAboveOtherWindows) != nil {
            keepsFloatingCaptionAboveOtherWindows = defaults.bool(forKey: SettingsKey.keepsFloatingCaptionAboveOtherWindows)
        }
        if let stabilityID = defaults.string(forKey: SettingsKey.floatingCaptionStability),
           let stability = FloatingCaptionStability(rawValue: stabilityID) {
            floatingCaptionStability = stability
        }
        if let alignmentID = defaults.string(forKey: SettingsKey.floatingCaptionTextAlignment),
           let alignment = FloatingCaptionTextAlignment(rawValue: alignmentID) {
            floatingCaptionTextAlignment = alignment
        }
        if let data = defaults.data(forKey: SettingsKey.floatingCaptionStyle),
           let style = try? JSONDecoder().decode(FloatingCaptionStyle.self, from: data) {
            floatingCaptionStyle = style
        }
        if defaults.object(forKey: SettingsKey.floatingCaptionCustomPointSize) != nil {
            floatingCaptionCustomPointSize = CGFloat(defaults.double(forKey: SettingsKey.floatingCaptionCustomPointSize))
        }
        if defaults.object(forKey: SettingsKey.floatingCaptionWindowWidth) != nil {
            floatingCaptionWindowWidth = CGFloat(defaults.double(forKey: SettingsKey.floatingCaptionWindowWidth))
        } else if let frame = FloatingCaptionWindowController.persistedFrame(in: defaults) {
            floatingCaptionWindowWidth = frame.width
        }
        if let textColorHex = defaults.string(forKey: SettingsKey.floatingCaptionTextColorHex) {
            floatingCaptionTextColorHex = FloatingCaptionAppearance.normalizedHex(
                textColorHex,
                fallback: FloatingCaptionAppearance.defaultTextColorHex
            )
        }
        if let backgroundColorHex = defaults.string(forKey: SettingsKey.floatingCaptionBackgroundColorHex) {
            floatingCaptionBackgroundColorHex = FloatingCaptionAppearance.normalizedHex(
                backgroundColorHex,
                fallback: FloatingCaptionAppearance.defaultBackgroundColorHex
            )
        }
        if defaults.object(forKey: SettingsKey.floatingCaptionBackgroundOpacity) != nil {
            floatingCaptionBackgroundOpacity = FloatingCaptionAppearance.clampedOpacity(
                defaults.double(forKey: SettingsKey.floatingCaptionBackgroundOpacity)
            )
        }
        if defaults.object(forKey: SettingsKey.paragraphBreakSilenceInterval) != nil {
            paragraphBreakSilenceInterval = min(
                max(defaults.double(forKey: SettingsKey.paragraphBreakSilenceInterval), 1),
                15
            )
        }
        if let contentModeID = defaults.string(forKey: SettingsKey.savedTranscriptContentMode),
           let contentMode = SavedTranscriptContentMode(rawValue: contentModeID) {
            savedTranscriptContentMode = contentMode
        }
        if let durationModeID = defaults.string(forKey: SettingsKey.sessionDurationMode),
           let durationMode = SessionDurationMode(rawValue: durationModeID) {
            sessionDurationMode = durationMode
        }
        let hasSavedRecognitionEngine = defaults.object(forKey: "whisperRecognitionEnabled") != nil
        whisperRecognitionEnabled = !hasSavedRecognitionEngine || defaults.bool(forKey: "whisperRecognitionEnabled")
        multitalkerRecognitionEnabled = defaults.bool(forKey: "multitalkerRecognitionEnabled")
        if let data = defaults.data(forKey: "speechActivity"),
           let settings = try? JSONDecoder().decode(SpeechActivitySettings.self, from: data) {
            speechActivity = settings.validated
        }
        contextualCaptionCorrectionEnabled = defaults.object(forKey: "contextualCaptionCorrectionEnabled") as? Bool ?? true
        qwenASRModel = defaults.string(forKey: "qwenASRModel") ?? ""
        nemotronRecognitionEnabled = !hasSavedRecognitionEngine || defaults.bool(forKey: "nemotronRecognitionEnabled")
        if let folder = defaults.string(forKey: "nemotronRuntimeFolder"), !folder.isEmpty { nemotronRuntimeFolder = folder }
        if let model = defaults.string(forKey: "whisperModel"), ["tiny", "base", "small"].contains(model) { whisperModel = model }
        whisperModelFolders = defaults.dictionary(forKey: "whisperModelFolders") as? [String: String] ?? [:]
        if let old = defaults.string(forKey: "whisperModelFolder"), !old.isEmpty,
           let actual = WhisperModelFiles.identity(folder: URL(fileURLWithPath: old)),
           whisperModelFolders[actual] == nil {
            whisperModelFolders[actual] = old
        }
        audioOnlySystemCapture = defaults.bool(forKey: SettingsKey.audioOnlySystemCapture)
        if let audioInputSourceID = defaults.string(forKey: SettingsKey.audioInputSource),
           let source = AudioInputSource(rawValue: audioInputSourceID) {
            audioInputSource = source
        }
        if let deviceID = defaults.string(forKey: SettingsKey.selectedMicrophoneInputDeviceID) {
            selectedMicrophoneInputDeviceID = deviceID
        }
        isAppleSourceAutoDetectionEnabled = isAppleSourceAutoDetectionAvailable
            && defaults.bool(forKey: SettingsKey.isAppleSourceAutoDetectionEnabled)
        refreshMicrophoneInputDevices()
        azureSpeechEndpoint = defaults.string(forKey: "azureSpeechEndpoint") ?? ""
        azureTranscriptionModel = defaults.string(forKey: "azureTranscriptionModel").flatMap(AzureTranscriptionModel.init(rawValue:)) ?? .transcribe2
        maiStreamingEndpoint = defaults.string(forKey: "maiStreamingEndpoint") ?? ""
        maiStreamingDeployment = defaults.string(forKey: "maiStreamingDeployment") ?? ""
        maiVoiceName = defaults.string(forKey: "maiVoiceName") ?? ""
        let retiredAzureWasSelected = defaults.bool(forKey: "azureMAIEnabled")
        let restoredGPTTranscriptionMode =
            defaults.string(forKey: SettingsKey.openAITranscriptionModelID)
            == OpenAIRealtimeTranscriptionModel.gptLiveTranscribe.rawValue
        let restoredGeminiTranscriptionMode = geminiTranslationModel.isTranscription
        let restoredMetaTranscriptionMode = metaTranscriptionModel.isEnabled
        let retiredNariModel = defaults.string(forKey: SettingsKey.nariTranscriptionModelID)
            .flatMap(NariTranscriptionModel.init(rawValue:)) ?? .off
        isNariSourceAutoDetectionEnabled = defaults.bool(forKey: SettingsKey.nariSourceAutoDetectionEnabled)
        let restoredGrokModel = defaults.string(forKey: SettingsKey.grokTranscriptionModelID)
            .flatMap(GrokTranscriptionModel.init(rawValue:)) ?? .off
        isGrokSourceAutoDetectionEnabled = defaults.object(forKey: SettingsKey.grokSourceAutoDetectionEnabled) as? Bool ?? true
        qwenWorkspaceID = defaults.string(forKey: "qwenWorkspaceID") ?? ""
        qwenVoiceOutputEnabled = defaults.bool(forKey: "qwenVoiceOutputEnabled")
        let restoredQwenModel = defaults.string(forKey: "qwenTranslationModelID")
            .flatMap(QwenTranslationModel.init(rawValue:)) ?? .off
        let restoredPreferredQwenModel = defaults.string(forKey: "preferredQwenTranslationModelID")
            .flatMap(QwenTranslationModel.init(rawValue:))
        if let restoredPreferredQwenModel, restoredPreferredQwenModel.isEnabled {
            preferredQwenModel = restoredPreferredQwenModel
        } else if restoredQwenModel.isEnabled {
            preferredQwenModel = restoredQwenModel
        }
        if restoredQwenModel.isEnabled {
            qwenTranslationModel = restoredQwenModel
        } else if restoredGrokModel.isEnabled {
            grokTranscriptionModel = restoredGrokModel
            if selectedModel == .appleSpeechOnly { prepareTranscribeOnlyPresentation() }
        } else if restoredGPTTranscriptionMode {
            geminiTranslationModel = .off
            metaTranscriptionModel = .off
            openAITranscriptionModel = .gptLiveTranscribe
            if openAITranslationModel.usesTextTranslation {
                selectedModel = .appleSystem
            } else {
                if floatingCaptionDisplayModeBeforeTranscribeOnly == nil {
                    floatingCaptionDisplayModeBeforeTranscribeOnly = floatingCaptionDisplayMode
                }
                selectedModel = .appleSpeechOnly
                openAITranslationModel = .off
                floatingCaptionDisplayMode = .original
                isDubbingEnabled = false
            }
        } else if restoredGeminiTranscriptionMode {
            if floatingCaptionDisplayModeBeforeTranscribeOnly == nil {
                floatingCaptionDisplayModeBeforeTranscribeOnly = floatingCaptionDisplayMode
            }
            selectedModel = .appleSystem
            openAITranscriptionModel = .off
            openAITranslationModel = .off
            metaTranscriptionModel = .off
            floatingCaptionDisplayMode = .original
            isDubbingEnabled = false
        } else if restoredMetaTranscriptionMode {
            selectedModel = .appleSystem
            openAITranscriptionModel = .off
            openAITranslationModel = .off
            geminiTranslationModel = .off
        } else if openAITranslationModel.isEnabled {
            openAITranscriptionModel = .off
        } else if openAITranscriptionModel == .gptRealtimeWhisper {
            openAITranscriptionModel = .off
        }
        // Do not resurrect retired providers from older installations. Keep any
        // supported provider and local recognition/language preferences intact.
        if (retiredAzureWasSelected || retiredNariModel.isEnabled),
           !qwenTranslationModel.isEnabled, !grokTranscriptionModel.isEnabled,
           !openAITranscriptionModel.isEnabled, !openAITranslationModel.isEnabled,
           !geminiTranslationModel.isEnabled, !metaTranscriptionModel.isEnabled {
            selectedModel = .appleSystem
            restoreFloatingCaptionDisplayModeAfterTranscribeOnly()
        }
        if isUsingOpenAIRealtime {
            preferredOpenAIOutputMode = liveOutputMode
        } else {
            preferredOpenAIOutputMode = defaults.string(forKey: SettingsKey.preferredOpenAIOutputMode)
                .flatMap(LiveOutputMode.init(rawValue:))
                ?? (restoredGPTTranscriptionMode ? .transcription : .translation)
        }
        if isUsingQwenTranslation {
            applyVoiceOutputDefault(qwenVoiceOutputEnabled)
        } else if (restoredGrokModel.isEnabled && isTranscribeOnlyMode) || restoredGPTTranscriptionMode || restoredGeminiTranscriptionMode {
            applyVoiceOutputDefault(false)
        } else {
            applyRestoredVoiceOutputPreference()
        }
    }

    private func persistSelectedSettings() {
        guard !isRestoringSelectedSettings else { return }

        if let request = modelAssetDownloadRequest,
           request.configuration != currentStartConfiguration() {
            cancelModelAssetDownload()
            refreshModelAvailability()
        }

        let defaults = settingsDefaults
        if let data = try? JSONEncoder().encode(localTranslation) {
            defaults.set(data, forKey: "localTranslationConfiguration")
        }
        defaults.set(sourceLanguage.id, forKey: SettingsKey.sourceLanguageID)
        defaults.set(targetLanguage.id, forKey: SettingsKey.targetLanguageID)
        defaults.set(selectedModel.id, forKey: SettingsKey.selectedModelID)
        defaults.set(openAITranscriptionModel.id, forKey: SettingsKey.openAITranscriptionModelID)
        defaults.set(openAITranslationModel.id, forKey: SettingsKey.openAITranslationModelID)
        defaults.set(geminiTranslationModel.id, forKey: SettingsKey.geminiTranslationModelID)
        defaults.set(preferredOpenAIOutputMode.rawValue, forKey: SettingsKey.preferredOpenAIOutputMode)
        defaults.set(preferredGeminiModel.id, forKey: SettingsKey.preferredGeminiModelID)
        defaults.set(isUsingAzureMAI, forKey: "azureMAIEnabled")
        defaults.set(azureSpeechEndpoint, forKey: "azureSpeechEndpoint")
        defaults.set(azureTranscriptionModel.rawValue, forKey: "azureTranscriptionModel")
        defaults.set(maiStreamingEndpoint, forKey: "maiStreamingEndpoint")
        defaults.set(maiStreamingDeployment, forKey: "maiStreamingDeployment")
        defaults.set(maiVoiceName, forKey: "maiVoiceName")
        defaults.set(metaTranscriptionModel.id, forKey: SettingsKey.metaTranscriptionModelID)
        defaults.set(qwenTranslationModel.rawValue, forKey: "qwenTranslationModelID")
        defaults.set((qwenTranslationModel.isEnabled ? qwenTranslationModel : preferredQwenModel).rawValue,
                     forKey: "preferredQwenTranslationModelID")
        defaults.set(qwenWorkspaceID, forKey: "qwenWorkspaceID")
        defaults.set(qwenVoiceOutputEnabled, forKey: "qwenVoiceOutputEnabled")
        defaults.set(grokTranscriptionModel.rawValue, forKey: SettingsKey.grokTranscriptionModelID)
        defaults.set(isGrokSourceAutoDetectionEnabled, forKey: SettingsKey.grokSourceAutoDetectionEnabled)
        defaults.set(nariTranscriptionModel.rawValue, forKey: SettingsKey.nariTranscriptionModelID)
        defaults.set(isNariSourceAutoDetectionEnabled, forKey: SettingsKey.nariSourceAutoDetectionEnabled)
        defaults.set(isMetaSpeakerLabelsEnabled, forKey: SettingsKey.metaSpeakerLabelsEnabled)
        defaults.set(isDubbingEnabled, forKey: SettingsKey.isDubbingEnabled)
        defaults.set(appleVoiceOutputEnabled, forKey: SettingsKey.appleVoiceOutputEnabled)
        defaults.set(providerVoiceOutputEnabled, forKey: SettingsKey.providerVoiceOutputEnabled)
        defaults.set(speechSynthesisModel.rawValue, forKey: SettingsKey.speechSynthesisModelID)
        defaults.set(translatedVoiceVolume, forKey: SettingsKey.translatedVoiceVolume)
        defaults.set(appleTranslationQuality.rawValue, forKey: SettingsKey.appleTranslationQuality)
        defaults.set(appleProtectedTermsText, forKey: SettingsKey.appleProtectedTermsText)
        defaults.set(isJevSelectionEnabled, forKey: SettingsKey.isJevSelectionEnabled)
        defaults.set(isTranscriptLintEnabled, forKey: SettingsKey.isTranscriptLintEnabled)
        defaults.set(isTranscriptPersistenceEnabled, forKey: SettingsKey.isTranscriptPersistenceEnabled)
        defaults.set(savesTranscriptTimestamps, forKey: SettingsKey.savesTranscriptTimestamps)
        defaults.set(
            (floatingCaptionDisplayModeBeforeTranscribeOnly ?? floatingCaptionDisplayMode).id,
            forKey: SettingsKey.floatingCaptionDisplayMode
        )
        defaults.set(floatingCaptionTextSize.id, forKey: SettingsKey.floatingCaptionTextSize)
        defaults.set(floatingCaptionLineCount.id, forKey: SettingsKey.floatingCaptionLineCount)
        defaults.set(keepsFloatingCaptionAboveOtherWindows, forKey: SettingsKey.keepsFloatingCaptionAboveOtherWindows)
        defaults.set(floatingCaptionStability.id, forKey: SettingsKey.floatingCaptionStability)
        defaults.set(floatingCaptionTextAlignment.id, forKey: SettingsKey.floatingCaptionTextAlignment)
        if let data = try? JSONEncoder().encode(floatingCaptionStyle) {
            defaults.set(data, forKey: SettingsKey.floatingCaptionStyle)
        }
        defaults.set(Double(floatingCaptionCustomPointSize), forKey: SettingsKey.floatingCaptionCustomPointSize)
        defaults.set(Double(floatingCaptionWindowWidth), forKey: SettingsKey.floatingCaptionWindowWidth)
        defaults.set(floatingCaptionTextColorHex, forKey: SettingsKey.floatingCaptionTextColorHex)
        defaults.set(floatingCaptionBackgroundColorHex, forKey: SettingsKey.floatingCaptionBackgroundColorHex)
        defaults.set(floatingCaptionBackgroundOpacity, forKey: SettingsKey.floatingCaptionBackgroundOpacity)
        defaults.set(paragraphBreakSilenceInterval, forKey: SettingsKey.paragraphBreakSilenceInterval)
        defaults.set(savedTranscriptContentMode.id, forKey: SettingsKey.savedTranscriptContentMode)
        defaults.set(sessionDurationMode.id, forKey: SettingsKey.sessionDurationMode)
        defaults.set(whisperRecognitionEnabled, forKey: "whisperRecognitionEnabled")
        defaults.set(multitalkerRecognitionEnabled, forKey: "multitalkerRecognitionEnabled")
        defaults.set(try? JSONEncoder().encode(speechActivity.validated), forKey: "speechActivity")
        defaults.set(contextualCaptionCorrectionEnabled, forKey: "contextualCaptionCorrectionEnabled")
        defaults.set(qwenASRModel, forKey: "qwenASRModel")
        defaults.set(nemotronRecognitionEnabled, forKey: "nemotronRecognitionEnabled")
        defaults.set(nemotronRuntimeFolder, forKey: "nemotronRuntimeFolder")
        defaults.set(whisperModel, forKey: "whisperModel")
        defaults.set(whisperModelFolder, forKey: "whisperModelFolder")
        defaults.set(whisperModelFolders, forKey: "whisperModelFolders")
        defaults.set(audioOnlySystemCapture, forKey: SettingsKey.audioOnlySystemCapture)
        defaults.set(audioInputSource.id, forKey: SettingsKey.audioInputSource)
        defaults.set(selectedMicrophoneInputDeviceID, forKey: SettingsKey.selectedMicrophoneInputDeviceID)
        defaults.set(isAppleSourceAutoDetectionEnabled, forKey: SettingsKey.isAppleSourceAutoDetectionEnabled)
    }

    private func stopCapture() async {
        await systemAudioCapture.stop()
        await microphoneAudioCapture.stop()
    }

    func floatingCaptionText(from text: String?, usesPrimaryFont: Bool = true) -> String {
        guard let text else { return "" }
        let started = PipelineDiagnostics.isEnabled ? ProcessInfo.processInfo.systemUptime : 0
        let pointSize = usesPrimaryFont ? floatingCaptionPrimaryPointSize : floatingCaptionSecondaryPointSize
        let result = floatingCaptionLayoutCache.text(
            text,
            maxLines: floatingCaptionEffectiveLineCount,
            availableWidth: floatingCaptionMeasuredTextWidth,
            font: floatingCaptionStyle.nativeFont(size: pointSize, primary: usesPrimaryFont),
            fallbackWidthUnits: floatingCaptionMeasuredTextWidth > 0
                ? 0 : floatingCaptionLineWidthUnits(usesPrimaryFont: usesPrimaryFont)
        )
        if PipelineDiagnostics.isEnabled {
            PipelineDiagnostics.record("floating.layout", values: [
                "elapsed_ms": (ProcessInfo.processInfo.systemUptime - started) * 1_000,
                "reused": floatingCaptionLayoutCache.didReuseLastResult ? 1 : 0,
                "characters": Double(text.count)
            ])
        }
        return result
    }

    func floatingCaptionLineWidthUnits(usesPrimaryFont: Bool) -> Double {
        let textSize = floatingCaptionTextSize
        let pointSize = usesPrimaryFont ? floatingCaptionPrimaryPointSize : floatingCaptionSecondaryPointSize
        let measuredUnits = FloatingCaptionTextSize.lineWidthUnits(
            forAvailableWidth: floatingCaptionMeasuredTextWidth,
            pointSize: pointSize * floatingCaptionStyle.fontFamily.widthScale
        )
        guard measuredUnits > 0 else {
            let fallback = textSize.floatingLineWidthUnits
            return usesPrimaryFont
                ? fallback
                : fallback * Double(floatingCaptionPrimaryPointSize / floatingCaptionSecondaryPointSize)
        }
        return measuredUnits
    }

    private var floatingSourceUsesPrimaryFont: Bool {
        floatingCaptionDisplayMode != .originalAndTranslation
    }

    private func loadSavedTranscripts() {
        do {
            try FileManager.default.createDirectory(
                at: transcriptsDirectoryURL,
                withIntermediateDirectories: true
            )
            let fileURLs = try FileManager.default.contentsOfDirectory(
                at: transcriptsDirectoryURL,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            let transcriptFiles = fileURLs
                .filter { $0.pathExtension == "txt" }
                .compactMap { fileURL -> SavedTranscriptFile? in
                    let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
                    return SavedTranscriptFile(
                        fileName: fileURL.lastPathComponent,
                        previewText: transcriptPreview(fileURL: fileURL),
                        updatedAt: values?.contentModificationDate ?? Date.distantPast
                    )
                }
            savedTranscripts = groupedSavedTranscripts(from: transcriptFiles)
            let titles = (try? SavedTranscriptTitleStore(directory: transcriptsDirectoryURL).load()) ?? [:]
            for index in savedTranscripts.indices {
                if let title = titles[savedTitleKey(savedTranscripts[index])], !title.isEmpty {
                    savedTranscripts[index].title = title
                }
            }
            sortSavedTranscripts()
        } catch {
            savedTranscripts = []
        }
    }

    private func transcriptPreview(fileURL: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return "" }
        defer { try? handle.close() }

        let data = (try? handle.read(upToCount: 4_096)) ?? Data()
        return String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func loadTranscriptText(fileName: String) -> String? {
        try? String(contentsOf: transcriptURL(fileName: fileName), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func groupedSavedTranscripts(from files: [SavedTranscriptFile]) -> [SavedTranscript] {
        var standaloneTranscripts: [SavedTranscript] = []
        var partialTranscripts: [String: PartialSavedTranscript] = [:]

        for file in files {
            if let variant = transcriptVariantInfo(file.fileName) {
                var partial = partialTranscripts[variant.baseFileName] ?? PartialSavedTranscript()
                switch variant.part {
                case .original:
                    partial.original = file
                case .translation:
                    partial.translation = file
                }
                partialTranscripts[variant.baseFileName] = partial
            } else {
                standaloneTranscripts.append(
                    SavedTranscript(
                        fileName: file.fileName,
                        sourceText: file.previewText,
                        updatedAt: file.updatedAt
                    )
                )
            }
        }

        for (baseFileName, partial) in partialTranscripts {
            if let original = partial.original, let translation = partial.translation {
                standaloneTranscripts.append(
                    SavedTranscript(
                        id: baseFileName,
                        sourceFileName: original.fileName,
                        translationFileName: translation.fileName,
                        sourceText: original.previewText,
                        translatedText: translation.previewText,
                        updatedAt: max(original.updatedAt, translation.updatedAt)
                    )
                )
            } else if let original = partial.original {
                standaloneTranscripts.append(
                    SavedTranscript(
                        fileName: original.fileName,
                        sourceText: original.previewText,
                        updatedAt: original.updatedAt
                    )
                )
            } else if let translation = partial.translation {
                standaloneTranscripts.append(
                    SavedTranscript(
                        fileName: translation.fileName,
                        sourceText: translation.previewText,
                        updatedAt: translation.updatedAt
                    )
                )
            }
        }

        return standaloneTranscripts
    }

    private func stageTranscriptForSave(_ sourceText: String, translatedText: String? = nil) {
        guard isTranscriptPersistenceEnabled else { return }

        // 전체 이력 조합은 체크포인트에서만 수행해 매 부분 결과의 비용을 제한한다.
        let sourceText = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourceText.isEmpty else { return }

        activeAutosaveSourceText = sourceText
        if let translatedText {
            let translatedText = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !translatedText.isEmpty, translatedText != AppText.translating {
                activeAutosaveTranslatedText = translatedText
            }
        }
        scheduleTranscriptCheckpointIfNeeded()
    }

    private func scheduleTranscriptCheckpointIfNeeded() {
        guard isTranscriptPersistenceEnabled, isRunning, transcriptCheckpointTask == nil else { return }

        let intervalMilliseconds = max(Int(transcriptCheckpointInterval * 1_000), 1)
        transcriptCheckpointTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isRunning {
                try? await Task.sleep(for: .milliseconds(intervalMilliseconds))
                guard !Task.isCancelled, self.isRunning else { break }
                if !self.isPaused {
                    _ = self.checkpointPendingTranscriptSave()
                }
            }
        }
    }

    @discardableResult
    private func checkpointPendingTranscriptSave() -> Bool {
        guard isTranscriptPersistenceEnabled else { return false }
        return persistPendingTranscriptSave(clearsStagedText: false, reloadsLibrary: false)
    }

    @discardableResult
    private func flushPendingTranscriptSave() -> Bool {
        guard isTranscriptPersistenceEnabled else { return false }
        return persistPendingTranscriptSave(clearsStagedText: true, reloadsLibrary: true)
    }

    @discardableResult
    private func persistPendingTranscriptSave(
        clearsStagedText: Bool,
        reloadsLibrary: Bool
    ) -> Bool {
        guard isTranscriptPersistenceEnabled else { return false }

        if isUsingQwenTranslation {
            // Save only text confirmed by the provider, including periodic checkpoints.
            let confirmed = lines.lazy.filter { $0.isFinal && !$0.isSourcePlaceholder }
            activeAutosaveSourceText = confirmed.map(\.sourceText).joined(separator: "\n")
            activeAutosaveTranslatedText = confirmed.filter { $0.isTranslationComplete && $0.hasUsableTranslation }
                .map(\.translatedText).joined(separator: "\n")
        } else if isUsingOpenAIRealtimeTranslation || isUsingGeminiTranslation {
            activeAutosaveSourceText = lines.lazy.filter { !$0.isSourcePlaceholder }
                .map(\.sourceText).joined(separator: "\n\n")
            activeAutosaveTranslatedText = lines.lazy.filter(\.hasUsableTranslation)
                .map(\.translatedText).joined(separator: "\n\n")
        } else if isUsingGPTTranscriptionMode {
            activeAutosaveSourceText = lines.lazy.filter { !$0.isSourcePlaceholder }
                .map(\.sourceText).joined(separator: "\n")
            activeAutosaveTranslatedText = lines.lazy.filter {
                $0.hasUsableTranslation && $0.isTranslationComplete && $0.translatedSourceText == $0.sourceText
            }.map(\.translatedText).joined(separator: "\n")
        } else if isUsingGrokSTT || isUsingNariSTT {
            activeAutosaveSourceText = isUsingGrokSTT ? grokSavedTranscriptText : nariSavedTranscriptText
            activeAutosaveTranslatedText = lines.filter {
                $0.isFinal && $0.translatedSourceText == $0.sourceText
                    && !$0.translatedText.isEmpty && $0.translatedText != AppText.translating
                    && $0.translatedText != AppText.translationCancelled
            }.map(\.translatedText).joined(separator: "\n")
        } else {
            let usesCaptionParagraphs = usesAppleCaptionRollover && lines.count > 1
            let currentSourceText = usesCaptionParagraphs
                ? appleSavedSourceTranscriptText
                : visibleTranscript().trimmingCharacters(in: .whitespacesAndNewlines)
            if !currentSourceText.isEmpty {
                activeAutosaveSourceText = currentSourceText
            }
            if usesCaptionParagraphs {
                let translatedText = appleSavedTranslatedTranscriptText
                if !translatedText.isEmpty {
                    activeAutosaveTranslatedText = translatedText
                }
            }
        }

        let sourceText = activeAutosaveSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let translatedText = activeAutosaveTranslatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filenameText = sourceText.isEmpty ? translatedText : sourceText
        guard !filenameText.isEmpty else { return false }

        let baseFileName = activeAutosaveBaseFileName
            ?? makeTranscriptFileName(for: filenameText, date: Date())
        let savedFiles = savedTranscriptFiles(
            sourceText: sourceText,
            translatedText: translatedText,
            baseFileName: baseFileName
        )
        guard !savedFiles.isEmpty else { return false }
        activeAutosaveBaseFileName = baseFileName

        for savedFile in savedFiles {
            guard writeTranscriptText(savedFile.text, fileName: savedFile.fileName) else {
                return false
            }
        }

        if clearsStagedText {
            activeAutosaveSourceText = ""
            activeAutosaveTranslatedText = ""
            activeAutosaveBaseFileName = nil
        }
        if reloadsLibrary {
            loadSavedTranscripts()
        }
        return true
    }

    private var appleSavedSourceTranscriptText: String {
        lines
            .map { $0.sourceText.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    private var appleSavedTranslatedTranscriptText: String {
        lines
            .map { $0.translatedText.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != AppText.translating }
            .joined(separator: "\n\n")
    }

    private func savedTranscriptFiles(
        sourceText: String,
        translatedText: String,
        baseFileName: String
    ) -> [(fileName: String, text: String)] {
        var sourceText = sourceText
        var translatedText = translatedText
        if savesTranscriptTimestamps, let transcriptStartedAt {
            let recordedLines = isUsingQwenTranslation ? lines.filter { $0.isFinal && !$0.isSourcePlaceholder } : lines
            sourceText = SavedTranscriptTimestamp.annotate(sourceText, segments: recordedLines.map { line in
                let text = isUsingMetaScribe ? metaSavedSourceText(for: line) : line.sourceText
                return .init(text: text, shownAt: line.createdAt)
            }, startedAt: transcriptStartedAt)
            translatedText = SavedTranscriptTimestamp.annotate(translatedText, segments: recordedLines.compactMap {
                guard $0.hasUsableTranslation, !isUsingQwenTranslation || $0.isTranslationComplete else { return nil }
                return .init(text: $0.translatedText, shownAt: $0.createdAt)
            }, startedAt: transcriptStartedAt)
        }

        switch effectiveSavedTranscriptContentMode {
        case .original:
            return sourceText.isEmpty ? [] : [(baseFileName, sourceText)]
        case .translation:
            return [(baseFileName, translatedText.isEmpty ? sourceText : translatedText)]
        case .originalAndTranslation:
            return [(suffix: "original", text: sourceText), (suffix: "translation", text: translatedText)]
                .filter { !$0.text.isEmpty }
                .map { (transcriptVariantFileName(baseFileName, suffix: $0.suffix), $0.text) }
        }
    }

    @discardableResult
    private func writeTranscriptText(_ text: String, fileName: String) -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: transcriptsDirectoryURL,
                withIntermediateDirectories: true
            )
            try text.write(
                to: transcriptURL(fileName: fileName),
                atomically: true,
                encoding: .utf8
            )
            return true
        } catch {
            statusMessage = AppText.saveLibraryFailed(error.localizedDescription)
            return false
        }
    }

    private func showToast(_ message: String) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastSequence += 1

        let sequence = toastSequence
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard toastSequence == sequence else { return }
            toastMessage = nil
        }
    }

    private func sortSavedTranscripts() {
        savedTranscripts.sort { $0.updatedAt > $1.updatedAt }
    }

    private var transcriptsDirectoryURL: URL {
        if let transcriptsDirectoryOverride {
            return transcriptsDirectoryOverride
        }

        let supportDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        return supportDirectory
            .appendingPathComponent("AirTranslate", isDirectory: true)
            .appendingPathComponent("Transcripts", isDirectory: true)
    }

    private func transcriptURL(fileName: String) -> URL {
        transcriptsDirectoryURL.appendingPathComponent(fileName)
    }

    private func transcriptVariantFileName(_ fileName: String, suffix: String) -> String {
        let stem = fileName.hasSuffix(".txt") ? String(fileName.dropLast(4)) : fileName
        return "\(stem)_\(suffix).txt"
    }

    private func legacyTranscriptVariantFileName(_ fileName: String, suffix: String) -> String {
        let stem = fileName.hasSuffix(".txt") ? String(fileName.dropLast(4)) : fileName
        return "\(stem)-\(suffix).txt"
    }

    private func transcriptVariantInfo(_ fileName: String) -> (baseFileName: String, part: SavedTranscriptPart)? {
        let variants: [(suffix: String, part: SavedTranscriptPart)] = [
            ("_original.txt", .original),
            ("_translation.txt", .translation),
            ("-original.txt", .original),
            ("-translation.txt", .translation)
        ]

        for variant in variants where fileName.hasSuffix(variant.suffix) {
            let stem = String(fileName.dropLast(variant.suffix.count))
            return ("\(stem).txt", variant.part)
        }

        return nil
    }

    private func makeTranscriptFileName(for sourceText: String, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let timestamp = formatter.string(from: date)
        let baseName = "\(timestamp)_\(shortFileTitle(from: sourceText))"
        var fileName = "\(baseName).txt"
        var suffix = 2

        while transcriptFileExists(fileName) {
            fileName = "\(baseName)_\(suffix).txt"
            suffix += 1
        }

        return fileName
    }

    private func transcriptFileExists(_ fileName: String) -> Bool {
        let fileNames = [
            fileName,
            transcriptVariantFileName(fileName, suffix: "original"),
            transcriptVariantFileName(fileName, suffix: "translation"),
            legacyTranscriptVariantFileName(fileName, suffix: "original"),
            legacyTranscriptVariantFileName(fileName, suffix: "translation")
        ]
        return fileNames.contains { FileManager.default.fileExists(atPath: transcriptURL(fileName: $0).path) }
    }

    private func shortFileTitle(from sourceText: String) -> String {
        let firstLine = sourceText
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first
            .map(String.init) ?? AppText.untitledTranscript
        let allowedCharacters = CharacterSet.letters
            .union(.decimalDigits)
            .union(.whitespacesAndNewlines)
            .union(CharacterSet(charactersIn: "-_"))
        let readableText = String(firstLine.unicodeScalars.map { scalar in
            allowedCharacters.contains(scalar) ? Character(scalar) : " "
        })
        let sanitized = readableText
            .replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".-_ "))

        guard !sanitized.isEmpty else {
            return AppText.untitledTranscript.replacingOccurrences(of: " ", with: "-")
        }

        return String(sanitized.prefix(32))
    }

    private func appendCaption(
        sourceText: String,
        recognizedLanguage: LanguageOption,
        confidence: Double,
        isFinal: Bool,
        metadata: AppleSpeechRecognitionMetadata? = nil
    ) {
        guard isRunning, !isPaused else { return }
        guard sourceText != lastRecognizedText || isFinal != lastRecognizedWasFinal || metadata != nil else { return }
        guard appleRecognitionTranslationPolicy.acceptsRecognition(
            metadata,
            state: appleRecognitionTranslationState
        ) else {
            return
        }

        let now = Date()
        let hadLongSilence = now.timeIntervalSince(lastRecognitionAt) > paragraphBreakSilenceInterval
        if shouldRequestAutoDetectionLanguageChange(
            recognizedLanguage: recognizedLanguage,
            confidence: confidence,
            hadLongSilence: hadLongSilence
        ) {
            pauseForAutoDetectionLanguageChange(
                detectedLanguage: recognizedLanguage,
                sourceText: sourceText,
                confidence: confidence
            )
            return
        }
        guard shouldAcceptRecognizedLanguage(
            recognizedLanguage: recognizedLanguage,
            confidence: confidence,
            hadLongSilence: hadLongSilence
        ) else {
            return
        }
        let direction = translationDirection(recognizedLanguage: recognizedLanguage)
        let updatedSourceText: String
        if metadata != nil {
            updatedSourceText = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
            prepareAppleSpeechSegmentForAuthoritativeUpdate(
                sourceText: updatedSourceText,
                language: direction.source,
                metadata: metadata
            )
        } else {
            updatedSourceText = accumulatedTranscript(
                incoming: sourceText,
                hadLongSilence: hadLongSilence,
                isFinal: isFinal,
                language: direction.source
            )
        }
        guard !updatedSourceText.isEmpty else { return }

        lastRecognizedText = sourceText
        lastRecognizedWasFinal = isFinal
        lastRecognitionAt = now
        contextualCaptionCorrectionTask?.cancel()
        transcriptCleanupTask?.cancel()

        if let currentLineID,
           let index = lines.firstIndex(where: { $0.id == currentLineID }) {
            let existingLine = lines[index]
            let sourceLanguageChanged = sourceLanguageByLineID[existingLine.id] != direction.source
            sourceLanguageByLineID[existingLine.id] = direction.source
            updateAppleSpeechIdentity(lineID: existingLine.id, metadata: metadata)
            guard updatedSourceText != existingLine.sourceText || sourceLanguageChanged || metadata != nil else { return }
            if sourceLanguageChanged, updatedSourceText == existingLine.sourceText {
                pendingTranslationSourceText = ""
                requestTranslationForAppleRecognition(
                    for: existingLine,
                    source: direction.source,
                    target: direction.target,
                    metadata: metadata
                )
                finalizeAppleSpeechSegmentIfNeeded(lineID: existingLine.id, metadata: metadata)
                return
            }

            if shouldPresentCaptionUpdate(sourceText: updatedSourceText, isFinal: isFinal) {
                clearPendingCaptionPresentation()
                let updatedLine = presentCaptionLineUpdate(
                    lineID: existingLine.id,
                    sourceText: updatedSourceText,
                    isFinal: isFinal,
                    source: direction.source,
                    target: direction.target,
                    metadata: metadata
                )
                if let updatedLine {
                    requestTranslationForAppleRecognition(
                        for: updatedLine,
                        source: direction.source,
                        target: direction.target,
                        metadata: metadata
                    )
                    finalizeAppleSpeechSegmentIfNeeded(lineID: updatedLine.id, metadata: metadata)
                }
            } else {
                scheduleCaptionPresentation(
                    lineID: existingLine.id,
                    sourceText: updatedSourceText,
                    isFinal: isFinal,
                    source: direction.source,
                    target: direction.target,
                    metadata: metadata
                )
            }
        } else {
            clearPendingCaptionPresentation()
            let line = CaptionLine(
                sourceText: updatedSourceText,
                translatedText: AppText.translating,
                createdAt: Date(),
                isFinal: isFinal,
                revision: 1,
                usesLongSessionDisplay: usesLongSessionMode
            )
            currentLineID = line.id
            sourceLanguageByLineID[line.id] = direction.source
            updateAppleSpeechIdentity(lineID: line.id, metadata: metadata)
            lines.append(line)
            lastCaptionPresentationUpdateAt = Date()
            stageTranscriptForSave(line.sourceText)
            requestTranslationForAppleRecognition(
                for: line,
                source: direction.source,
                target: direction.target,
                metadata: metadata
            )
            finalizeAppleSpeechSegmentIfNeeded(lineID: line.id, metadata: metadata)
        }
    }

    private func enqueueRecognizedCaption(
        sourceText: String,
        recognizedLanguage: LanguageOption,
        confidence: Double,
        metadata: AppleSpeechRecognitionMetadata? = nil
    ) {
        let isFinal = metadata?.isFinal ?? false
        if isFinal {
            flushPendingRecognizedCaption()
        }

        if !isLargeTranscriptRecognitionCoalescingActive {
            let currentSourceLength = lines.last?.sourceText.utf16.count ?? 0
            isLargeTranscriptRecognitionCoalescingActive = usesLongSessionMode
                || currentSourceLength >= Self.largeTranscriptPresentationCharacterLimit
                || sourceText.utf16.count >= Self.largeTranscriptPresentationCharacterLimit
        }

        guard isLargeTranscriptRecognitionCoalescingActive, !isFinal else {
            lastRecognizedCaptionDeliveryAt = Date()
            appendCaption(
                sourceText: sourceText,
                recognizedLanguage: recognizedLanguage,
                confidence: confidence,
                isFinal: isFinal,
                metadata: metadata
            )
            return
        }

        pendingRecognizedCaption = PendingRecognizedCaption(
            sourceText: sourceText,
            recognizedLanguage: recognizedLanguage,
            confidence: confidence,
            metadata: metadata
        )
        guard recognizedCaptionDeliveryTask == nil else { return }

        let elapsed = Date().timeIntervalSince(lastRecognizedCaptionDeliveryAt)
        let deliveryInterval = isUsingLocalTranslation ? 0.06 : Self.largeTranscriptRecognitionDeliveryInterval
        let delay = max(0, deliveryInterval - elapsed)
        guard delay > 0 else {
            flushPendingRecognizedCaption()
            return
        }

#if DEBUG
        if usesManualCaptionDeliveryForTesting { return }
#endif
        recognizedCaptionDeliveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delay * 1_000)))
            guard !Task.isCancelled else { return }
            self?.flushPendingRecognizedCaption()
        }
    }

    private func flushPendingRecognizedCaption() {
        recognizedCaptionDeliveryTask?.cancel()
        recognizedCaptionDeliveryTask = nil
        guard let pendingRecognizedCaption else { return }

        self.pendingRecognizedCaption = nil
        lastRecognizedCaptionDeliveryAt = Date()
        appendCaption(
            sourceText: pendingRecognizedCaption.sourceText,
            recognizedLanguage: pendingRecognizedCaption.recognizedLanguage,
            confidence: pendingRecognizedCaption.confidence,
            isFinal: pendingRecognizedCaption.metadata?.isFinal ?? false,
            metadata: pendingRecognizedCaption.metadata
        )
    }

    private var currentAutoDetectedSourceLanguage: LanguageOption? {
        if let currentPartialLanguage {
            return currentPartialLanguage
        }

        if let currentLineID,
           let lineLanguage = sourceLanguageByLineID[currentLineID] {
            return lineLanguage
        }

        return lines.last.flatMap { sourceLanguageByLineID[$0.id] }
    }

    private func shouldRequestAutoDetectionLanguageChange(
        recognizedLanguage: LanguageOption,
        confidence: Double,
        hadLongSilence: Bool
    ) -> Bool {
        AutoDetectionLanguageChangePolicy.shouldRequestConfirmation(
            isAutoDetectionEnabled: isUsingAppleSourceAutoDetection,
            activeLanguage: currentAutoDetectedSourceLanguage,
            detectedLanguage: recognizedLanguage,
            confidence: confidence,
            hadLongSilence: hadLongSilence,
            hasVisibleTranscript: !visibleTranscript().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            minimumSwitchConfidence: Self.appleAutoDetectionLanguageSwitchMinimumConfidence
        )
    }

    private func pauseForAutoDetectionLanguageChange(
        detectedLanguage: LanguageOption,
        sourceText: String,
        confidence: Double
    ) {
        guard pendingAutoDetectionLanguageChange == nil,
              let currentLanguage = currentAutoDetectedSourceLanguage
        else {
            return
        }

        flushPendingCaptionPresentation()
        transcriptCleanupTask?.cancel()
        transcriptCleanupTask = nil
        commitCurrentPartial()
        organizeCurrentTranscript(sourceTextOverride: visibleTranscript())
        pendingAutoDetectionLanguageChange = AutoDetectionLanguageChangeConfirmation(
            currentLanguage: currentLanguage,
            detectedLanguage: detectedLanguage,
            targetLanguage: targetLanguage,
            sourceText: sourceText,
            confidence: confidence
        )
        setCaptionersPaused(true)
        stopSpeaking()
        isPaused = true
        statusMessage = AppText.autoDetectionLanguageChangePaused(
            current: currentLanguage.localizedTitle,
            detected: detectedLanguage.localizedTitle
        )
    }

    private func shouldPresentCaptionUpdate(sourceText: String, isFinal: Bool) -> Bool {
        if isUsingLocalTranslation { return true }
        let sourceLength = sourceText.utf16.count
        guard sourceLength >= Self.largeTranscriptPresentationCharacterLimit else { return true }

        let elapsed = Date().timeIntervalSince(lastCaptionPresentationUpdateAt)
        let interval = isFinal
            ? Self.largeTranscriptPresentationInterval / 2
            : Self.largeTranscriptPresentationInterval
        return elapsed >= interval
    }

    private func shouldAcceptRecognizedLanguage(
        recognizedLanguage: LanguageOption,
        confidence: Double,
        hadLongSilence: Bool
    ) -> Bool {
        guard isUsingAppleSourceAutoDetection else { return true }
        guard confidence >= Self.appleAutoDetectionMinimumConfidence else { return false }
        if currentPartialLanguage == nil,
           let appleAutoDetectionPreferredLanguage,
           appleAutoDetectionPreferredLanguage != recognizedLanguage {
            return confidence >= Self.appleAutoDetectionLanguageSwitchMinimumConfidence
        }
        guard let currentPartialLanguage else { return true }
        guard currentPartialLanguage != recognizedLanguage else { return true }

        return false
    }

    private func scheduleCaptionPresentation(
        lineID: UUID,
        sourceText: String,
        isFinal: Bool,
        source: LanguageOption,
        target: LanguageOption,
        metadata: AppleSpeechRecognitionMetadata?
    ) {
        pendingCaptionPresentation = PendingCaptionPresentation(
            lineID: lineID,
            sourceText: sourceText,
            isFinal: isFinal,
            source: source,
            target: target,
            metadata: metadata
        )
        captionPresentationTask?.cancel()

        let elapsed = Date().timeIntervalSince(lastCaptionPresentationUpdateAt)
        let delay = max(0, Self.largeTranscriptPresentationInterval - elapsed)
#if DEBUG
        if usesManualCaptionDeliveryForTesting { return }
#endif
        captionPresentationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(delay * 1_000)))
            guard !Task.isCancelled else { return }
            flushPendingCaptionPresentation()
        }
    }

    private func flushPendingCaptionPresentation() {
        guard let pendingCaptionPresentation else { return }

        self.pendingCaptionPresentation = nil
        captionPresentationTask?.cancel()
        captionPresentationTask = nil
        let line = presentCaptionLineUpdate(
            lineID: pendingCaptionPresentation.lineID,
            sourceText: pendingCaptionPresentation.sourceText,
            isFinal: pendingCaptionPresentation.isFinal,
            source: pendingCaptionPresentation.source,
            target: pendingCaptionPresentation.target,
            metadata: pendingCaptionPresentation.metadata
        )
        if let line {
            requestTranslationForAppleRecognition(
                for: line,
                source: pendingCaptionPresentation.source,
                target: pendingCaptionPresentation.target,
                metadata: pendingCaptionPresentation.metadata
            )
            finalizeAppleSpeechSegmentIfNeeded(
                lineID: line.id,
                metadata: pendingCaptionPresentation.metadata
            )
        }
    }

    private func clearPendingCaptionPresentation() {
        pendingCaptionPresentation = nil
        captionPresentationTask?.cancel()
        captionPresentationTask = nil
    }

    @discardableResult
    private func presentCaptionLineUpdate(
        lineID: UUID,
        sourceText: String,
        isFinal: Bool,
        source: LanguageOption,
        target: LanguageOption,
        metadata: AppleSpeechRecognitionMetadata? = nil
    ) -> CaptionLine? {
        if PipelineDiagnostics.isEnabled {
            PipelineDiagnostics.record("caption.present", id: lineID.uuidString, values: ["characters": Double(sourceText.count)])
        }
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else { return nil }

        let existingLine = lines[index]
        guard sourceText != existingLine.sourceText || isFinal != existingLine.isFinal || metadata != nil else {
            updateAppleSpeechIdentity(lineID: existingLine.id, metadata: metadata)
            return existingLine
        }

        let line = CaptionLine(
            id: existingLine.id,
            sourceText: sourceText,
            translatedText: existingLine.translatedText,
            translatedSourceText: existingLine.translatedSourceText,
            createdAt: existingLine.createdAt,
            isFinal: isFinal,
            revision: existingLine.revision + 1,
            usesLongSessionDisplay: usesLongSessionMode
        )
        lines[index] = line
        updateAppleSpeechIdentity(lineID: line.id, metadata: metadata)
        lastCaptionPresentationUpdateAt = Date()
        stageTranscriptForSave(line.sourceText)
        return line
    }

    private func accumulatedTranscript(
        incoming: String,
        hadLongSilence: Bool,
        isFinal: Bool,
        language: LanguageOption
    ) -> String {
        let trimmedIncoming = incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedIncoming.isEmpty else { return visibleTranscript() }

        if hadLongSilence, !currentPartialText.isEmpty {
            commitCurrentPartial(rolloverContext: .longSilence)
            pendingParagraphBreakBeforePartial = !committedSourceText.isEmpty
            pendingFloatingParagraphBreakBeforePartial = !floatingCommittedSourceText.isEmpty
        }

        let incomingPartial = uncommittedIncomingText(
            from: trimmedIncoming,
            allowsCommittedRevision: !hadLongSilence,
            allowsCommittedReplay: !hadLongSilence,
            language: language
        )
        guard !incomingPartial.isEmpty else { return visibleTranscript() }

        if currentPartialText.isEmpty {
            currentPartialText = incomingPartial
            currentPartialLanguage = language
            setFloatingCurrentPartialText(incomingPartial)
            return visibleTranscript()
        }

        if currentPartialLanguage != language {
            commitCurrentPartial(rolloverContext: .sentenceBoundary)
            pendingParagraphBreakBeforePartial = hadLongSilence && !committedSourceText.isEmpty
            pendingFloatingParagraphBreakBeforePartial = hadLongSilence && !floatingCommittedSourceText.isEmpty
            currentPartialText = incomingPartial
            currentPartialLanguage = language
            setFloatingCurrentPartialText(currentPartialText)
            return visibleTranscript()
        }

        if isRevisionOfCurrentPartial(incomingPartial) {
            currentPartialText = preferredPartialText(current: currentPartialText, incoming: incomingPartial)
            setFloatingCurrentPartialText(currentPartialText)
            return visibleTranscript()
        }

        if !hadLongSilence,
           !isFinal,
           isVolatileFragmentSuperseded(by: incomingPartial) {
            currentPartialText = incomingPartial
            setFloatingCurrentPartialText(currentPartialText)
            return visibleTranscript()
        }

        commitCurrentPartial(rolloverContext: .sentenceBoundary)
        pendingParagraphBreakBeforePartial = hadLongSilence && !committedSourceText.isEmpty
        pendingFloatingParagraphBreakBeforePartial = hadLongSilence && !floatingCommittedSourceText.isEmpty
        currentPartialText = uncommittedIncomingText(
            from: trimmedIncoming,
            allowsCommittedRevision: true,
            allowsCommittedReplay: true,
            language: language
        )
        currentPartialLanguage = language
        setFloatingCurrentPartialText(currentPartialText)
        return visibleTranscript()
    }

    private func uncommittedIncomingText(
        from incoming: String,
        allowsCommittedRevision: Bool,
        allowsCommittedReplay: Bool,
        language: LanguageOption
    ) -> String {
        if allowsCommittedReplay,
           let replayTail = incomingTailAfterRecentCommittedReplay(incoming, language: language) {
            syncFloatingCommittedSourceTextToCommittedSourceText()
            return replayTail
        }

        if allowsCommittedReplay,
           TranscriptTextProcessor.committedTranscriptAlreadyMatches(
               incoming,
               in: replayComparisonCommittedText()
           ) {
            return ""
        }

        if allowsCommittedRevision,
           replaceCommittedUnitsIfRevision(with: incoming, language: language, allowsBackfill: true) {
            syncFloatingCommittedSourceTextToCommittedSourceText()
            return ""
        }

        if let tail = incomingTailAfterCommittedText(
            incoming,
            allowsCommittedReplay: allowsCommittedReplay
        ) {
            return tail
        }

        return incoming
    }

    private func incomingTailAfterRecentCommittedReplay(_ incoming: String, language: LanguageOption) -> String? {
        guard let replay = TranscriptTextProcessor.incomingTailAfterRecentCommittedReplay(
            incoming,
            committedText: replayComparisonCommittedText(),
            languageID: language.id
        ) else {
            return nil
        }

        applyReplayComparisonCommittedText(replay.committedText, language: language)
        return replay.tailText
    }

    private func incomingTailAfterCommittedText(
        _ incoming: String,
        allowsCommittedReplay: Bool
    ) -> String? {
        TranscriptTextProcessor.incomingTailAfterCommittedText(
            incoming,
            committedText: replayComparisonCommittedText(),
            allowsCommittedReplay: allowsCommittedReplay
        )
    }

    private func isRevisionOfCurrentPartial(_ incomingPartial: String) -> Bool {
        TranscriptTextProcessor.isRevisionOfCurrentPartial(
            current: currentPartialText,
            incoming: incomingPartial
        )
    }

    private func preferredPartialText(current: String, incoming: String) -> String {
        TranscriptTextProcessor.preferredPartialText(current: current, incoming: incoming)
    }

    private func isVolatileFragmentSuperseded(by incomingPartial: String) -> Bool {
        TranscriptTextProcessor.isVolatileFragmentSuperseded(
            current: currentPartialText,
            incoming: incomingPartial
        )
    }

    private func isWholeTextPrefix(_ prefix: String, of text: String) -> Bool {
        TranscriptTextProcessor.isWholeTextPrefix(prefix, of: text)
    }

    private func commitCurrentPartial(rolloverContext: CaptionRolloverContext? = nil) {
        let language = currentPartialLanguage ?? sourceLanguage
        let partial = isUsingOpenAIRealtime
            ? currentPartialText.trimmingCharacters(in: .whitespacesAndNewlines)
            : organizeTranscript(currentPartialText, language: language)
        guard !partial.isEmpty else { return }

        var didAppendCommittedPartial = false
        var didReplaceCommittedPartial = false
        if committedSourceText.isEmpty {
            committedSourceText = partial
            didAppendCommittedPartial = true
        } else if replaceCommittedUnitsIfRevision(with: partial, language: language, allowsBackfill: false) {
            // The speech recognizer can resend the last phrase with better wording after
            // cleanup. Treat that as a replacement, not a new line.
            didReplaceCommittedPartial = true
        } else if shouldAppendCommittedPartial(partial) {
            let separator = pendingParagraphBreakBeforePartial ? "\n\n" : "\n"
            committedSourceText += separator + partial
            didAppendCommittedPartial = true
        }
        pendingParagraphBreakBeforePartial = false
        currentPartialText = ""
        currentPartialLanguage = nil

        if didAppendCommittedPartial {
            commitFloatingCurrentPartial()
        } else if didReplaceCommittedPartial {
            syncFloatingCommittedSourceTextToCommittedSourceText(keepsCurrentPartial: false)
        } else {
            discardFloatingCurrentPartial()
        }

        dropAppleRolloverReplayGuardIfNeeded()
        guard let rolloverContext, usesAppleCaptionRollover else { return }
        let units = transcriptUnits(from: committedSourceText)
        let characterLimit = rolloverContext == .longSilence
            ? Self.appleCaptionRolloverSilenceCharacterLimit
            : Self.appleCaptionRolloverCharacterLimit
        guard units.count >= Self.appleCaptionRolloverMinimumUnits,
              committedSourceText.utf16.count >= characterLimit
        else {
            return
        }
        rolloverAppleCaptionLine()
    }

    private func rolloverAppleCaptionLine() {
        appleRolloverReplayGuard = nil
        defer {
            committedSourceText = ""
            pendingParagraphBreakBeforePartial = false
            currentLineID = nil
            floatingCommittedSourceText = ""
            pendingFloatingParagraphBreakBeforePartial = false
        }

        guard let currentLineID,
              let index = lines.firstIndex(where: { $0.id == currentLineID })
        else {
            return
        }

        let existingLine = lines[index]
        let language = sourceLanguageByLineID[currentLineID] ?? sourceLanguage
        let finalizedSourceText = organizeTranscript(
            committedSourceText,
            language: language,
            appliesLint: isTranscriptLintEnabled
        )
        let finalizedLine = CaptionLine(
            id: existingLine.id,
            sourceText: finalizedSourceText,
            translatedText: existingLine.translatedText,
            translatedSourceText: existingLine.translatedSourceText,
            createdAt: existingLine.createdAt,
            isFinal: true,
            revision: existingLine.revision + 1,
            speakerLabel: existingLine.speakerLabel,
            usesLongSessionDisplay: usesLongSessionMode
        )
        lines[index] = finalizedLine
        stageTranscriptForSave(finalizedSourceText)

        if finalizedLine.translatedSourceText != finalizedLine.sourceText {
            pendingTranslationSourceText = ""
            requestTranslation(
                for: finalizedLine,
                source: language,
                target: targetLanguage,
                preservesOrdering: true
            )
        }

        appleRolloverReplayGuard = (
            lineID: finalizedLine.id,
            units: normalizedReplayGuardUnits(
                Array(transcriptUnits(from: finalizedSourceText).suffix(Self.appleRolloverReplayGuardUnitCount))
            )
        )
    }

    private func floatingIdentity(for lineID: UUID?) -> FloatingCaptionIdentity? {
        guard let lineID else { return nil }
        return appleSpeechSegmentIDByLineID[lineID].map(FloatingCaptionIdentity.appleSegment) ?? .line(lineID)
    }

    private func resetFloatingCaptionHistory(seedsCurrent: Bool = true) {
        floatingHistoryExpiryTask?.cancel()
        floatingHistoryExpiryTask = nil
        floatingHistoryScheduledExpiry = nil
        floatingCaptionHistory = FloatingCaptionHistory()
        guard seedsCurrent, isFloatingCaptionPresentationActive, !isPreviewingFloatingCaptions else { return }
        let now = Date()
        floatingCaptionHistory.presentSource(floatingPresentedSourceText, identity: floatingPresentedSourceIdentity, keepsHistory: false, now: now)
        floatingCaptionHistory.presentTranslation(floatingDisplayTranslationText, identity: floatingDisplayTranslationIdentity, keepsHistory: false, now: now)
    }

    private func recordFloatingSourceHistory() {
        guard isFloatingCaptionPresentationActive, !isPreviewingFloatingCaptions else { return }
        floatingCaptionHistory.presentSource(
            floatingPresentedSourceText, identity: floatingPresentedSourceIdentity,
            keepsHistory: floatingCaptionDisplayMode != .translation, now: Date()
        )
        scheduleFloatingHistoryExpiryIfNeeded()
    }

    private func recordFloatingTranslationHistory() {
        guard isFloatingCaptionPresentationActive, !isPreviewingFloatingCaptions else { return }
        floatingCaptionHistory.presentTranslation(
            floatingDisplayTranslationText, identity: floatingDisplayTranslationIdentity,
            keepsHistory: floatingCaptionDisplayMode != .original, now: Date()
        )
        scheduleFloatingHistoryExpiryIfNeeded()
    }

    private func scheduleFloatingHistoryExpiryIfNeeded() {
        let deadline = floatingCaptionHistory.nextExpiry
        guard deadline != floatingHistoryScheduledExpiry else { return }
        floatingHistoryExpiryTask?.cancel()
        floatingHistoryExpiryTask = nil
        floatingHistoryScheduledExpiry = deadline
        guard isFloatingCaptionPresentationActive, !isPreviewingFloatingCaptions, let deadline else { return }
#if DEBUG
        floatingHistoryExpirySchedulesForTesting += 1
#endif
        // 발화 교체로 만료 시점이 바뀔 때만 예약한다. partial 갱신은 이 작업을 재생성하지 않는다.
        floatingHistoryExpiryTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
            catch { return }
            self?.completeFloatingHistoryExpiry(scheduledFor: deadline, now: Date())
        }
    }

    private func completeFloatingHistoryExpiry(scheduledFor deadline: Date, now: Date) {
        // sleep 성공 뒤 MainActor 실행을 기다리는 동안 취소되거나 다른 예약으로 바뀔 수 있다.
        guard !Task.isCancelled, isFloatingCaptionPresentationActive, !isPreviewingFloatingCaptions,
              floatingHistoryScheduledExpiry == deadline else { return }
        floatingHistoryExpiryTask = nil
        floatingHistoryScheduledExpiry = nil
        floatingCaptionHistory.expire(at: now)
        scheduleFloatingHistoryExpiryIfNeeded()
    }

    private func commitFloatingCurrentPartial() {
        guard isFloatingCaptionPresentationActive else { return }
        let partial = floatingCurrentPartialText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !partial.isEmpty else { return }

        if floatingCommittedSourceText.isEmpty {
            floatingCommittedSourceText = partial
        } else if shouldAppendCommittedPartial(
            partial,
            to: floatingCommittedSourceText,
            pendingParagraphBreak: pendingFloatingParagraphBreakBeforePartial
        ) {
            let separator = pendingFloatingParagraphBreakBeforePartial ? "\n\n" : "\n"
            floatingCommittedSourceText += separator + partial
        }
        pendingFloatingParagraphBreakBeforePartial = false
        floatingCurrentPartialText = ""
        refreshFloatingCaptionPresentation()
    }

    private func setFloatingCurrentPartialText(_ text: String) {
        guard isFloatingCaptionPresentationActive else { return }
        floatingCurrentPartialText = text
        refreshFloatingCaptionPresentation()
    }

    private func syncFloatingCommittedSourceTextToCommittedSourceText(keepsCurrentPartial: Bool = true) {
        guard isFloatingCaptionPresentationActive else { return }
        floatingCommittedSourceText = committedSourceText
        if !keepsCurrentPartial {
            floatingCurrentPartialText = ""
            pendingFloatingParagraphBreakBeforePartial = false
        }
        refreshFloatingCaptionPresentation()
    }

    private func discardFloatingCurrentPartial() {
        guard isFloatingCaptionPresentationActive else { return }
        floatingCurrentPartialText = ""
        pendingFloatingParagraphBreakBeforePartial = false
        refreshFloatingCaptionPresentation()
    }

    private func rehydrateFloatingCaptionDisplayFromCurrentLine() {
        guard isFloatingCaptionPresentationActive else { return }
        defer { resetFloatingCaptionHistory() }
#if DEBUG
        floatingPresentationWorkCountForTesting += 1
#endif
        guard let line = lines.last else {
            floatingPresentedSourceIdentity = nil
            floatingDisplayTranslationIdentity = nil
            floatingCommittedSourceText = ""
            floatingCurrentPartialText = ""
            pendingFloatingParagraphBreakBeforePartial = false
            floatingPresentedSourceText = ""
            floatingQueuedSourceText = ""
            floatingPresentedAt = Date.distantPast
            floatingPresentedUnreadLength = 0
            floatingDisplayTranslationText = ""
            floatingDisplayTranslationSourceText = ""
            floatingQueuedTranslationText = ""
            floatingQueuedTranslationSourceText = ""
            floatingTranslationPresentedAt = Date.distantPast
            floatingTranslationUnreadLength = 0
            return
        }

        // 진행 중인 원문은 정본의 committed/partial 경계를 복원해 재오픈 뒤 같은 문장을 겹쳐 붙이지 않는다.
        floatingCommittedSourceText = currentLineID == line.id ? committedSourceText : ""
        floatingCurrentPartialText = currentLineID == line.id ? currentPartialText : ""
        pendingFloatingParagraphBreakBeforePartial = currentLineID == line.id && pendingParagraphBreakBeforePartial
        floatingPresentedSourceText = isUsingOpenAIRealtime
            ? realtimeFloatingCaptionText(from: line.sourceText)
            : line.sourceText
        floatingPresentedSourceIdentity = floatingIdentity(for: line.id)
        floatingQueuedSourceText = ""
        floatingPresentedAt = Date()
        floatingPresentedUnreadLength = normalizedTranscriptForComparison(floatingPresentedSourceText).count

        let translatedText = line.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        // 재오픈은 현재 정본 원문의 번역만 복원한다. 교정 전 번역에 새 hold 수명을 주지 않는다.
        if translatedText.isEmpty || translatedText == AppText.translating
            || line.translatedSourceText != line.sourceText {
            floatingDisplayTranslationText = ""
            floatingDisplayTranslationSourceText = ""
            floatingDisplayTranslationIdentity = nil
        } else {
            floatingDisplayTranslationText = isUsingOpenAIRealtime
                ? realtimeFloatingCaptionText(from: translatedText)
                : translatedText
            floatingDisplayTranslationSourceText = isUsingOpenAIRealtime
                ? realtimeFloatingCaptionText(from: line.translatedSourceText)
                : line.translatedSourceText
            floatingDisplayTranslationIdentity = floatingIdentity(for: line.id)
        }
        floatingQueuedTranslationText = ""
        floatingQueuedTranslationSourceText = ""
        floatingQueuedSourceIdentity = nil
        floatingQueuedTranslationIdentity = nil
        floatingTranslationPresentedAt = Date()
        floatingTranslationUnreadLength = normalizedTranscriptForComparison(floatingDisplayTranslationText).count
        if isFloatingTranslationDisplayStale {
            scheduleFloatingTranslationHoldExpiry()
        }
    }

    private func refreshFloatingCaptionPresentation() {
        guard isFloatingCaptionPresentationActive else { return }
#if DEBUG
        floatingPresentationWorkCountForTesting += 1
#endif
        let candidate = floatingVisibleSourceTranscript()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        let identity = floatingRecognitionIdentity ?? floatingIdentity(for: currentLineID)

        if floatingPresentedSourceText.isEmpty {
            presentFloatingSourceText(candidate, identity: identity)
            return
        }

        let normalizedCandidate = normalizedTranscriptForComparison(candidate)
        let normalizedPresented = normalizedTranscriptForComparison(floatingPresentedSourceText)
        guard normalizedCandidate != normalizedPresented || identity != floatingPresentedSourceIdentity else { return }

        if isWholeTextPrefix(normalizedPresented, of: normalizedCandidate) {
            // Extensions keep the already-read text in place, so they can render
            // immediately. Keeping the dwell clock running prevents a stream of
            // extensions from postponing queued replacements forever.
            presentFloatingSourceText(candidate, resetsDwell: false, identity: identity)
            return
        }

        let now = Date()
        if canUpdateFloatingPresentationImmediately(now: now)
            || canAdvanceFloatingPresentation(now: now) {
            presentFloatingSourceText(candidate, identity: identity)
            return
        }

        floatingQueuedSourceText = candidate
        floatingQueuedSourceIdentity = identity
        scheduleFloatingPresentationAdvance()
    }

    private var floatingStabilityProfile: FloatingCaptionStabilityProfile {
        floatingCaptionStability.profile
    }

    private func canUpdateFloatingPresentationImmediately(now: Date) -> Bool {
        now.timeIntervalSince(floatingPresentedAt) <= floatingStabilityProfile.earlyRevisionWindow
    }

    private func canAdvanceFloatingPresentation(now: Date = Date()) -> Bool {
        guard !floatingPresentedSourceText.isEmpty else { return true }
        return now.timeIntervalSince(floatingPresentedAt) >= floatingCaptionDwellDuration()
    }

    private func floatingCaptionDwellDuration() -> TimeInterval {
        floatingStabilityProfile.dwell(forUnreadLength: floatingPresentedUnreadLength)
    }

    private func canAdvanceFloatingTranslation(now: Date = Date()) -> Bool {
        guard !floatingDisplayTranslationText.isEmpty else { return true }
        return now.timeIntervalSince(floatingTranslationPresentedAt) >= floatingTranslationDwellDuration()
    }

    private func floatingTranslationDwellDuration() -> TimeInterval {
        floatingStabilityProfile.dwell(forUnreadLength: floatingTranslationUnreadLength)
    }

    /// The displayed translation belongs to a source that has since been replaced.
    private var isFloatingTranslationDisplayStale: Bool {
        guard !floatingDisplayTranslationText.isEmpty,
              !floatingDisplayTranslationSourceText.isEmpty
        else {
            return false
        }
        if let translated = floatingDisplayTranslationIdentity, let source = floatingPresentedSourceIdentity,
           translated != source { return true }
        return !translationSource(floatingDisplayTranslationSourceText, matches: floatingPresentedSourceText)
    }

    func presentFloatingSourceText(_ text: String, resetsDwell: Bool = true, identity: FloatingCaptionIdentity? = nil) {
        guard isFloatingCaptionPresentationActive else { return }
#if DEBUG
        floatingPresentationWorkCountForTesting += 1
#endif
        if PipelineDiagnostics.isEnabled {
            PipelineDiagnostics.record("floating.source", values: ["characters": Double(text.count)])
        }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let normalizedText = normalizedTranscriptForComparison(text)
        let normalizedPresented = normalizedTranscriptForComparison(floatingPresentedSourceText)
        let unreadLength = max(0, normalizedText.count - commonPrefixLength(normalizedPresented, normalizedText))
        floatingPresentedSourceText = text
        floatingPresentedSourceIdentity = identity
        floatingQueuedSourceText = ""
        floatingQueuedSourceIdentity = nil
        recordFloatingSourceHistory()
        if resetsDwell {
            floatingPresentedAt = Date()
            floatingPresentedUnreadLength = unreadLength
        } else {
            floatingPresentedUnreadLength += unreadLength
        }
        promoteQueuedFloatingTranslationIfPossible()
        if isFloatingTranslationDisplayStale {
            scheduleFloatingTranslationHoldExpiry()
        }
    }

    private func scheduleFloatingPresentationAdvance() {
        guard isFloatingCaptionPresentationActive else { return }
        floatingPresentationTask?.cancel()

        let now = Date()
        var remaining = TimeInterval.greatestFiniteMagnitude
        if !floatingQueuedSourceText.isEmpty {
            remaining = min(remaining, floatingCaptionDwellDuration() - now.timeIntervalSince(floatingPresentedAt))
        }
        if !floatingQueuedTranslationText.isEmpty {
            remaining = min(
                remaining,
                floatingTranslationDwellDuration() - now.timeIntervalSince(floatingTranslationPresentedAt)
            )
        }
        if remaining == .greatestFiniteMagnitude {
            remaining = 0.05
        }
        let delayMilliseconds = max(50, Int(max(0.05, remaining) * 1_000))
        floatingPresentationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, isFloatingCaptionPresentationActive else { return }
            promoteQueuedFloatingPresentationIfReady()
        }
    }

    private func promoteQueuedFloatingPresentationIfReady() {
        guard isFloatingCaptionPresentationActive else { return }
        if !floatingQueuedSourceText.isEmpty, canAdvanceFloatingPresentation() {
            presentFloatingSourceText(floatingQueuedSourceText, identity: floatingQueuedSourceIdentity)
        }
        if !floatingQueuedTranslationText.isEmpty {
            promoteQueuedFloatingTranslationIfPossible()
        }

        if !floatingQueuedSourceText.isEmpty || !floatingQueuedTranslationText.isEmpty {
            scheduleFloatingPresentationAdvance()
        } else {
            floatingPresentationTask = nil
        }
    }

    private func scheduleFloatingTranslationHoldExpiry() {
        guard isFloatingCaptionPresentationActive, floatingTranslationHoldTask == nil else { return }

        let timeout = floatingStabilityProfile.translationHoldTimeout
        // MainActor 작업 시작 지연이 자막 유지 시간을 늘리지 않도록 요청 시점에 고정한다.
        let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
        floatingTranslationHoldTask = Task { @MainActor in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, isFloatingCaptionPresentationActive else { return }
            floatingTranslationHoldTask = nil
            guard isFloatingTranslationDisplayStale else { return }
            floatingDisplayTranslationText = ""
            floatingDisplayTranslationSourceText = ""
            floatingDisplayTranslationIdentity = nil
            recordFloatingTranslationHistory()
        }
    }

    private func replaceCommittedUnitsIfRevision(
        with text: String,
        language: LanguageOption,
        allowsBackfill: Bool
    ) -> Bool {
        guard let updatedText = TranscriptTextProcessor.committedTextByReplacingRevision(
            with: text,
            committedText: replayComparisonCommittedText(),
            languageID: language.id,
            allowsBackfill: allowsBackfill
        ) else {
            return false
        }

        applyReplayComparisonCommittedText(updatedText, language: language)
        return true
    }

    private func replayComparisonCommittedText() -> String {
        guard let appleRolloverReplayGuard else {
            return committedSourceText
        }

        return transcriptText(
            from: appleRolloverReplayGuard.units + transcriptUnits(from: committedSourceText)
        )
    }

    private func applyReplayComparisonCommittedText(_ text: String, language: LanguageOption) {
        guard let replayGuard = appleRolloverReplayGuard else {
            committedSourceText = text
            return
        }

        let units = transcriptUnits(from: text)
        let guardUnitCount = min(replayGuard.units.count, units.count)
        let updatedGuardUnits = normalizedReplayGuardUnits(Array(units.prefix(guardUnitCount)))
        let remainingUnits = Array(units.dropFirst(guardUnitCount))
        committedSourceText = transcriptText(from: remainingUnits)

        if updatedGuardUnits != replayGuard.units,
           let index = lines.firstIndex(where: { $0.id == replayGuard.lineID }) {
            let line = lines[index]
            var lineUnits = transcriptUnits(from: line.sourceText)
            let replacedUnitCount = min(replayGuard.units.count, lineUnits.count)
            let suffixStartIndex = lineUnits.count - replacedUnitCount
            let originalSeparator = lineUnits[suffixStartIndex].separatorBefore
            lineUnits.removeLast(replacedUnitCount)

            var replacementUnits = updatedGuardUnits
            if !replacementUnits.isEmpty {
                replacementUnits[0].separatorBefore = lineUnits.isEmpty ? "" : originalSeparator
            }
            lineUnits.append(contentsOf: replacementUnits)
            let updatedSourceText = transcriptText(from: lineUnits)

            if updatedSourceText != line.sourceText {
                let updatedLine = CaptionLine(
                    id: line.id,
                    sourceText: updatedSourceText,
                    translatedText: line.translatedText,
                    translatedSourceText: line.translatedSourceText,
                    createdAt: line.createdAt,
                    isFinal: true,
                    revision: line.revision + 1,
                    speakerLabel: line.speakerLabel,
                    usesLongSessionDisplay: usesLongSessionMode
                )
                lines[index] = updatedLine
                stageTranscriptForSave(updatedSourceText)
                pendingTranslationSourceText = ""
                requestTranslation(
                    for: updatedLine,
                    source: sourceLanguageByLineID[line.id] ?? language,
                    target: targetLanguage,
                    preservesOrdering: true
                )
            }
        }

        appleRolloverReplayGuard = (
            lineID: replayGuard.lineID,
            units: updatedGuardUnits
        )
        dropAppleRolloverReplayGuardIfNeeded()
    }

    private func normalizedReplayGuardUnits(_ units: [TranscriptUnit]) -> [TranscriptUnit] {
        guard !units.isEmpty else { return units }

        var normalizedUnits = units
        normalizedUnits[0].separatorBefore = ""
        return normalizedUnits
    }

    private func dropAppleRolloverReplayGuardIfNeeded() {
        guard transcriptUnits(from: committedSourceText).count >= 4 else { return }
        appleRolloverReplayGuard = nil
    }

    private func shouldAppendCommittedPartial(_ partial: String) -> Bool {
        shouldAppendCommittedPartial(
            partial,
            to: committedSourceText,
            pendingParagraphBreak: pendingParagraphBreakBeforePartial
        )
    }

    private func shouldAppendCommittedPartial(
        _ partial: String,
        to committedText: String,
        pendingParagraphBreak: Bool
    ) -> Bool {
        TranscriptTextProcessor.shouldAppendCommittedPartial(
            partial,
            to: committedText,
            pendingParagraphBreak: pendingParagraphBreak
        )
    }

    private func transcriptUnits(from text: String) -> [TranscriptUnit] {
        TranscriptTextProcessor.transcriptUnits(from: text)
    }

    private func transcriptText(from units: [TranscriptUnit]) -> String {
        TranscriptTextProcessor.transcriptText(from: units)
    }

    private func realtimeFloatingCaptionText(from text: String) -> String {
        let units = transcriptUnits(from: text)
        guard let latestUnit = units.last else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return latestUnit.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizedTranscriptForComparison(_ text: String) -> String {
        TranscriptTextProcessor.normalizedForComparison(text)
    }

    private func visibleTranscript() -> String {
        let committed = committedSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let partial = currentPartialText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !committed.isEmpty else {
            return partial
        }
        guard !partial.isEmpty else {
            return committed
        }

        let separator = pendingParagraphBreakBeforePartial ? "\n\n" : "\n"
        return committed + separator + partial
    }

    private func floatingVisibleSourceTranscript() -> String {
        let committed = floatingCommittedSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let partial = floatingCurrentPartialText.trimmingCharacters(in: .whitespacesAndNewlines)

        if isUsingOpenAIRealtime {
            if !partial.isEmpty {
                return realtimeFloatingCaptionText(from: partial)
            }
            return realtimeFloatingCaptionText(from: committed)
        }

        guard !committed.isEmpty else {
            return partial
        }
        guard !partial.isEmpty else {
            return committed
        }

        let separator = pendingFloatingParagraphBreakBeforePartial ? "\n\n" : "\n"
        return committed + separator + partial
    }

    private func scheduleTranscriptCleanup() {
        guard isRunning, currentLineID != nil else { return }
        guard !isUsingOpenAIRealtime else { return }
        guard Date().timeIntervalSince(lastRecognitionAt) > 1.5 else { return }

        if let pendingCleanup = transcriptCleanupTask, !pendingCleanup.isCancelled {
            return
        }
        transcriptCleanupTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            transcriptCleanupTask = nil
            organizeCurrentTranscript()
        }
    }

    private func organizeCurrentTranscript(sourceTextOverride: String? = nil) {
        guard !isUsingQwenTranslation, !isUsingOpenAIRealtime else { return }

        if sourceTextOverride == nil {
            flushPendingCaptionPresentation()
        }

        guard isRunning,
              let currentLineID,
              let index = lines.firstIndex(where: { $0.id == currentLineID })
        else {
            return
        }

        let line = lines[index]
        let sourceText = sourceTextOverride ?? line.sourceText
        let sourceLanguage = sourceLanguageByLineID[line.id] ?? self.sourceLanguage
        let keepsProtectedSource = isUsingAppleTextTranslation
            && !appleTranslationOptions.protectedRanges(in: sourceText).isEmpty
        let organizedSourceText = keepsProtectedSource ? sourceText : organizeTranscript(
            sourceText,
            language: sourceLanguage,
            appliesLint: isTranscriptLintEnabled
        )
        let organizedTranslatedText = organizeTranslatedText(line.translatedText)
        let sourceChanged = organizedSourceText != line.sourceText
        let translationChanged = organizedTranslatedText != line.translatedText
        let needsTranslationRefresh = line.translatedSourceText != organizedSourceText

        if !sourceChanged,
           !translationChanged,
           needsTranslationRefresh,
           pendingTranslationSourceText == organizedSourceText {
            return
        }

        guard sourceChanged || translationChanged || needsTranslationRefresh else {
            return
        }

        committedSourceText = organizedSourceText
        currentPartialText = ""
        lines[index] = CaptionLine(
            id: line.id,
            sourceText: organizedSourceText,
            translatedText: organizedTranslatedText,
            translatedSourceText: line.translatedSourceText,
            createdAt: line.createdAt,
            isFinal: line.isFinal,
            revision: line.revision + 1,
            usesLongSessionDisplay: usesLongSessionMode
        )

        // Keep floating captions stable while cleanup rewrites the saved transcript.
        let updatedLine = lines[index]
        sourceLanguageByLineID[updatedLine.id] = sourceLanguage
        stageTranscriptForSave(updatedLine.sourceText)
        if updatedLine.translatedSourceText != updatedLine.sourceText {
            requestTranslation(for: updatedLine, source: sourceLanguage, target: targetLanguage)
        }
    }

    private func organizeTranslatedText(_ text: String) -> String {
        guard text != AppText.translating else { return text }
        return Self.organizedTranslationSegment(
            text,
            language: targetLanguage,
            options: isUsingAppleTextTranslation ? appleTranslationOptions : .init()
        )
    }

    private func organizeTranscript(_ text: String, language: LanguageOption) -> String {
        organizeTranscript(text, language: language, appliesLint: false)
    }

    private func organizeTranscript(
        _ text: String,
        language: LanguageOption,
        appliesLint: Bool
    ) -> String {
        if !appliesLint {
            return TranscriptTextProcessor.organizeTranscript(text, languageID: language.id)
        }

        return paragraphParts(from: text)
            .map {
                let organized = organizeParagraph($0, language: language)
                return lintParagraph(organized, language: language)
            }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    private func organizeParagraph(_ text: String, language: LanguageOption) -> String {
        TranscriptTextProcessor.organizeParagraph(text, languageID: language.id)
    }

    private func lintParagraph(_ text: String, language: LanguageOption) -> String {
        text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { lintLine(String($0), language: language) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private func lintLine(_ text: String, language: LanguageOption) -> String {
        var linted = text
            .replacingOccurrences(of: #"(^|[\s,，])[,，]{1,}(\s*[,，]+)*"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+([,.!?。！？])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"([,.!?])(?=\S)"#, with: "$1 ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        linted = correctUnknownWords(in: linted, language: language)

        if language.id == "en-US" {
            linted = capitalizeSentenceStarts(linted)
        }

        return linted.trimmingCharacters(in: CharacterSet(charactersIn: " ,，"))
    }

    private func correctUnknownWords(in text: String, language: LanguageOption) -> String {
        guard let spellLanguage = spellCheckerLanguage(for: language) else { return text }

        var corrected = text
        var searchLocation = 0

        while searchLocation < (corrected as NSString).length {
            var wordCount = 0
            let misspelledRange = spellChecker.checkSpelling(
                of: corrected,
                startingAt: searchLocation,
                language: spellLanguage,
                wrap: false,
                inSpellDocumentWithTag: spellDocumentTag,
                wordCount: &wordCount
            )
            guard misspelledRange.location != NSNotFound, misspelledRange.length > 0 else { break }

            let textValue = corrected as NSString
            let word = textValue.substring(with: misspelledRange)
            if let replacement = safeSpellingReplacement(
                for: word,
                in: corrected,
                range: misspelledRange,
                language: spellLanguage
            ) {
                corrected = textValue.replacingCharacters(in: misspelledRange, with: replacement)
                searchLocation = misspelledRange.location + (replacement as NSString).length
            } else {
                searchLocation = misspelledRange.location + misspelledRange.length
            }
        }

        return corrected
    }

    private func spellCheckerLanguage(for language: LanguageOption) -> String? {
        let availableLanguages = spellChecker.availableLanguages
        let normalizedID = language.id.replacingOccurrences(of: "-", with: "_")
        if availableLanguages.contains(language.id) {
            return language.id
        }
        if availableLanguages.contains(normalizedID) {
            return normalizedID
        }
        if let baseID = language.id.split(separator: "-").first.map(String.init),
           availableLanguages.contains(baseID) {
            return baseID
        }
        return nil
    }

    private func safeSpellingReplacement(
        for word: String,
        in text: String,
        range: NSRange,
        language: String
    ) -> String? {
        guard shouldCorrectSpelledWord(word, language: language),
              let guesses = spellChecker.guesses(
                  forWordRange: range,
                  in: text,
                  language: language,
                  inSpellDocumentWithTag: spellDocumentTag
              ),
              let replacement = guesses.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              isConservativeReplacement(original: word, replacement: replacement)
        else {
            return nil
        }

        return replacement
    }

    private func shouldCorrectSpelledWord(_ word: String, language: String) -> Bool {
        let trimmed = word.trimmingCharacters(in: .punctuationCharacters)
        guard trimmed.count > 1 else { return false }
        guard trimmed.rangeOfCharacter(from: .decimalDigits) == nil else { return false }
        guard trimmed.range(of: #"[/\\@#_]"#, options: .regularExpression) == nil else { return false }

        if language.hasPrefix("en"),
           let first = trimmed.first,
           first.isUppercase {
            return false
        }

        return true
    }

    private func isConservativeReplacement(original: String, replacement: String) -> Bool {
        guard !replacement.isEmpty, !replacement.contains("\n") else { return false }
        let originalLength = max((original as NSString).length, 1)
        let replacementLength = (replacement as NSString).length
        guard replacementLength <= originalLength + 4 else { return false }
        guard replacementLength * 3 >= originalLength else { return false }
        return true
    }

    private func capitalizeSentenceStarts(_ text: String) -> String {
        var result = ""
        var shouldCapitalize = true

        for character in text {
            if shouldCapitalize, character.isLetter {
                result.append(String(character).uppercased())
                shouldCapitalize = false
                continue
            }

            result.append(character)
            if ".!?".contains(character) {
                shouldCapitalize = true
            } else if !character.isWhitespace {
                shouldCapitalize = false
            }
        }

        return result
    }

    private func paragraphParts(from text: String) -> [String] {
        TranscriptTextProcessor.paragraphParts(from: text)
    }

    private func translateTranscript(
        _ text: String,
        source: LanguageOption,
        target: LanguageOption,
        incrementalIdentity: String? = nil,
        diagnosticID: UUID? = nil,
        punctuation: LocalTranslationService.Progress? = nil,
        progress: @escaping @MainActor @Sendable (String) -> Void = { _ in }
    ) async throws -> String {
#if DEBUG
        if let translationForTesting {
            return try await translationForTesting(TranslationInvocationForTesting(text: text, progress: progress))
        }
        if isUsingAzureMAI, let azureTranslationForTesting {
            return try await azureTranslationForTesting(text)
        }
        if isUsingGrokSTT, let grokTranslationForTesting {
            return try await grokTranslationForTesting(text)
        }
        if isUsingNariSTT, let nariTranslationForTesting {
            return try await nariTranslationForTesting(text)
        }
#endif
        if isUsingLocalTranslation, let identity = incrementalIdentity {
            return try await IncrementalLocalTranslator.shared.translate(text, identity: identity,
                source: source.id, target: target.id, configuration: localTranslation,
                apiKey: localTranslation.readAPIKey(),
                diagnosticID: diagnosticID, punctuation: punctuation, progress: progress)
        }
        let translationOptions = appleTranslationOptions
        let segmentationOptions = isUsingAppleTextTranslation ? translationOptions : AppleTranslationOptions()
        let paragraphSegments = try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return Self.translationSegmentGroups(from: text, options: segmentationOptions)
        }.value

        guard !paragraphSegments.isEmpty else { return "" }

        var translatedParagraphs: [String] = []
        var consecutiveCacheHitCount = 0
        for segments in paragraphSegments {
            var translatedSegments: [String] = []

            for segment in segments {
                try Task.checkCancellation()
                let cacheKey = translationCacheKey(
                    segment: segment, source: source, target: target, options: translationOptions
                )
                if let cachedSegment = translationSegmentCache.value(forKey: cacheKey) {
                    consecutiveCacheHitCount += 1
                    if consecutiveCacheHitCount.isMultiple(of: Self.translationCacheHitYieldInterval) {
                        await Task.yield()
                        try Task.checkCancellation()
                    }
                    translatedSegments.append(cachedSegment)
                    continue
                }
                consecutiveCacheHitCount = 0

                let translatedSegment: String
                if isUsingLocalTranslation {
                    let key = try localTranslation.readAPIKey()
                    let completedParagraphs = translatedParagraphs
                    let completedSegments = translatedSegments
                    translatedSegment = try await LocalTranslationService.shared.translate(
                        segment, source: source.id, target: target.id,
                        configuration: localTranslation, apiKey: key, diagnosticID: diagnosticID,
                        progress: { partial in
                            let text = (completedParagraphs + [(completedSegments + [partial]).joined(separator: "\n")]).joined(separator: "\n\n")
                            guard !text.isEmpty else { return }
                            progress(text)
                        }
                    )
                } else if openAITranslationModel.isEnabled && !openAITranslationModel.usesRealtimeAudioTranslation {
                    let completedParagraphs = translatedParagraphs
                    let completedSegments = translatedSegments
                    translatedSegment = try await openAITranslator.translate(
                        segment,
                        source: source,
                        target: target,
                        model: openAITranslationModel,
                        progress: { partialSegment in
                            let partialText = (completedParagraphs + [(completedSegments + [partialSegment]).joined(separator: "\n")])
                                .joined(separator: "\n\n")
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !partialText.isEmpty else { return }
                            progress(partialText)
                        }
                    )
                } else {
                    translatedSegment = try await translator.translate(
                        segment,
                        source: source,
                        target: target,
                        model: selectedModel,
                        options: translationOptions
                    )
                    let fellBack = await translator.usesRealtimeFallback(source: source, target: target)
                    let keptOriginal = await translator.didKeepOriginalForProtectedTerms
                    if !Task.isCancelled, source == sourceLanguage, target == targetLanguage,
                       translationOptions == appleTranslationOptions {
                        isUsingAppleRealtimeFallback = fellBack
                        if keptOriginal {
                            didKeepOriginalForAppleProtectedTerms = true
                            statusMessage = AppleTranslationCopy.termsFallback
                        }
                    }
                    // 원문 복귀를 번역 완료·캐시·음성 출력으로 취급하지 않는다.
                    if keptOriginal { throw TranslationServiceError.protectedTermsNotPreserved }
                }
                try Task.checkCancellation()
                let organizedSegment = Self.organizedTranslationSegment(
                    translatedSegment, language: target, options: segmentationOptions
                )
                cacheTranslatedSegment(organizedSegment, forKey: cacheKey)
                translatedSegments.append(organizedSegment)

                let partialText = (translatedParagraphs + [translatedSegments.joined(separator: "\n")])
                    .joined(separator: "\n\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !partialText.isEmpty {
                    progress(partialText)
                }
            }

            translatedParagraphs.append(translatedSegments.joined(separator: "\n"))
        }

        return translatedParagraphs.joined(separator: "\n\n")
    }

    nonisolated static func translationSegmentGroups(from text: String, options: AppleTranslationOptions = .init()) -> [[String]] {
        TranscriptTextProcessor.paragraphParts(from: text)
            .map { translationSegments(from: $0, options: options) }
            .filter { !$0.isEmpty }
    }

    nonisolated static func organizedTranslationSegment(_ text: String, language: LanguageOption, options: AppleTranslationOptions) -> String {
        guard options.protectedRanges(in: text).isEmpty else { return text }
        return TranscriptTextProcessor.organizeTranscript(text, languageID: language.id)
    }

    nonisolated private static func translationSegments(from paragraph: String, options: AppleTranslationOptions) -> [String] {
        paragraph
            .split(separator: "\n", omittingEmptySubsequences: true)
            .flatMap { splitTranslationSegment(String($0), options: options) }
    }

    nonisolated private static func splitTranslationSegment(_ text: String, options: AppleTranslationOptions) -> [String] {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return [] }
        guard trimmedText.utf16.count > 240 else { return [trimmedText] }

        var segments: [String] = []
        var current = ""
        let protectedRanges = options.protectedRanges(in: trimmedText)

        for index in trimmedText.indices {
            let character = trimmedText[index]
            current.append(character)
            let shouldBreakAtSentence = ".!?。！？".contains(character)
                && current.utf16.count >= 80
            let shouldBreakAtWhitespace = character.isWhitespace
                && current.utf16.count >= 240

            let boundary = trimmedText.index(after: index)
            let splitsProtectedTerm = protectedRanges.contains { $0.lowerBound < boundary && boundary < $0.upperBound }
            if (shouldBreakAtSentence || shouldBreakAtWhitespace) && !splitsProtectedTerm {
                let segment = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !segment.isEmpty {
                    segments.append(segment)
                }
                current = ""
            }
        }

        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty {
            segments.append(tail)
        }
        return segments
    }

    private func translationCacheKey(
        segment: String, source: LanguageOption, target: LanguageOption, options: AppleTranslationOptions
    ) -> String {
        // 구분 문자가 포함된 용어도 서로 다른 설정과 같은 캐시 키가 되지 않게 한다.
        let policy = openAITranslationModel.isEnabled ? "" : ([options.effectiveQuality.rawValue] + options.normalizedProtectedTerms)
            .map { "\($0.utf8.count):\($0)" }.joined()
        return "\(source.id)\t\(target.id)\t\(translationEngineCacheID)\t\(policy)\t\(segment)"
    }

    private var translationEngineCacheID: String {
        if isUsingLocalTranslation { return "text:\(localTranslation.activeBaseURL):\(localTranslation.activeModelID)" }
        if openAITranslationModel.isEnabled {
            return "openai:\(openAITranslationModel.id)"
        }
        return "apple:\(selectedModel.id)"
    }

    private func cacheTranslatedSegment(_ segment: String, forKey key: String) {
        translationSegmentCache.insert(segment, forKey: key)
    }

    private func resetTranslationCache() {
        translationSegmentCache.removeAll()
    }

    private func updateRealtimeTranslationSourceTranscript(_ text: String) {
        guard isRunning, !isPaused else { return }
        guard isUsingOpenAIRealtimeTranslation else { return }

        guard text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil
            || !realtimeTranslationSourceText.isEmpty else { return }

        realtimeTranslationSourceText = accumulatedRealtimeText(
            current: realtimeTranslationSourceText,
            next: text
        )
        refreshOpenAIRealtimeTranslationLine()
    }

    private func appendRealtimeTranslationOnly(_ text: String) {
        guard isRunning, !isPaused else { return }
        guard isUsingOpenAIRealtimeTranslation else { return }

        guard text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil
            || !realtimeTranslationOnlyText.isEmpty else { return }

        realtimeTranslationOnlyText = accumulatedRealtimeText(
            current: realtimeTranslationOnlyText,
            next: text
        )
        refreshOpenAIRealtimeTranslationLine()
    }

    private func refreshOpenAIRealtimeTranslationLine() {
        let fullSource = realtimeTranslationSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let fullTranslation = realtimeTranslationOnlyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fullSource.isEmpty || !fullTranslation.isEmpty else { return }

        lastRecognizedText = fullSource.isEmpty ? fullTranslation : fullSource
        lastRecognitionAt = Date()
        transcriptCleanupTask?.cancel()

        if let completed = realtimeTranslationParagraphs.takeCompleted(
            source: realtimeTranslationSourceText, translation: realtimeTranslationOnlyText
        ) {
            updateOpenAIRealtimeParagraph(completed, isFinal: true)
            currentLineID = nil
        }
        let pending = realtimeTranslationParagraphs.pending(
            source: realtimeTranslationSourceText, translation: realtimeTranslationOnlyText
        )
        if !pending.source.isEmpty || !pending.translation.isEmpty {
            updateOpenAIRealtimeParagraph(pending, isFinal: false)
        }

        scheduleTranscriptCheckpointIfNeeded()
        if !fullTranslation.isEmpty {
            speakTranslatedDeltaIfNeeded(fullTranslation)
        }
        if let latest = lines.last {
            if !latest.sourceText.isEmpty {
                presentFloatingSourceText(latest.sourceText, identity: floatingIdentity(for: latest.id))
            }
            if latest.hasUsableTranslation {
                updateFloatingTranslationPresentation(latest.translatedText,
                    sourceText: latest.sourceText, identity: floatingIdentity(for: latest.id))
            }
        }
    }

    private func updateOpenAIRealtimeParagraph(
        _ paragraph: RealtimeTranslationParagraphs.Paragraph, isFinal: Bool
    ) {
        let source = paragraph.source.isEmpty ? AppText.openAIRealtimeTranslationOnlySource : paragraph.source
        let translation = paragraph.translation.isEmpty ? AppText.translating : paragraph.translation
        let index = currentLineID.flatMap { id in lines.firstIndex { $0.id == id } }
        let previous = index.map { lines[$0] }
        let line = CaptionLine(
            id: previous?.id ?? UUID(), sourceText: source, isSourcePlaceholder: paragraph.source.isEmpty,
            translatedText: translation,
            translatedSourceText: source, createdAt: previous?.createdAt ?? Date(),
            isFinal: isFinal, isTranslationComplete: isFinal,
            revision: (previous?.revision ?? 0) + 1, usesLongSessionDisplay: usesLongSessionMode
        )
        if let index { lines[index] = line } else { lines.append(line) }
        currentLineID = line.id
    }

    private func updateGeminiLiveInputTranscript(_ text: String) {
        guard isRunning, !isPaused else { return }
        guard isUsingGeminiTranslation else { return }
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil
            || !geminiLiveInputTranscriptText.isEmpty else { return }

        geminiLiveInputTranscriptText = accumulatedRealtimeText(
            current: geminiLiveInputTranscriptText,
            next: text
        )
        refreshGeminiLiveCaptionLine()
    }

    private func updateGeminiLiveOutputTranscript(_ text: String) {
        guard isRunning, !isPaused else { return }
        guard isUsingGeminiTranslation else { return }
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil
            || !geminiLiveOutputTranscriptText.isEmpty else { return }

        geminiLiveOutputTranscriptText = accumulatedRealtimeText(
            current: geminiLiveOutputTranscriptText,
            next: text
        )
        refreshGeminiLiveCaptionLine()
    }

    func updateGeminiLiveTranscription(_ text: String, isFinal: Bool) {
        guard isRunning, !isPaused, isUsingGeminiTranscriptionMode else { return }

        let sourceText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourceText.isEmpty else { return }

        lastRecognizedText = sourceText
        lastRecognizedWasFinal = isFinal
        lastRecognitionAt = Date()
        transcriptCleanupTask?.cancel()

        if let currentLineID,
           let index = lines.firstIndex(where: { $0.id == currentLineID }) {
            let existingLine = lines[index]
            lines[index] = CaptionLine(
                id: existingLine.id,
                sourceText: sourceText,
                translatedText: "",
                createdAt: existingLine.createdAt,
                isFinal: isFinal,
                revision: existingLine.revision + 1,
                usesLongSessionDisplay: usesLongSessionMode
            )
            sourceLanguageByLineID[existingLine.id] = sourceLanguage
        } else {
            let line = CaptionLine(
                sourceText: sourceText,
                translatedText: "",
                createdAt: Date(),
                isFinal: isFinal,
                revision: 1,
                usesLongSessionDisplay: usesLongSessionMode
            )
            currentLineID = line.id
            sourceLanguageByLineID[line.id] = sourceLanguage
            lines.append(line)
        }

        stageTranscriptForSave(sourceText)
        presentFloatingSourceText(sourceText, identity: floatingIdentity(for: currentLineID))

        if isFinal {
            currentLineID = nil
            geminiLiveInputTranscriptText = ""
        }
    }

    private func startMetaTurn(_ turnId: Int32) {
        guard isRunning, !isPaused, isUsingMetaScribe else { return }
        metaActiveTurnID = turnId
    }

    private func updateMetaPartialTranscript(_ text: String) {
        guard isRunning, !isPaused, isUsingMetaScribe, let turnId = metaActiveTurnID else { return }
        let sourceText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourceText.isEmpty else { return }

        lastRecognizedText = sourceText
        lastRecognizedWasFinal = false
        lastRecognitionAt = Date()
        transcriptCleanupTask?.cancel()
        let speakerLabel = metaTurnSpeakerLabels[turnId]

        if let lineID = metaTurnLineIDs[turnId],
           let index = lines.firstIndex(where: { $0.id == lineID }) {
            let existingLine = lines[index]
            lines[index] = CaptionLine(
                id: existingLine.id,
                sourceText: sourceText,
                translatedText: existingLine.translatedText,
                translatedSourceText: existingLine.translatedSourceText,
                createdAt: existingLine.createdAt,
                isFinal: false,
                revision: existingLine.revision + 1,
                speakerLabel: speakerLabel,
                usesLongSessionDisplay: usesLongSessionMode
            )
        } else {
            let line = CaptionLine(
                sourceText: sourceText,
                translatedText: AppText.translating,
                createdAt: Date(),
                isFinal: false,
                revision: 1,
                speakerLabel: speakerLabel,
                usesLongSessionDisplay: usesLongSessionMode
            )
            metaTurnLineIDs[turnId] = line.id
            sourceLanguageByLineID[line.id] = sourceLanguage
            lines.append(line)
        }
        presentFloatingSourceText(sourceText, identity: floatingIdentity(for: metaTurnLineIDs[turnId]))
    }

    private func labelMetaSpeaker(_ label: String) {
        guard isRunning, !isPaused, isUsingMetaScribe, let turnId = metaActiveTurnID else { return }
        metaTurnSpeakerLabels[turnId] = label
        guard let lineID = metaTurnLineIDs[turnId],
              let index = lines.firstIndex(where: { $0.id == lineID })
        else {
            return
        }
        let line = lines[index]
        lines[index] = CaptionLine(
            id: line.id,
            sourceText: line.sourceText,
            translatedText: line.translatedText,
            translatedSourceText: line.translatedSourceText,
            createdAt: line.createdAt,
            isFinal: line.isFinal,
            revision: line.revision + 1,
            speakerLabel: label,
            usesLongSessionDisplay: usesLongSessionMode
        )
    }

    private func receiveNariTranscript(_ update: NariTranscriptUpdate, service: NariRealtimeTranscriber?, generation: UInt64) {
        guard let service, service === nariTranscriber,
              pipelineLifecycle.acceptsSample(generation: generation), isRunning, isUsingNariSTT,
              !nariFinalizedItemIDs.contains(update.itemID) else { return }
        let text = update.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let detectedLanguage = update.languageCode.flatMap { code in
            LanguageOption.supported.first { NariTranscriptionModel.languageCode(for: $0) == code }
        }
        let language = detectedLanguage ?? sourceLanguage
        let unknownDetectedLanguage = isNariSourceAutoDetectionEnabled && update.isFinal && detectedLanguage == nil
        let existingIndex = nariTurnLineIDs[update.itemID].flatMap { id in lines.firstIndex { $0.id == id } }
        if nariTurnLineIDs[update.itemID] == nil && !nariItemOrder.contains(update.itemID) {
            nariItemOrder.append(update.itemID)
        }
        if update.isFinal { nariFinalizedItemIDs.insert(update.itemID) }

        // 오래된 완료 ID만 비워 늦은 중복과 현재 진행 중 발화를 구분한다.
        while nariItemOrder.count > 256,
              let oldest = nariItemOrder.first, nariFinalizedItemIDs.contains(oldest) {
            nariItemOrder.removeFirst()
            nariFinalizedItemIDs.remove(oldest)
            nariTurnLineIDs.removeValue(forKey: oldest)
        }
        if text.isEmpty {
            if let index = existingIndex {
                let removed = lines.remove(at: index)
                sourceLanguageByLineID.removeValue(forKey: removed.id)
                nariTurnLineIDs.removeValue(forKey: update.itemID)
                rehydrateFloatingCaptionDisplayFromCurrentLine()
            }
            return
        }
        let previous = existingIndex.map { lines[$0] }
        let line = CaptionLine(
            id: previous?.id ?? UUID(), sourceText: text,
            translatedText: isTranscribeOnlyMode ? "" : (unknownDetectedLanguage ? NariCopy.translationLanguageUnavailable : AppText.translating),
            createdAt: previous?.createdAt ?? Date(), isFinal: update.isFinal,
            revision: (previous?.revision ?? 0) + 1, usesLongSessionDisplay: usesLongSessionMode
        )
        if let index = existingIndex { lines[index] = line } else { lines.append(line) }
        nariTurnLineIDs[update.itemID] = line.id
        sourceLanguageByLineID[line.id] = language
        lastRecognizedText = text
        lastRecognizedWasFinal = update.isFinal
        lastRecognitionAt = Date()
        presentFloatingSourceText(text, identity: floatingIdentity(for: line.id))
        if update.isFinal {
            nariSavedTranscriptText = nariSavedTranscriptText.isEmpty ? text : nariSavedTranscriptText + "\n" + text
            stageTranscriptForSave(nariSavedTranscriptText)
            if !isTranscribeOnlyMode, !unknownDetectedLanguage {
                requestTranslation(for: line, source: language, target: targetLanguage, preservesOrdering: true)
            }
        }
    }

    private func receiveGrokTranscript(_ update: GrokTranscriptUpdate, service: GrokRealtimeTranscriber?, generation: UInt64) {
        guard let service, service === grokTranscriber,
              pipelineLifecycle.acceptsSample(generation: generation), isRunning, isUsingGrokSTT,
              !grokFinalizedItemIDs.contains(update.itemID) else { return }
        let text = update.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let detectedLanguage = update.languageCode.flatMap { code in
            LanguageOption.supported.first { GrokTranscriptionModel.languageCode(for: $0) == code }
        }
        let language = detectedLanguage ?? sourceLanguage
        let unknownDetectedLanguage = isGrokSourceAutoDetectionEnabled && update.isFinal && detectedLanguage == nil
        let existingIndex = grokTurnLineIDs[update.itemID].flatMap { id in lines.firstIndex { $0.id == id } }
        if grokTurnLineIDs[update.itemID] == nil && !grokItemOrder.contains(update.itemID) {
            grokItemOrder.append(update.itemID)
        }
        if update.isFinal { grokFinalizedItemIDs.insert(update.itemID) }

        // 오래된 완료 ID만 비워 늦은 중복과 현재 진행 중 발화를 구분한다.
        while grokItemOrder.count > 256,
              let oldest = grokItemOrder.first, grokFinalizedItemIDs.contains(oldest) {
            grokItemOrder.removeFirst()
            grokFinalizedItemIDs.remove(oldest)
            grokTurnLineIDs.removeValue(forKey: oldest)
        }
        if text.isEmpty {
            if let index = existingIndex {
                let removed = lines.remove(at: index)
                sourceLanguageByLineID.removeValue(forKey: removed.id)
                grokTurnLineIDs.removeValue(forKey: update.itemID)
                rehydrateFloatingCaptionDisplayFromCurrentLine()
            }
            return
        }
        let previous = existingIndex.map { lines[$0] }
        let line = CaptionLine(
            id: previous?.id ?? UUID(), sourceText: text,
            translatedText: isTranscribeOnlyMode ? "" : (unknownDetectedLanguage ? GrokCopy.translationLanguageUnavailable : AppText.translating),
            createdAt: previous?.createdAt ?? Date(), isFinal: update.isFinal,
            revision: (previous?.revision ?? 0) + 1, usesLongSessionDisplay: usesLongSessionMode
        )
        if let index = existingIndex { lines[index] = line } else { lines.append(line) }
        grokTurnLineIDs[update.itemID] = line.id
        sourceLanguageByLineID[line.id] = isGrokSourceAutoDetectionEnabled ? detectedLanguage : language
        lastRecognizedText = text
        lastRecognizedWasFinal = update.isFinal
        lastRecognitionAt = Date()
        presentFloatingSourceText(text, identity: floatingIdentity(for: line.id))
        if update.isFinal {
            grokSavedTranscriptText = grokSavedTranscriptText.isEmpty ? text : grokSavedTranscriptText + "\n" + text
            stageTranscriptForSave(grokSavedTranscriptText)
            if !isTranscribeOnlyMode, !unknownDetectedLanguage {
                requestTranslation(for: line, source: language, target: targetLanguage, preservesOrdering: true)
            }
        }
    }

    private func receiveAzureMAIPartial(_ text: String, service: AzureMAITranscriber?, generation: UInt64) {
        guard let service, service === azureMAITranscriber,
              pipelineLifecycle.acceptsSample(generation: generation), isRunning, isUsingAzureMAI else { return }
        let previous = azurePartialLineID.flatMap { id in lines.first(where: { $0.id == id }) }
        let line = CaptionLine(id: previous?.id ?? UUID(), sourceText: text,
                               translatedText: AppText.translating, createdAt: previous?.createdAt ?? Date(),
                               isFinal: false, revision: (previous?.revision ?? 0) + 1,
                               usesLongSessionDisplay: usesLongSessionMode)
        if let index = lines.firstIndex(where: { $0.id == line.id }) { lines[index] = line }
        else if !text.isEmpty { lines.append(line) }
        azurePartialLineID = line.id
        presentFloatingSourceText(text, identity: floatingIdentity(for: line.id))
    }

    private func receiveAzureMAI(_ result: Result<String, AzureMAIError>, service: AzureMAITranscriber?, generation: UInt64) {
        guard let service, service === azureMAITranscriber,
              pipelineLifecycle.acceptsSample(generation: generation), isRunning, isUsingAzureMAI else { return }
        switch result {
        case .failure(let error):
            azureFinishTask?.cancel()
            isFinishingAzureMAI = false
            pipelineLifecycle.stop()
            finishPipeline(statusOverride: error.localizedDescription)
        case .success(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                if let id = azurePartialLineID { lines.removeAll { $0.id == id }; sourceLanguageByLineID.removeValue(forKey: id) }
                azurePartialLineID = nil
                rehydrateFloatingCaptionDisplayFromCurrentLine()
                return
            }
            let previous = azurePartialLineID.flatMap { id in lines.first(where: { $0.id == id }) }
            let line = CaptionLine(id: previous?.id ?? UUID(), sourceText: text, translatedText: AppText.translating,
                                   createdAt: previous?.createdAt ?? Date(), isFinal: true, revision: (previous?.revision ?? 0) + 1,
                                   usesLongSessionDisplay: usesLongSessionMode)
            if let index = lines.firstIndex(where: { $0.id == line.id }) { lines[index] = line }
            else { lines.append(line) }
            azurePartialLineID = nil
            sourceLanguageByLineID[line.id] = sourceLanguage
            lastRecognizedText = text
            lastRecognizedWasFinal = true
            lastRecognitionAt = Date()
            presentFloatingSourceText(text, identity: floatingIdentity(for: line.id))
            azureSavedTranscriptText = azureSavedTranscriptText.isEmpty ? text : azureSavedTranscriptText + "\n" + text
            stageTranscriptForSave(azureSavedTranscriptText)
            requestTranslation(for: line, source: sourceLanguage, target: targetLanguage)
        }
    }

    private func completeMetaTurn(_ turnId: Int32, transcript: String) {
        guard isRunning, !isPaused, isUsingMetaScribe else { return }
        let sourceText = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourceText.isEmpty else { return }
        let speakerLabel = metaTurnSpeakerLabels[turnId]
        let line: CaptionLine
        if let lineID = metaTurnLineIDs[turnId],
           let index = lines.firstIndex(where: { $0.id == lineID }) {
            let existingLine = lines[index]
            line = CaptionLine(
                id: existingLine.id,
                sourceText: sourceText,
                translatedText: AppText.translating,
                createdAt: existingLine.createdAt,
                isFinal: true,
                revision: existingLine.revision + 1,
                speakerLabel: speakerLabel,
                usesLongSessionDisplay: usesLongSessionMode
            )
            lines[index] = line
        } else {
            line = CaptionLine(
                sourceText: sourceText,
                translatedText: AppText.translating,
                createdAt: Date(),
                isFinal: true,
                revision: 1,
                speakerLabel: speakerLabel,
                usesLongSessionDisplay: usesLongSessionMode
            )
            metaTurnLineIDs[turnId] = line.id
            lines.append(line)
        }
        sourceLanguageByLineID[line.id] = sourceLanguage
        lastRecognizedText = sourceText
        lastRecognizedWasFinal = true
        lastRecognitionAt = Date()
        presentFloatingSourceText(sourceText, identity: floatingIdentity(for: line.id))

        let savedTurn = metaSavedSourceText(for: line)
        metaSavedTranscriptText = metaSavedTranscriptText.isEmpty
            ? savedTurn
            : metaSavedTranscriptText + "\n" + savedTurn
        stageTranscriptForSave(metaSavedTranscriptText)
        requestTranslation(for: line, source: sourceLanguage, target: targetLanguage)

        if metaActiveTurnID == turnId {
            metaActiveTurnID = nil
        }
    }

    private func metaSavedSourceText(for line: CaptionLine) -> String {
        line.speakerLabel.map { "\($0): \(line.sourceText)" } ?? line.sourceText
    }

    private func accumulatedRealtimeText(current: String, next: String) -> String {
        if next.hasPrefix(current) {
            return next
        }
        if current.hasSuffix(next) {
            return current
        }
        return current + next
    }

    private func refreshGeminiLiveCaptionLine() {
        let inputText = geminiLiveInputTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        let outputText = geminiLiveOutputTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !inputText.isEmpty || !outputText.isEmpty else { return }
        lastRecognizedText = inputText.isEmpty ? outputText : inputText
        lastRecognitionAt = Date()
        transcriptCleanupTask?.cancel()

        if let completed = geminiLiveParagraphs.takeCompleted(source: geminiLiveInputTranscriptText,
                                                              translation: geminiLiveOutputTranscriptText) {
            updateGeminiLiveParagraph(completed, isFinal: true)
            currentLineID = nil
        }
        let pending = geminiLiveParagraphs.pending(source: geminiLiveInputTranscriptText,
                                                  translation: geminiLiveOutputTranscriptText)
        if !pending.source.isEmpty || !pending.translation.isEmpty {
            updateGeminiLiveParagraph(pending, isFinal: false)
        }
        scheduleTranscriptCheckpointIfNeeded()
        if let latest = lines.last {
            if !latest.sourceText.isEmpty { presentFloatingSourceText(latest.sourceText, identity: floatingIdentity(for: latest.id)) }
            if latest.hasUsableTranslation {
                updateFloatingTranslationPresentation(latest.translatedText, sourceText: latest.sourceText,
                                                      identity: floatingIdentity(for: latest.id))
            }
        }
        if !outputText.isEmpty { speakTranslatedDeltaIfNeeded(outputText) }
    }

    private func updateGeminiLiveParagraph(_ paragraph: RealtimeTranslationParagraphs.Paragraph, isFinal: Bool, interrupted: Bool = false) {
        let sourceText = paragraph.source.isEmpty ? AppText.geminiLiveTranslationSource : paragraph.source
        let translatedText = paragraph.translation.isEmpty ? AppText.translating : paragraph.translation
        let index = currentLineID.flatMap { id in lines.firstIndex { $0.id == id } }
        let previous = index.map { lines[$0] }
        let line = CaptionLine(id: previous?.id ?? UUID(), sourceText: sourceText,
            isSourcePlaceholder: paragraph.source.isEmpty, translatedText: translatedText,
            translatedSourceText: sourceText, createdAt: previous?.createdAt ?? Date(), isFinal: isFinal,
            isTranslationComplete: isFinal && !interrupted && !paragraph.translation.isEmpty,
            revision: (previous?.revision ?? 0) + 1, usesLongSessionDisplay: usesLongSessionMode)
        if let index { lines[index] = line } else { lines.append(line) }
        sourceLanguageByLineID[line.id] = sourceLanguage
        currentLineID = line.id
    }

    private func finishGeminiLiveTurn(interrupted: Bool = false) {
        guard isRunning, !isPaused, isUsingGeminiTranslation else { return }
        let pending = geminiLiveParagraphs.pending(source: geminiLiveInputTranscriptText,
                                                  translation: geminiLiveOutputTranscriptText)
        if !pending.source.isEmpty || !pending.translation.isEmpty {
            updateGeminiLiveParagraph(pending, isFinal: true, interrupted: interrupted)
        }
        currentLineID = nil
        geminiLiveInputTranscriptText = ""
        geminiLiveOutputTranscriptText = ""
        geminiLiveParagraphs = RealtimeTranslationParagraphs()
    }

    private func requestTranslationForAppleRecognition(
        for line: CaptionLine,
        source: LanguageOption,
        target: LanguageOption,
        metadata: AppleSpeechRecognitionMetadata?
    ) {
        guard let metadata else {
            requestTranslation(for: line, source: source, target: target)
            return
        }

        if let end = metadata.audioEndUptime {
            recognitionTimingByLineID[line.id] = (end, max(0, (metadata.emittedAtUptime - end) * 1000))
            if recognitionTimingByLineID.count > 256 {
                let live = Set(lines.suffix(128).map(\.id))
                recognitionTimingByLineID = recognitionTimingByLineID.filter { live.contains($0.key) }
            }
        }
        let decision = appleRecognitionTranslationPolicy.receive(
            sourceText: line.sourceText,
            lineID: line.id,
            metadata: metadata,
            now: Date(),
            state: &appleRecognitionTranslationState
        )
        handleAppleTranslationDecision(
            decision,
            line: line,
            source: source,
            target: target,
            metadata: metadata
        )
    }

    private func handleAppleTranslationDecision(
        _ decision: AppleRecognitionTranslationPolicy.Decision,
        line: CaptionLine,
        source: LanguageOption,
        target: LanguageOption,
        metadata: AppleSpeechRecognitionMetadata
    ) {
        switch decision {
        case .requestNow(let identity):
            appleSmallPartialFlushTask?.cancel()
            appleSmallPartialFlushTask = nil
            requestTranslation(
                for: line,
                source: source,
                target: target,
                preservesOrdering: identity.isFinal ? true : nil,
                bypassesDebounce: true,
                force: identity.isFinal,
                appleIdentity: identity,
                jevInput: jevSelectionInput(for: line, source: source, target: target, metadata: metadata)
            )
        case .hold(let until):
            scheduleAppleRecognitionTranslationRetry(
                lineID: line.id,
                source: source,
                target: target,
                metadata: metadata,
                dueAt: until
            )
        case .ignoreStale, .unchanged:
            break
        }
    }

    private func jevSelectionInput(
        for line: CaptionLine, source: LanguageOption, target: LanguageOption,
        metadata: AppleSpeechRecognitionMetadata
    ) -> JevTranscriptSelectionInput? {
        guard isUsingJevSelection, metadata.isFinal else { return nil }
        let input = JevTranscriptSelectionInput(
            original: line.sourceText,
            alternatives: metadata.matchesSourceText(line.sourceText) ? metadata.alternatives : [],
            previousContext: lines.reversed().lazy
                .filter { $0.id != line.id && $0.isFinal && self.sourceLanguageByLineID[$0.id] == source }
                .prefix(6).reversed().map(\.sourceText).joined(separator: " "),
            sourceLanguage: source.id, targetLanguage: target.id
        )
        guard JevTranscriptSelector.hasAlternativeCandidates(input) else {
            jevSelectionStatus = JevCopy.status(.noCandidates)
            return nil
        }
        var canSelect = hasJevAPIKey
#if DEBUG
        canSelect = canSelect || jevSelectionForTesting != nil || jevBatchSelectionForTesting != nil
#endif
        guard canSelect else {
            jevSelectionStatus = JevCopy.keyRequired
            return nil
        }
        return input
    }

    private func scheduleAppleRecognitionTranslationRetry(
        lineID: UUID,
        source: LanguageOption,
        target: LanguageOption,
        metadata: AppleSpeechRecognitionMetadata,
        dueAt: Date
    ) {
        appleSmallPartialFlushTask?.cancel()
        let delay = max(0, dueAt.timeIntervalSince(Date()))
        appleSmallPartialFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delay * 1_000)))
            guard let self, !Task.isCancelled, self.isRunning, !self.isPaused else { return }
            guard let index = self.lines.firstIndex(where: { $0.id == lineID }) else { return }
            guard self.appleSpeechSegmentIDByLineID[lineID] == metadata.segmentID,
                  !self.lines[index].isFinal || metadata.isFinal
            else {
                return
            }
            self.requestTranslationForAppleRecognition(
                for: self.lines[index],
                source: source,
                target: target,
                metadata: metadata
            )
        }
    }

    private func updateAppleSpeechIdentity(
        lineID: UUID,
        metadata: AppleSpeechRecognitionMetadata?
    ) {
        guard let metadata else { return }
        appleSpeechSegmentIDByLineID[lineID] = metadata.segmentID
        appleSpeechRevisionByLineID[lineID] = metadata.revision
    }

    private func prepareAppleSpeechSegmentForAuthoritativeUpdate(
        sourceText: String,
        language: LanguageOption,
        metadata: AppleSpeechRecognitionMetadata?
    ) {
        guard let metadata else {
            return
        }
        if isFloatingCaptionPresentationActive {
            floatingRecognitionIdentity = .appleSegment(metadata.segmentID)
        }

        let trimmedSourceText = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSourceText.isEmpty else { return }

        if let currentLineID,
           let currentSegmentID = appleSpeechSegmentIDByLineID[currentLineID],
           currentSegmentID != metadata.segmentID {
            self.currentLineID = nil
            committedSourceText = ""
            currentPartialText = ""
            currentPartialLanguage = nil
            pendingParagraphBreakBeforePartial = false
            floatingCommittedSourceText = ""
            floatingCurrentPartialText = ""
            pendingFloatingParagraphBreakBeforePartial = false
        }

        currentPartialText = trimmedSourceText
        currentPartialLanguage = language
        setFloatingCurrentPartialText(trimmedSourceText)
    }

    private func finalizeAppleSpeechSegmentIfNeeded(
        lineID: UUID,
        metadata: AppleSpeechRecognitionMetadata?
    ) {
        guard metadata?.isFinal == true, currentLineID == lineID else { return }
        flushPendingCaptionPresentation()
        commitCurrentPartial()
        currentLineID = nil
        committedSourceText = ""
        currentPartialText = ""
        currentPartialLanguage = nil
        pendingParagraphBreakBeforePartial = false
        floatingCommittedSourceText = ""
        floatingCurrentPartialText = ""
        pendingFloatingParagraphBreakBeforePartial = false
        scheduleContextualCaptionCorrection()
    }

    private func requestTranslation(
        for line: CaptionLine,
        source: LanguageOption,
        target: LanguageOption,
        preservesOrdering: Bool? = nil,
        bypassesDebounce: Bool = false,
        force: Bool = false,
        appleIdentity: AppleTranslationRequestIdentity? = nil,
        jevInput: JevTranscriptSelectionInput? = nil
    ) {
        guard !openAITranslationModel.usesRealtimeAudioTranslation else { return }
        guard !isUsingQwenTranslation, !isUsingGeminiTranslation else { return }
        guard AppleRecognitionTranslationPolicy.hasTranslatableContent(line.sourceText) else { return }

        guard !isTranscribeOnlyMode else {
            showTranscribeOnlyNoticeForCurrentActivation()
            return
        }

        guard source.id != target.id else {
            markTranslationUnavailable(
                AppText.sameLanguageTranslationUnavailable,
                for: line,
                matching: line.sourceText
            )
            return
        }

        contextualCaptionCorrectionTask?.cancel()
        let sourceText = line.sourceText
        let preservesOrdering = preservesOrdering ?? (isUsingMetaScribe || isUsingAzureMAI || isUsingNariSTT || isUsingGrokSTT)
        if appleIdentity?.isFinal == true, jevInput == nil,
           let active = activeTranslationRequest,
           active.request.line.id == line.id,
           active.request.sourceText == sourceText,
           active.request.source == source, active.request.target == target,
           active.request.appleIdentity?.segmentID == appleIdentity?.segmentID,
           acceptsTranslationUpdates(for: active.request) {
            // 확정 원문보다 짧은 대기 partial이 나중에 번역을 덮지 않도록 같은 구간에서 제거한다.
            if let pending = latestTranslationRequest,
               pending.line.id == line.id,
               pending.appleIdentity?.segmentID == appleIdentity?.segmentID {
                recordTranslationEvent("translation.superseded", request: pending)
                latestTranslationRequest = nil
                if pendingTranslationSourceText == pending.sourceText {
                    pendingTranslationSourceText = ""
                }
            }
            // 동일 원문의 확정은 진행 중 번역을 재사용한다. 확정 표시는 인식 경로가 이미 적용했다.
            activeTranslationRequest?.hasCoalescedFinal = true
            recordTranslationEvent("translation.coalesced_final", request: active.request, values: ["final": 1])
            return
        }
        if !preservesOrdering {
            guard force || pendingTranslationSourceText != sourceText else { return }
            pendingTranslationSourceText = sourceText
        }
        if latestTranslationRequest == nil, orderedTranslationRequests.isEmpty {
            translationBurstStartedAt = Date()
        }
        var request = TranslationRequest(
            generation: translationTaskGeneration,
            pipelineGeneration: pipelineLifecycle.generation,
            line: line,
            sourceText: sourceText,
            translationSourceText: sourceText,
            source: source,
            target: target,
            preservesOrdering: preservesOrdering,
            bypassesDebounce: bypassesDebounce,
            appleIdentity: appleIdentity,
            jevInput: jevInput
        )
        if let timing = recognitionTimingByLineID[line.id] {
            request.audioEndUptime = timing.0
            request.recognitionMS = timing.1
        }
        recordTranslationEvent("translation.queued", request: request)
        if preservesOrdering {
            if appleIdentity?.isFinal == true, let pending = latestTranslationRequest,
               pending.line.id == line.id {
                recordTranslationEvent("translation.superseded", request: pending)
                latestTranslationRequest = nil
            }
            if isUsingLocalTranslation {
                orderedTranslationRequests.removeAll { pending in
                    pending.line.id == request.line.id && pending.generation == request.generation
                }
            }
            orderedTranslationRequests.append(request)
            supersedeActivePartialTranslation(with: request)
        } else {
            if let pending = latestTranslationRequest {
                recordTranslationEvent("translation.superseded", request: pending)
            }
            latestTranslationRequest = request
            if isUsingLocalTranslation, let active = activeTranslationRequest,
               !active.request.preservesOrdering, active.request.line.id == request.line.id,
               !Self.isCompatibleLiveSource(current: request.sourceText, requested: active.request.sourceText) {
                translationOperationTask?.cancel()
            }
        }

        startTranslationDriverIfNeeded()
    }

    private func startTranslationDriverIfNeeded() {
        guard translationTask == nil, isRunning, !isFinishingLocalTranslation,
              latestTranslationRequest != nil || !orderedTranslationRequests.isEmpty else { return }
        let driverID = UUID()
        translationDriverID = driverID
        let generation = translationTaskGeneration
        translationTask = Task { @MainActor in
            await processPendingTranslationRequests(generation: generation, driverID: driverID)
        }
    }

    private func processPendingTranslationRequests(generation: Int, driverID: UUID) async {
        defer {
            if translationDriverID == driverID {
                translationOperationTask = nil
                activeTranslationRequest = nil
                translationTask = nil
                translationDriverID = nil
                startTranslationDriverIfNeeded()
                scheduleContextualCaptionCorrection()
            }
        }
        while !Task.isCancelled, generation == translationTaskGeneration,
              let request = nextTranslationRequest() {
            activeTranslationRequest = ActiveTranslationRequest(request: request)
            let operation = Task { @MainActor [self] in
                try Task.checkCancellation()
                guard acceptsTranslationUpdates(for: request) else { throw CancellationError() }
                let delay = request.bypassesDebounce ? 0 : translationDebounceDelay(for: request.sourceText)
                if delay > 0 {
                    try await Task.sleep(for: .milliseconds(delay))
                }
                try Task.checkCancellation()
                guard acceptsTranslationUpdates(for: request) else { throw CancellationError() }

                if !request.preservesOrdering, activeTranslationRequest?.hasCoalescedFinal != true,
                   latestTranslationRequest != nil {
                    finishActiveTranslationRequest("translation.superseded", request: request)
                    throw CancellationError()
                }

                translationBurstStartedAt = .distantPast
                let selectedSourceText = try await selectJevTranscriptIfNeeded(for: request)
                try Task.checkCancellation()
                guard acceptsTranslationUpdates(for: request) else { throw CancellationError() }
                let translationSourceText = try await preparedTranslationSourceText(
                    selectedSourceText,
                    language: request.source
                )
                try Task.checkCancellation()
                guard acceptsTranslationUpdates(for: request) else { throw CancellationError() }
                if !request.preservesOrdering, activeTranslationRequest?.hasCoalescedFinal != true,
                   latestTranslationRequest != nil {
                    finishActiveTranslationRequest("translation.superseded", request: request)
                    throw CancellationError()
                }
                let startedAt = ProcessInfo.processInfo.systemUptime
                activeTranslationRequest?.startedAtUptime = startedAt
                recordTranslationEvent("translation.start", request: request, values: [
                    "queue_ms": max(0, (startedAt - request.enqueuedAtUptime) * 1_000)
                ])
                return try await translateTranscript(
                    translationSourceText,
                    source: request.source,
                    target: request.target,
                    incrementalIdentity: "\(request.pipelineGeneration):\(request.line.id.uuidString)",
                    diagnosticID: request.requestID,
                    punctuation: { [weak self] candidate in
                        guard let self, self.acceptsTranslationUpdates(for: request),
                              let index = self.lines.firstIndex(where: { $0.id == request.line.id }),
                              self.lines[index].sourceText == request.sourceText,
                              let display = JapanesePunctuationPolicy.validatedDisplay(candidate, original: request.sourceText) else { return }
                        self.punctuatedDisplayByLine[request.line.id] = (request.sourceText, display)
                        self.lines[index].sourceDisplayText = display
                        let retained = Set(self.lines.suffix(64).map(\.id))
                        self.punctuatedDisplayByLine = self.punctuatedDisplayByLine.filter { retained.contains($0.key) }
                    },
                    progress: { [weak self] partialText in
                        self?.updateTranslation(
                            partialText,
                            for: request.line,
                            matching: request.sourceText,
                            finalizesRequest: false,
                            appleIdentity: request.appleIdentity,
                            request: request
                        )
                    }
                )
            }
            translationOperationTask = operation
            do {
                // 취소를 무시하는 의존성도 반환할 때까지 슬롯을 유지해 다음 번역과 겹치지 않는다.
                let translatedText = try await operation.value
                let completedAt = ProcessInfo.processInfo.systemUptime
                if acceptsTranslationUpdates(for: request) {
                    updateTranslation(
                        translatedText,
                        for: request.line,
                        matching: request.sourceText,
                        appleIdentity: request.appleIdentity,
                        request: request
                    )
                    finishActiveTranslationRequest("translation.result", request: request, finishedAtUptime: completedAt)
                } else {
                    finishActiveTranslationRequest("translation.cancelled", request: request)
                }
            } catch {
                if error is CancellationError || !acceptsTranslationUpdates(for: request) {
                    finishActiveTranslationRequest("translation.cancelled", request: request)
                } else {
                    if pendingTranslationSourceText == request.sourceText {
                        pendingTranslationSourceText = ""
                    }
                    markTranslationUnavailable(error.localizedDescription, for: request.line, matching: request.sourceText)
                    finishActiveTranslationRequest("translation.failed", request: request)
                }
            }
            translationOperationTask = nil
            activeTranslationRequest = nil
        }
    }

    private var canReviewCaptionContext: Bool {
        contextualCaptionCorrectionEnabled && isUsingLocalTranslation && !localTranslation.usesOnlineIndex && !localTranslation.usesCloudflare && isRunning && !isPaused && !isFinishingLocalTranslation
            && translationTask == nil && latestTranslationRequest == nil && orderedTranslationRequests.isEmpty
    }

    private func scheduleContextualCaptionCorrection() {
        guard contextualCaptionCorrectionTask == nil, canReviewCaptionContext,
              let latest = lines.last, latest.isFinal, latest.isTranslationComplete,
              latest.id != currentLineID, latest.id != lastReviewedCaptionID,
              let language = sourceLanguageByLineID[latest.id]
        else { return }
        let candidates = Array(lines.suffix(4).reversed().prefix(while: { line in
            line.id != currentLineID && line.isFinal && line.isTranslationComplete
                && line.translatedSourceText == line.sourceText
                && sourceLanguageByLineID[line.id] == language
                && latest.createdAt.timeIntervalSince(line.createdAt) <= 45
                && (1...180).contains(line.sourceText.count)
        }).reversed())
        guard candidates.count >= 2 else { return }

        let configuration = localTranslation
        let target = targetLanguage
        let generation = pipelineLifecycle.generation
        let startAfter = max(ContinuousClock.now + .milliseconds(1250), lastCaptionReviewAt + .seconds(8))
        contextualCaptionCorrectionTask = Task(priority: .background) { @MainActor [weak self] in
            defer {
                self?.contextualCaptionCorrectionTask = nil
                self?.scheduleContextualCaptionCorrection()
            }
            do {
                try await Task.sleep(until: startAfter, clock: .continuous)
                guard let self, canReviewCaptionContext, pipelineLifecycle.generation == generation,
                      localTranslation == configuration, targetLanguage == target,
                      Array(lines.suffix(candidates.count)) == candidates
                else { return }

                lastReviewedCaptionID = latest.id
                lastCaptionReviewAt = .now
                let correction = try await LocalTranslationService.shared.reviewCaptionContext(
                    candidates.map(\.sourceText), source: language.id, target: target.id,
                    configuration: configuration, apiKey: LocalTranslationAPIKeyStore.readAPIKey()
                )
                try Task.checkCancellation()
                guard let correction, canReviewCaptionContext, pipelineLifecycle.generation == generation,
                      localTranslation == configuration, targetLanguage == target,
                      Array(lines.suffix(candidates.count)) == candidates,
                      let index = lines.firstIndex(where: { $0.id == candidates[correction.index].id })
                else { return }

                let original = lines[index]
                lines[index] = CaptionLine(
                    id: original.id, sourceText: correction.source, translatedText: correction.translation,
                    translatedSourceText: correction.source, createdAt: original.createdAt, isFinal: true,
                    isTranslationComplete: true, revision: original.revision + 1,
                    speakerLabel: original.speakerLabel, usesLongSessionDisplay: usesLongSessionMode
                )
                punctuatedDisplayByLine[original.id] = nil
                if let identity = floatingIdentity(for: original.id) {
                    floatingCaptionHistory.correctPrevious(identity: identity, source: correction.source,
                                                            translation: correction.translation, now: Date())
                }
                // The next normal save checkpoint collects the finalized lines again.
            } catch {
                // Review is opportunistic. Keep the existing subtitle when it fails.
            }
        }
    }

    private func acceptsTranslationUpdates(for request: TranslationRequest) -> Bool {
        !Task.isCancelled
            && request.generation == translationTaskGeneration
            && request.pipelineGeneration == pipelineLifecycle.generation
            && activeTranslationRequest?.request.requestID == request.requestID
            && activeTranslationRequest?.terminalStage == nil
            && translationOperationTask?.isCancelled != true
    }

    private func supersedeActivePartialTranslation(with request: TranslationRequest) {
        guard let final = request.appleIdentity, final.isFinal,
              let active = activeTranslationRequest,
              let partial = active.request.appleIdentity, !partial.isFinal,
              partial.segmentID == final.segmentID,
              active.request.line.id == request.line.id,
              active.request.generation == request.generation else { return }
        finishActiveTranslationRequest("translation.superseded", request: active.request)
        if pendingTranslationSourceText == active.request.sourceText,
           latestTranslationRequest?.sourceText != active.request.sourceText {
            pendingTranslationSourceText = ""
        }
        translationOperationTask?.cancel()
    }

    private func cancelTranslationRequests() {
        contextualCaptionCorrectionTask?.cancel()
        punctuatedDisplayByLine.removeAll()
        translationTaskGeneration &+= 1
        bufferedJevSelections.removeAll()
        if let pending = latestTranslationRequest {
            recordTranslationEvent("translation.cancelled", request: pending)
        }
        for pending in orderedTranslationRequests {
            recordTranslationEvent("translation.cancelled", request: pending)
        }
        latestTranslationRequest = nil
        orderedTranslationRequests.removeAll()
        if let active = activeTranslationRequest {
            finishActiveTranslationRequest("translation.cancelled", request: active.request)
        }
        translationOperationTask?.cancel()
        translationTask?.cancel()
        // 등록은 driver가 실제 종료될 때 해제한다. 재시작도 실행 중인 의존성 하나만 기다린다.
    }

    private func finishActiveTranslationRequest(_ stage: String, request: TranslationRequest, finishedAtUptime: TimeInterval? = nil) {
        guard let active = activeTranslationRequest,
              active.request.requestID == request.requestID,
              active.terminalStage == nil else { return }
        activeTranslationRequest?.terminalStage = stage
        let now = finishedAtUptime ?? ProcessInfo.processInfo.systemUptime
        var values = ["since_queued_ms": max(0, (now - request.enqueuedAtUptime) * 1_000)]
        if let startedAt = active.startedAtUptime {
            values["elapsed_ms"] = max(0, (now - startedAt) * 1_000)
        }
        recordTranslationEvent(stage, request: request, values: values)
    }

    private func recordTranslationEvent(
        _ stage: String,
        request: TranslationRequest,
        values: [String: Double] = [:]
    ) {
        var enabled = PipelineDiagnostics.isEnabled
#if DEBUG
        enabled = enabled || translationEventForTesting != nil
#endif
        guard enabled else { return }
        var values = values
        values["characters"] = Double(request.sourceText.count)
        if values["final"] == nil {
            let coalescedFinal = activeTranslationRequest?.request.requestID == request.requestID
                && activeTranslationRequest?.hasCoalescedFinal == true
            values["final"] = request.line.isFinal || coalescedFinal ? 1 : 0
        }
#if DEBUG
        translationEventForTesting?(stage, request.requestID, values)
#endif
        PipelineDiagnostics.record(stage, id: request.requestID.uuidString, values: values)
    }

    private func nextTranslationRequest() -> TranslationRequest? {
        if !orderedTranslationRequests.isEmpty {
            return orderedTranslationRequests.removeFirst()
        }
        defer { latestTranslationRequest = nil }
        return latestTranslationRequest
    }

#if DEBUG
    func verifyOrderedMetaTranslationLineIDsForTesting(_ lineIDs: [UUID]) -> [UUID] {
        let requests = lineIDs.map { lineID in
            let line = CaptionLine(
                id: lineID,
                sourceText: lineID.uuidString,
                translatedText: "",
                createdAt: Date(),
                isFinal: true
            )
            return TranslationRequest(
                generation: translationTaskGeneration,
                pipelineGeneration: pipelineLifecycle.generation,
                line: line,
                sourceText: line.sourceText,
                translationSourceText: line.sourceText,
                source: sourceLanguage,
                target: targetLanguage,
                preservesOrdering: true,
                bypassesDebounce: false,
                appleIdentity: nil
            )
        }
        orderedTranslationRequests.append(contentsOf: requests)
        var result: [UUID] = []
        while let request = nextTranslationRequest() {
            result.append(request.line.id)
        }
        return result
    }
#endif

    private func selectJevTranscriptIfNeeded(for request: TranslationRequest) async throws -> String {
        guard let input = request.jevInput else { return request.translationSourceText }
        let startedAt = ProcessInfo.processInfo.systemUptime
        let selection: JevTranscriptSelection
        var batchSize = 0
        let reused = bufferedJevSelections.removeValue(forKey: request.requestID)
        if let reused {
            selection = reused
        } else {
            // 전사를 더 모으려고 기다리지 않는다. 현재 요청과 이미 대기 중인 final만 함께 판단한다.
            let pending = bufferedJevSelections.isEmpty
                ? Array(orderedTranslationRequests.lazy.filter {
                    $0.jevInput != nil && $0.appleIdentity?.isFinal == true
                        && $0.generation == request.generation
                        && $0.pipelineGeneration == request.pipelineGeneration
                }.prefix(JevTranscriptSelector.maximumBatchSize - 1))
                : []
            let inputs = [input] + pending.compactMap(\.jevInput)
            batchSize = inputs.count
            let returned = try await performJevSelections(inputs)
            try Task.checkCancellation()
            guard acceptsTranslationUpdates(for: request) else { throw CancellationError() }
            let results = returned.count == inputs.count ? returned : inputs.map {
                JevTranscriptSelection(text: $0.original, outcome: .invalidResponse, confidence: nil)
            }
            selection = results[0]
            for (index, queued) in pending.enumerated() where orderedTranslationRequests.contains(where: {
                $0.requestID == queued.requestID && $0.generation == request.generation
                    && $0.pipelineGeneration == request.pipelineGeneration
            }) {
                bufferedJevSelections[queued.requestID] = results[index + 1]
            }
        }
        try Task.checkCancellation()
        guard acceptsTranslationUpdates(for: request) else { throw CancellationError() }
        jevSelectionStatus = JevCopy.status(selection.outcome)
        recordTranslationEvent("jev.selection", request: request, values: [
            "duration_ms": max(0, (ProcessInfo.processInfo.systemUptime - startedAt) * 1_000),
            "selected": selection.outcome == .selected ? 1 : 0,
            "candidate_count": Double(input.alternatives.count),
            "confidence": selection.confidence ?? -1,
            "batch_size": Double(batchSize),
            "buffered": reused == nil ? 0 : 1
        ])
        return selection.text
    }

    private func performJevSelections(_ inputs: [JevTranscriptSelectionInput]) async throws -> [JevTranscriptSelection] {
#if DEBUG
        if let jevBatchSelectionForTesting {
            return try await jevBatchSelectionForTesting(inputs)
        }
        if let jevSelectionForTesting {
            var results: [JevTranscriptSelection] = []
            for input in inputs { results.append(try await jevSelectionForTesting(input)) }
            return results
        }
#endif
        guard hasJevAPIKey else {
            return inputs.map { JevTranscriptSelection(text: $0.original, outcome: .unavailable, confidence: nil) }
        }
        // 다른 앱의 자격증명은 재사용하지 않는다. 키 조회 실패도 전사 원문으로 복귀한다.
        let key = await Task.detached(priority: .userInitiated) {
            (try? JevAPIKeyStore.readAPIKey()) ?? ""
        }.value
        try Task.checkCancellation()
        return try await jevSelector.selectBatch(inputs, apiKey: key)
    }

    func preparedTranslationSourceText(
        _ sourceText: String,
        language: LanguageOption
    ) async throws -> String {
        guard usesLongSessionMode, !isUsingOpenAIRealtime else { return sourceText }
        if isUsingAppleTextTranslation, !appleTranslationOptions.protectedRanges(in: sourceText).isEmpty {
            return sourceText
        }

        let languageID = language.id
        let organizedSourceText = try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return TranscriptTextProcessor.organizeTranscript(sourceText, languageID: languageID)
        }.value
        guard !organizedSourceText.isEmpty else { return sourceText }
        return organizedSourceText
    }

    private func translationDebounceDelay(for sourceText: String) -> Int {
        if usesLongSessionMode {
            let sourceLength = sourceText.utf16.count
            if sourceLength >= Self.veryLargeTranscriptTranslationCharacterLimit {
                return 900
            }
            if sourceLength >= Self.largeTranscriptTranslationCharacterLimit {
                return 450
            }
        }

        guard translationBurstStartedAt != .distantPast else { return 45 }
        let burstAge = Date().timeIntervalSince(translationBurstStartedAt)
        return burstAge >= 0.45 ? 0 : 70
    }

    nonisolated static func isCompatibleLiveSource(current: String, requested: String) -> Bool {
        let currentText = current.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestedText = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedText.isEmpty else { return currentText.isEmpty }
        if currentText == requestedText || currentText.hasPrefix(requestedText) {
            return true
        }

        let normalizedCurrentText = currentText.replacingOccurrences(
            of: #"\s+"#,
            with: " ",
            options: .regularExpression
        )
        let normalizedRequestedText = requestedText.replacingOccurrences(
            of: #"\s+"#,
            with: " ",
            options: .regularExpression
        )
        return normalizedCurrentText == normalizedRequestedText
            || normalizedCurrentText.hasPrefix(normalizedRequestedText)
    }

    private func updateTranslation(
        _ translatedText: String,
        for line: CaptionLine,
        matching sourceText: String,
        finalizesRequest: Bool = true,
        appleIdentity: AppleTranslationRequestIdentity? = nil,
        request: TranslationRequest? = nil
    ) {
        if let request, !acceptsTranslationUpdates(for: request) { return }
        guard let index = lines.firstIndex(where: { $0.id == line.id }) else { return }
        let currentSourceText = lines[index].sourceText
        if let appleIdentity {
            guard let currentIdentity = appleTranslationLineIdentity(for: line.id),
                  appleRecognitionTranslationPolicy.acceptsTranslationResult(
                      request: appleIdentity,
                      current: currentIdentity
                  )
            else {
                if let request {
                    recordTranslationEvent("translation.discard", request: request)
                }
                if finalizesRequest, pendingTranslationSourceText == sourceText {
                    pendingTranslationSourceText = ""
                }
                return
            }
        }
        guard Self.isCompatibleLiveSource(current: currentSourceText, requested: sourceText) else {
            if let request {
                recordTranslationEvent("translation.discard", request: request)
            }
            if finalizesRequest, pendingTranslationSourceText == sourceText {
                pendingTranslationSourceText = ""
            }
            return
        }
        let organizedTranslatedText = Self.organizedTranslationSegment(
            translatedText,
            language: targetLanguage,
            options: isUsingAppleTextTranslation ? appleTranslationOptions : .init()
        )
        if finalizesRequest, pendingTranslationSourceText == sourceText {
            pendingTranslationSourceText = ""
        }
        if lines[index].translatedText == organizedTranslatedText,
           lines[index].translatedSourceText == sourceText,
           lines[index].isTranslationComplete == finalizesRequest {
            // 같은 progress/result로 화면과 저장 예약을 다시 만들지 않고 음성의 마지막 조각만 확정한다.
            if finalizesRequest {
                speakTranslatedDeltaIfNeeded(organizedTranslatedText, isFinal: true, appleLineID: appleIdentity?.lineID)
            }
            return
        }
        stageTranscriptForSave(
            isUsingGrokSTT ? grokSavedTranscriptText : isUsingNariSTT ? nariSavedTranscriptText : (isUsingAzureMAI ? azureSavedTranscriptText : (isUsingMetaScribe ? metaSavedTranscriptText : currentSourceText)),
            translatedText: organizedTranslatedText
        )

        lines[index] = CaptionLine(
            id: line.id,
            sourceText: currentSourceText,
            translatedText: organizedTranslatedText,
            translatedSourceText: sourceText,
            createdAt: line.createdAt,
            isFinal: lines[index].isFinal,
            isTranslationComplete: finalizesRequest,
            revision: lines[index].revision + 1,
            speakerLabel: lines[index].speakerLabel,
            usesLongSessionDisplay: usesLongSessionMode
        )

        if let punctuated = punctuatedDisplayByLine[line.id], punctuated.source == currentSourceText {
            lines[index].sourceDisplayText = punctuated.display
        }

        if let request {
            recordTranslationEvent("translation.apply", request: request)
            if activeTranslationRequest?.didApply == false {
                activeTranslationRequest?.didApply = true
                if isUsingLocalTranslation, let started = activeTranslationRequest?.startedAtUptime {
                    let now = ProcessInfo.processInfo.systemUptime
                    captionLatencyReadings.append(.init(recognitionMS: request.recognitionMS,
                        queueMS: max(0, (started - request.enqueuedAtUptime) * 1000),
                        translationFirstMS: max(0, (now - started) * 1000),
                        frameToTranslationMS: request.audioEndUptime.map { max(0, (now - $0) * 1000) }))
                    if captionLatencyReadings.count > 1000 { captionLatencyReadings.removeFirst(captionLatencyReadings.count - 1000) }
                }
                recordTranslationEvent("translation.first_apply", request: request, values: [
                    "since_queued_ms": max(0, (ProcessInfo.processInfo.systemUptime - request.enqueuedAtUptime) * 1_000)
                ])
            }
        }
        if isFloatingCaptionPresentationActive {
            updateFloatingTranslationPresentation(translatedText.trimmingCharacters(in: .whitespacesAndNewlines), sourceText: sourceText, identity: floatingIdentity(for: line.id))
        }
        speakTranslatedDeltaIfNeeded(organizedTranslatedText, isFinal: finalizesRequest, appleLineID: appleIdentity?.lineID)
    }

    private func appleTranslationLineIdentity(for lineID: UUID) -> AppleTranslationLineIdentity? {
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else { return nil }
        let line = lines[index]
        return AppleTranslationLineIdentity(
            lineID: line.id,
            sourceText: line.sourceText,
            segmentID: appleSpeechSegmentIDByLineID[line.id],
            revision: appleSpeechRevisionByLineID[line.id] ?? 0,
            isFinal: line.isFinal
        )
    }

    private func markTranslationUnavailable(_ message: String, for line: CaptionLine, matching sourceText: String) {
        guard let index = lines.firstIndex(where: { $0.id == line.id }) else {
            statusMessage = message
            return
        }
        let currentSourceText = lines[index].sourceText
        if isUsingLocalTranslation {
            if currentSourceText == sourceText, !lines[index].hasConfirmedTranslation {
                lines[index].isTranslationInterrupted = true
            }
            if pendingTranslationSourceText == sourceText { pendingTranslationSourceText = "" }
            statusMessage = message
            return
        }
        guard Self.isCompatibleLiveSource(current: currentSourceText, requested: sourceText) else {
            if lines[index].translatedText == AppText.translating {
                let line = lines[index]
                lines[index] = CaptionLine(
                    id: line.id,
                    sourceText: line.sourceText,
                    translatedText: message,
                    translatedSourceText: line.sourceText,
                    createdAt: line.createdAt,
                    isFinal: line.isFinal,
                    revision: line.revision + 1,
                    speakerLabel: line.speakerLabel,
                    usesLongSessionDisplay: usesLongSessionMode
                )
            }
            statusMessage = message
            return
        }

        let existingTranslation = lines[index].translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !existingTranslation.isEmpty, existingTranslation != AppText.translating {
            if pendingTranslationSourceText == sourceText {
                pendingTranslationSourceText = ""
            }
            statusMessage = message
            return
        }

        if pendingTranslationSourceText == sourceText {
            pendingTranslationSourceText = ""
        }

        lines[index] = CaptionLine(
            id: line.id,
            sourceText: currentSourceText,
            translatedText: message,
            translatedSourceText: sourceText,
            createdAt: line.createdAt,
            isFinal: line.isFinal,
            revision: lines[index].revision + 1,
            speakerLabel: lines[index].speakerLabel,
            usesLongSessionDisplay: usesLongSessionMode
        )
        updateFloatingTranslationPresentation(message, sourceText: sourceText, identity: floatingIdentity(for: line.id))
        statusMessage = message
    }

    func updateFloatingTranslationPresentation(_ translatedText: String, sourceText: String, identity: FloatingCaptionIdentity? = nil) {
        guard isFloatingCaptionPresentationActive else { return }
#if DEBUG
        floatingPresentationWorkCountForTesting += 1
#endif
        let displaySourceText = isUsingOpenAIRealtime
            ? realtimeFloatingCaptionText(from: sourceText)
            : sourceText
        let displayTranslatedText = isUsingOpenAIRealtime
            ? realtimeFloatingCaptionText(from: translatedText)
            : translatedText

        guard !displaySourceText.isEmpty,
              !displayTranslatedText.isEmpty,
              displayTranslatedText != AppText.translating
        else {
            return
        }

        if shouldUpdateFloatingTranslationDisplay(for: displaySourceText, identity: identity) {
            applyFloatingTranslationCandidate(displayTranslatedText, sourceText: displaySourceText, identity: identity)
            return
        }

        if shouldUpdateQueuedFloatingTranslationDisplay(for: displaySourceText, identity: identity) {
            floatingQueuedTranslationText = displayTranslatedText
            floatingQueuedTranslationSourceText = displaySourceText
            floatingQueuedTranslationIdentity = identity
            scheduleFloatingPresentationAdvance()
        }
    }

    /// Decides whether a translation for the currently presented source may
    /// replace the displayed one now or has to wait for the translation dwell.
    ///
    /// Extensions of the visible translation and translations that replace a
    /// stale (already-superseded) translation render immediately; every other
    /// rewrite is held so retranslations of a growing sentence do not flicker.
    private func applyFloatingTranslationCandidate(_ translatedText: String, sourceText: String, identity: FloatingCaptionIdentity?) {
        guard isFloatingCaptionPresentationActive else { return }
        let normalizedDisplayed = normalizedTranscriptForComparison(floatingDisplayTranslationText)
        let normalizedCandidate = normalizedTranscriptForComparison(translatedText)

        if floatingDisplayTranslationText.isEmpty || isFloatingTranslationDisplayStale {
            setFloatingDisplayTranslation(translatedText, sourceText: sourceText, resetsDwell: true, identity: identity)
            return
        }

        if normalizedDisplayed == normalizedCandidate {
            floatingDisplayTranslationText = translatedText
            floatingDisplayTranslationSourceText = sourceText
            floatingDisplayTranslationIdentity = identity
            recordFloatingTranslationHistory()
            clearQueuedFloatingTranslation()
            return
        }

        if isWholeTextPrefix(normalizedDisplayed, of: normalizedCandidate) {
            setFloatingDisplayTranslation(translatedText, sourceText: sourceText, resetsDwell: false, identity: identity)
            return
        }

        if canAdvanceFloatingTranslation() {
            setFloatingDisplayTranslation(translatedText, sourceText: sourceText, resetsDwell: true, identity: identity)
            return
        }

        floatingQueuedTranslationText = translatedText
        floatingQueuedTranslationSourceText = sourceText
        floatingQueuedTranslationIdentity = identity
        scheduleFloatingPresentationAdvance()
    }

    private func setFloatingDisplayTranslation(_ translatedText: String, sourceText: String, resetsDwell: Bool, identity: FloatingCaptionIdentity? = nil) {
        guard isFloatingCaptionPresentationActive else { return }
        if PipelineDiagnostics.isEnabled {
            PipelineDiagnostics.record("floating.translation", values: ["characters": Double(sourceText.count)])
        }
        let normalizedDisplayed = normalizedTranscriptForComparison(floatingDisplayTranslationText)
        let normalizedCandidate = normalizedTranscriptForComparison(translatedText)
        let unreadLength = max(
            0,
            normalizedCandidate.count - commonPrefixLength(normalizedDisplayed, normalizedCandidate)
        )

        floatingDisplayTranslationText = translatedText
        floatingDisplayTranslationSourceText = sourceText
        floatingDisplayTranslationIdentity = identity
        recordFloatingTranslationHistory()
        if resetsDwell {
            floatingTranslationPresentedAt = Date()
            floatingTranslationUnreadLength = unreadLength
        } else {
            floatingTranslationUnreadLength += unreadLength
        }
        clearQueuedFloatingTranslation()
        floatingTranslationHoldTask?.cancel()
        floatingTranslationHoldTask = nil
    }

    private func clearQueuedFloatingTranslation() {
        floatingQueuedTranslationText = ""
        floatingQueuedTranslationSourceText = ""
        floatingQueuedTranslationIdentity = nil
    }

    private func promoteQueuedFloatingTranslationIfPossible() {
        guard isFloatingCaptionPresentationActive, !floatingQueuedTranslationText.isEmpty else { return }
        guard shouldUpdateFloatingTranslationDisplay(for: floatingQueuedTranslationSourceText, identity: floatingQueuedTranslationIdentity) else {
            if floatingQueuedSourceText.isEmpty {
                clearQueuedFloatingTranslation()
            }
            return
        }

        guard floatingDisplayTranslationText.isEmpty
            || isFloatingTranslationDisplayStale
            || canAdvanceFloatingTranslation()
        else {
            return
        }

        setFloatingDisplayTranslation(
            floatingQueuedTranslationText,
            sourceText: floatingQueuedTranslationSourceText,
            resetsDwell: true,
            identity: floatingQueuedTranslationIdentity
        )
    }

    private func shouldUpdateFloatingTranslationDisplay(for sourceText: String, identity: FloatingCaptionIdentity?) -> Bool {
        if let identity, let presented = floatingPresentedSourceIdentity, identity != presented { return false }
        return translationSource(sourceText, matches: floatingPresentedSourceText)
    }

    private func shouldUpdateQueuedFloatingTranslationDisplay(for sourceText: String, identity: FloatingCaptionIdentity?) -> Bool {
        if let identity, let queued = floatingQueuedSourceIdentity, identity != queued { return false }
        return translationSource(sourceText, matches: floatingQueuedSourceText)
    }

    private func translationSource(_ sourceText: String, matches displaySourceText: String) -> Bool {
        guard !displaySourceText.isEmpty else { return false }

        if sourceText == displaySourceText || isWholeTextPrefix(sourceText, of: displaySourceText) {
            return true
        }

        let normalizedSourceText = normalizedTranscriptForComparison(sourceText)
        let normalizedDisplaySourceText = normalizedTranscriptForComparison(displaySourceText)
        if normalizedSourceText == normalizedDisplaySourceText
            || isWholeTextPrefix(normalizedSourceText, of: normalizedDisplaySourceText) {
            return true
        }

        let organizedDisplaySourceText = organizeTranscript(
            displaySourceText,
            language: sourceLanguage,
            appliesLint: false
        )
        let normalizedOrganizedDisplaySourceText = normalizedTranscriptForComparison(organizedDisplaySourceText)
        return normalizedSourceText == normalizedOrganizedDisplaySourceText
            || isWholeTextPrefix(normalizedSourceText, of: normalizedOrganizedDisplaySourceText)
    }

    private func translationDirection(recognizedLanguage: LanguageOption) -> (source: LanguageOption, target: LanguageOption) {
        (isUsingAppleSourceAutoDetection ? recognizedLanguage : sourceLanguage, targetLanguage)
    }

    private func speak(_ text: String) {
        // Compatibility with retained transcript scheduling code; no synthesis request or playback.
    }

    private func speakTranslatedDeltaIfNeeded(_ translatedText: String, isFinal: Bool = false, appleLineID: UUID? = nil) {
        guard isRunning, !isPaused, isDubbingEnabled else { return }
        guard !isUsingProviderRealtimeTranslation else { return }
        guard translatedText != AppText.translating else { return }

        if let text = unspokenTranslatedText(translatedText, isFinal: isFinal, appleLineID: appleLineID) {
            speak(text)
        }
    }

    private func unspokenTranslatedText(_ translatedText: String, isFinal: Bool, appleLineID: UUID?) -> String? {
        let unspokenText: String?
        if let appleLineID {
            if appleDubbingProgressByLineID[appleLineID] == nil {
                appleDubbingProgressByLineID[appleLineID] = DubbingSpeechProgress()
                appleDubbingLineOrder.append(appleLineID)
                while appleDubbingLineOrder.count > 8 {
                    appleDubbingProgressByLineID[appleDubbingLineOrder.removeFirst()] = nil
                }
            }
            unspokenText = appleDubbingProgressByLineID[appleLineID]?.unspokenText(
                from: translatedText, languageID: targetLanguage.id, isFinal: isFinal
            )
        } else {
            unspokenText = dubbingSpeechProgress.unspokenText(
                from: translatedText, languageID: targetLanguage.id, isFinal: isFinal
            )
        }
        return unspokenText
    }

    private func commonPrefixLength(_ lhs: String, _ rhs: String) -> Int {
        var length = 0
        for (leftCharacter, rightCharacter) in zip(lhs, rhs) {
            guard leftCharacter == rightCharacter else { break }
            length += 1
        }
        return length
    }

    private func resetDubbingProgress() {
        dubbingSpeechProgress.reset()
        appleDubbingProgressByLineID.removeAll()
        appleDubbingLineOrder.removeAll()
        stopSpeaking()
    }

    private func primeDubbingBaselineToCurrentTranslation() {
        dubbingSpeechProgress.prime(
            with: lines.last?.translatedText ?? "",
            languageID: targetLanguage.id
        )
    }

    private func stopSpeaking() {
        speechOutput.stop()
        geminiSpeechOutput.stop()
        maiSpeechOutput.stop()
        openAIRealtimeAudioOutput.stop()
    }

    private func applyTranslatedVoiceVolume() {
        speechOutput.setVolume(translatedVoiceVolume)
        geminiSpeechOutput.setVolume(translatedVoiceVolume)
        maiSpeechOutput.setVolume(translatedVoiceVolume)
        openAIRealtimeAudioOutput.setVolume(translatedVoiceVolume)
    }

    private static func clampedVolume(_ volume: Double, minimum: Double = 0) -> Double {
        min(max(volume, minimum), 1)
    }

    private func activeGeneration(
        for transcriber: LiveSpeechTranscriber,
        requiresRunning: Bool
    ) -> UInt64? {
        guard let generation = activeCaptionerGeneration else {
            // Presentation-policy tests and preview harnesses can intentionally
            // drive the delegate while manually owning `isRunning`. Production
            // starts always publish a captioner generation before setting it.
            guard requiresRunning,
                  isRunning,
                  pipelineLifecycle.phase == .stopped
            else {
                return nil
            }
            return pipelineLifecycle.generation
        }
        let isCurrentProducer = transcriber === self.transcriber
            || openAITranscriber.ownsDelegateProxy(transcriber)
        guard isCurrentProducer else { return nil }
        if requiresRunning {
            return pipelineLifecycle.acceptsSample(generation: generation) ? generation : nil
        }
        return pipelineLifecycle.isActive(generation: generation) ? generation : nil
    }

    private func activeGeneration(
        for service: GeminiLiveTranslationService,
        requiresRunning: Bool
    ) -> UInt64? {
        guard let generation = activeCaptionerGeneration else {
            guard requiresRunning,
                  isRunning,
                  pipelineLifecycle.phase == .stopped
            else {
                return nil
            }
            return pipelineLifecycle.generation
        }
        guard service === geminiLiveTranslator else {
            return nil
        }
        if requiresRunning {
            return pipelineLifecycle.acceptsSample(generation: generation) ? generation : nil
        }
        return pipelineLifecycle.isActive(generation: generation) ? generation : nil
    }

    private func activeGeneration(
        for service: MetaVoiceTranscribeService,
        requiresRunning: Bool
    ) -> UInt64? {
        guard let generation = activeCaptionerGeneration else {
            guard requiresRunning,
                  isRunning,
                  pipelineLifecycle.phase == .stopped
            else {
                return nil
            }
            return pipelineLifecycle.generation
        }
        guard service === metaVoiceTranscriber else { return nil }
        if requiresRunning {
            return pipelineLifecycle.acceptsSample(generation: generation) ? generation : nil
        }
        return pipelineLifecycle.isActive(generation: generation) ? generation : nil
    }

#if DEBUG
    func deliverAzureTranscriptForTesting(_ text: String, isFinal: Bool, generation: UInt64) {
        if isFinal { receiveAzureMAI(.success(text), service: azureMAITranscriber, generation: generation) }
        else { receiveAzureMAIPartial(text, service: azureMAITranscriber, generation: generation) }
    }

    func deliverNariTranscriptForTesting(_ update: NariTranscriptUpdate, generation: UInt64) {
        receiveNariTranscript(update, service: nariTranscriber, generation: generation)
    }

    func finishNariPipelineForTesting() {
        pipelineLifecycle.stop()
        finishPipeline(statusOverride: nil)
    }

    func drainNariTranslationsForTesting() async throws {
        try await drainNariTranslations()
    }

    func stopNariFromSystemMenuForTesting(generation: UInt64) {
        handleSystemAudioCaptureStoppedByUser(generation: generation)
    }

    func beginPermissionSuspendedStartForTesting() -> UInt64? {
        guard !isRunning, !isStarting else { return nil }

        invalidateCaptureStartAttempt()
        let configuration = currentStartConfiguration()
        let generation = pipelineLifecycle.beginStart(configuration: configuration)
        activeCaptureStartGeneration = generation
        isStarting = true
        statusMessage = AppText.checkingSpeechPermission
        captureStartTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.completeCaptureStartAttempt(generation: generation) }
            do {
                await withCheckedContinuation { continuation in
                    self.permissionSuspendedStartContinuations[generation] = continuation
                }
                self.permissionSuspendedStartContinuations[generation] = nil
                try self.validatePipelineStart(
                    generation: generation,
                    configuration: configuration
                )
            } catch let error as CancellationError {
                await self.handleCancelledCaptureStart(
                    generation: generation,
                    error: error
                )
            } catch {
                guard self.pipelineLifecycle.fail(generation: generation) else { return }
                self.isStarting = false
                self.isRunning = false
                self.stopCaptioners()
                await self.stopCapture()
                self.statusMessage = AppText.startFailed(error.localizedDescription)
            }
        }
        return generation
    }

    func resumePermissionSuspendedStartForTesting() {
        guard permissionSuspendedStartContinuations.count == 1,
              let generation = permissionSuspendedStartContinuations.keys.first
        else {
            return
        }
        resumePermissionSuspendedStartForTesting(generation: generation)
    }

    func resumePermissionSuspendedStartForTesting(generation: UInt64) {
        let continuation = permissionSuspendedStartContinuations.removeValue(forKey: generation)
        continuation?.resume()
    }

    var isPermissionSuspendedStartForTesting: Bool {
        !permissionSuspendedStartContinuations.isEmpty
    }

    func isPermissionSuspendedStartForTesting(generation: UInt64) -> Bool {
        permissionSuspendedStartContinuations[generation] != nil
    }

    func simulatePipelineStartConfigurationErrorForTesting(
        generation: UInt64
    ) async {
        await handlePipelineStartError(
            .configurationChanged,
            generation: generation
        )
    }

    func activateLiveCallbackPipelineForTesting() -> (
        generation: UInt64,
        transcriber: LiveSpeechTranscriber,
        openAITranscriber: OpenAIRealtimeTranscriber
    ) {
        pipelineLifecycle.stop()
        stopCaptioners()

        let configuration = currentStartConfiguration()
        let generation = pipelineLifecycle.beginStart(configuration: configuration)
        transcriber = LiveSpeechTranscriber()
        transcriber.delegate = self
        openAITranscriber = OpenAIRealtimeTranscriber()
        openAITranscriber.delegate = self
        configureOpenAITranscriptDelivery(for: openAITranscriber)
        activeCaptionerGeneration = generation
        _ = pipelineLifecycle.markRunning(
            generation: generation,
            currentConfiguration: configuration
        )
        isStarting = false
        isRunning = true
        if transcriptStartedAt == nil { transcriptStartedAt = .now }
        return (generation, transcriber, openAITranscriber)
    }

    func warmTranslationSessionForTesting() {
        warmTranslationSession()
    }

    var systemAudioCaptureForTesting: SystemAudioCapture {
        systemAudioCapture
    }

    func simulateSystemAudioStartFailureForTesting(_ error: Error) async -> UInt64? {
        guard !isRunning, !isStarting, audioInputSource == .systemAudio else {
            return nil
        }

        let configuration = currentStartConfiguration()
        let generation = pipelineLifecycle.beginStart(configuration: configuration)
        activeCaptureStartGeneration = generation
        isStarting = true
        statusMessage = AppText.startingCapture(for: .systemAudio)
        await handleCaptureStartFailure(
            error,
            generation: generation,
            configuration: configuration
        )
        completeCaptureStartAttempt(generation: generation)
        return generation
    }

    func deliverQwenCaptionForTesting(_ event: QwenCaptionEvent, generation: UInt64) {
        receiveQwenCaptionEvent(event, service: qwenTranslator, generation: generation)
    }

    @discardableResult
    func checkpointQwenTranscriptForTesting() -> Bool {
        checkpointPendingTranscriptSave()
    }

    func stopQwenFromSystemMenuForTesting(generation: UInt64) {
        handleSystemAudioCaptureStoppedByUser(generation: generation)
    }

    func finishQwenPipelineForTesting() {
        pipelineLifecycle.stop()
        finishPipeline(statusOverride: nil)
    }

    func deliverGrokTranscriptForTesting(_ update: GrokTranscriptUpdate, generation: UInt64) {
        receiveGrokTranscript(update, service: grokTranscriber, generation: generation)
    }

    func finishGrokPipelineForTesting() {
        pipelineLifecycle.stop()
        finishPipeline(statusOverride: nil)
    }

    func drainGrokTranslationsForTesting() async throws {
        try await drainGrokTranslations()
    }

    func stopGrokFromSystemMenuForTesting(generation: UInt64) {
        handleSystemAudioCaptureStoppedByUser(generation: generation)
    }

#endif
}

extension TranslationSessionStore: SystemAudioCaptureDelegate {
    nonisolated func systemAudioCapture(
        _ capture: SystemAudioCapture,
        didOutput sampleBuffer: CMSampleBuffer,
        generation: UInt64
    ) {
        audioSamplePipelineRegistry.append(sampleBuffer, generation: generation)
    }

    nonisolated func systemAudioCapture(
        _ capture: SystemAudioCapture,
        didReceiveAudioSampleCount count: Int,
        level: Float?,
        generation: UInt64
    ) {
        Task { @MainActor in
            guard capture === systemAudioCapture,
                  pipelineLifecycle.acceptsSample(generation: generation)
            else {
                return
            }
            audioSampleCount = count
            latestAudioLevel = level
            guard !isPaused else {
                captureStatusCopy = .paused
                return
            }
            if isRunning, lines.isEmpty {
                statusMessage = audioStatusMessage(sampleCount: count, level: level)
            }
            if let level, level < -50 {
                scheduleTranscriptCleanup()
            }
        }
    }

    nonisolated func systemAudioCapture(
        _ capture: SystemAudioCapture,
        didFail error: Error,
        generation: UInt64
    ) {
        Task { @MainActor in
            guard capture === systemAudioCapture else { return }
            handleFatalPipelineError(error, generation: generation)
        }
    }

    nonisolated func systemAudioCaptureDidStopByUser(
        _ capture: SystemAudioCapture,
        generation: UInt64
    ) {
        Task { @MainActor in
            guard capture === systemAudioCapture else { return }
            handleSystemAudioCaptureStoppedByUser(generation: generation)
        }
    }

    private func audioStatusMessage(sampleCount: Int, level: Float?) -> String {
        guard let level else {
            return AppText.receivingAudioWaiting(sampleCount: sampleCount, source: audioInputSource)
        }

        let roundedLevel = Int(level.rounded())
        if level < -55 {
            return AppText.receivingSilentAudio(
                sampleCount: sampleCount,
                level: roundedLevel,
                source: audioInputSource
            )
        }

        return AppText.receivingAudioTranscribing(
            sampleCount: sampleCount,
            level: roundedLevel,
            source: audioInputSource
        )
    }
}

extension TranslationSessionStore: MicrophoneAudioCaptureDelegate {
    nonisolated func microphoneAudioCapture(
        _ capture: MicrophoneAudioCapture,
        didOutput sampleBuffer: CMSampleBuffer,
        generation: UInt64
    ) {
        audioSamplePipelineRegistry.append(sampleBuffer, generation: generation)
    }

    nonisolated func microphoneAudioCapture(
        _ capture: MicrophoneAudioCapture,
        didReceiveAudioSampleCount count: Int,
        level: Float?,
        generation: UInt64
    ) {
        Task { @MainActor in
            guard capture === microphoneAudioCapture,
                  pipelineLifecycle.acceptsSample(generation: generation)
            else {
                return
            }
            audioSampleCount = count
            latestAudioLevel = level
            guard !isPaused else {
                captureStatusCopy = .paused
                return
            }
            if isRunning, lines.isEmpty {
                statusMessage = audioStatusMessage(sampleCount: count, level: level)
            }
            if let level, level < -50 {
                scheduleTranscriptCleanup()
            }
        }
    }

    nonisolated func microphoneAudioCapture(
        _ capture: MicrophoneAudioCapture,
        didFail error: Error,
        generation: UInt64
    ) {
        Task { @MainActor in
            guard capture === microphoneAudioCapture else { return }
            handleFatalPipelineError(error, generation: generation)
        }
    }
}

extension TranslationSessionStore: LiveSpeechTranscriberDelegate {
    nonisolated func liveSpeechTranscriber(
        _ transcriber: LiveSpeechTranscriber,
        didRecognize text: String,
        language: LanguageOption,
        confidence: Double
    ) {
        Task { @MainActor in
            if PipelineDiagnostics.isEnabled {
                PipelineDiagnostics.record("speech.received", values: ["characters": Double(text.count)])
            }
            guard activeGeneration(for: transcriber, requiresRunning: true) != nil else {
                return
            }
            enqueueRecognizedCaption(
                sourceText: text,
                recognizedLanguage: language,
                confidence: confidence
            )
        }
    }

    nonisolated func liveSpeechTranscriber(
        _ transcriber: LiveSpeechTranscriber,
        didRecognize text: String,
        language: LanguageOption,
        confidence: Double,
        metadata: AppleSpeechRecognitionMetadata
    ) {
        Task { @MainActor in
            if PipelineDiagnostics.isEnabled {
                let nowUptime = ProcessInfo.processInfo.systemUptime
                PipelineDiagnostics.record("speech.received", values: [
                    "characters": Double(text.count),
                    "final": metadata.isFinal ? 1 : 0,
                    "audio_start": metadata.audioStartSeconds,
                    "audio_end": metadata.audioEndSeconds,
                    "dispatch_ms": max(0, (nowUptime - metadata.emittedAtUptime) * 1_000)
                ])
            }
            guard activeGeneration(for: transcriber, requiresRunning: true) != nil else {
                return
            }
            enqueueRecognizedCaption(
                sourceText: text,
                recognizedLanguage: language,
                confidence: confidence,
                metadata: metadata
            )
        }
    }

    nonisolated func liveSpeechTranscriber(
        _ transcriber: LiveSpeechTranscriber,
        didTranslate text: String,
        language: LanguageOption,
        confidence: Double
    ) {
        Task { @MainActor in
            guard activeGeneration(for: transcriber, requiresRunning: true) != nil else {
                return
            }
            appendRealtimeTranslationOnly(text)
        }
    }

    nonisolated func liveSpeechTranscriber(
        _ transcriber: LiveSpeechTranscriber,
        didRecognizeSourceTranscript text: String,
        confidence: Double
    ) {
        Task { @MainActor in
            guard activeGeneration(for: transcriber, requiresRunning: true) != nil else {
                return
            }
            updateRealtimeTranslationSourceTranscript(text)
        }
    }

    nonisolated func liveSpeechTranscriber(
        _ transcriber: LiveSpeechTranscriber,
        didOutputAudioPCM16Base64 audio: String,
        sampleRate: Double
    ) {
        Task { @MainActor in
            guard activeGeneration(for: transcriber, requiresRunning: true) != nil,
                  isRunning,
                  !isPaused,
                  isDubbingEnabled,
                  openAITranslationModel.usesRealtimeAudioTranslation
            else {
                return
            }

            openAIRealtimeAudioOutput.playPCM16Base64(audio, sampleRate: sampleRate)
        }
    }

    nonisolated func liveSpeechTranscriber(_ transcriber: LiveSpeechTranscriber, didFail error: Error) {
        Task { @MainActor in
            guard let generation = activeGeneration(
                for: transcriber,
                requiresRunning: false
            ) else {
                return
            }
            handleFatalPipelineError(error, generation: generation)
        }
    }
}

extension TranslationSessionStore: GeminiLiveTranslationServiceDelegate {
    nonisolated func geminiLiveTranslationServiceDidCompleteTurn(_ service: GeminiLiveTranslationService) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil else { return }
            finishGeminiLiveTurn()
        }
    }

    nonisolated func geminiLiveTranslationService(
        _ service: GeminiLiveTranslationService,
        didReceiveInputTranscript text: String,
        languageCode _: String?,
        isFinal: Bool
    ) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil else {
                return
            }
            if isUsingGeminiTranscriptionMode {
                updateGeminiLiveTranscription(text, isFinal: isFinal)
            } else {
                updateGeminiLiveInputTranscript(text)
            }
        }
    }

    nonisolated func geminiLiveTranslationService(
        _ service: GeminiLiveTranslationService,
        didReceiveOutputTranscript text: String,
        languageCode _: String?
    ) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil else {
                return
            }
            updateGeminiLiveOutputTranscript(text)
        }
    }

    nonisolated func geminiLiveTranslationService(
        _ service: GeminiLiveTranslationService,
        didOutputAudioPCM16Base64 audio: String,
        sampleRate: Double
    ) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil,
                  isRunning,
                  !isPaused,
                  isDubbingEnabled,
                  isUsingGeminiTranslation
            else {
                return
            }

            openAIRealtimeAudioOutput.playPCM16Base64(audio, sampleRate: sampleRate)
        }
    }

    nonisolated func geminiLiveTranslationServiceDidInterruptOutputAudio(
        _ service: GeminiLiveTranslationService
    ) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil else {
                return
            }
            finishGeminiLiveTurn(interrupted: true)
            openAIRealtimeAudioOutput.stop()
        }
    }

    nonisolated func geminiLiveTranslationService(
        _ service: GeminiLiveTranslationService,
        didFail error: Error
    ) {
        Task { @MainActor in
            guard let generation = activeGeneration(
                for: service,
                requiresRunning: false
            ) else {
                return
            }
            handleFatalPipelineError(error, generation: generation)
        }
    }
}

extension TranslationSessionStore: MetaVoiceTranscribeServiceDelegate {
    nonisolated func metaVoiceTranscribeService(
        _ service: MetaVoiceTranscribeService,
        didStartTurn turnId: Int32
    ) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil else { return }
            startMetaTurn(turnId)
        }
    }

    nonisolated func metaVoiceTranscribeService(
        _ service: MetaVoiceTranscribeService,
        didReceivePartialTranscript text: String
    ) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil else { return }
            updateMetaPartialTranscript(text)
        }
    }

    nonisolated func metaVoiceTranscribeService(
        _ service: MetaVoiceTranscribeService,
        didLabelSpeaker label: String
    ) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil else { return }
            labelMetaSpeaker(label)
        }
    }

    nonisolated func metaVoiceTranscribeService(
        _ service: MetaVoiceTranscribeService,
        didCompleteTurn turnId: Int32,
        transcript: String
    ) {
        Task { @MainActor in
            guard activeGeneration(for: service, requiresRunning: true) != nil else { return }
            completeMetaTurn(turnId, transcript: transcript)
        }
    }

    nonisolated func metaVoiceTranscribeService(
        _ service: MetaVoiceTranscribeService,
        didFail error: Error
    ) {
        Task { @MainActor in
            guard let generation = activeGeneration(for: service, requiresRunning: false) else {
                return
            }
            handleFatalPipelineError(error, generation: generation)
        }
    }
}
