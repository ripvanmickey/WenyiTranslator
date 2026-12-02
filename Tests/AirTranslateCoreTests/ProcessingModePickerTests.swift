import Foundation
import Testing
@testable import AirTranslate

@Suite(.serialized)
@MainActor
struct ProcessingModePickerTests {
    private func withSession(preferences: [String: Any] = [:], _ body: (TranslationSessionStore) throws -> Void) throws {
        let name = "ProcessingModePickerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        for (key, value) in preferences { defaults.set(value, forKey: key) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let session = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
            settingsDefaults: defaults, transcriptsDirectoryURL: directory)
        setKeys(session, enabled: false)
        defer {
            session.isRunning = false
            session.isStarting = false
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        try body(session)
    }

    private func setKeys(_ session: TranslationSessionStore, enabled: Bool) {
        session.hasCloudflareAPIKey = enabled
        session.hasOpenAIAPIKey = enabled
        session.hasGeminiAPIKey = enabled
        session.hasMetaAPIKey = enabled
        session.hasAzureSpeechAPIKey = enabled
        session.hasNariAPIKey = enabled
        session.hasGrokAPIKey = enabled
        session.hasQwenAPIKey = enabled
    }

    @Test func localIndexAndCloudflareModesUseOnDeviceRecognition() {
        #expect(ProcessingEngine.allCases.filter(\.usesOnDeviceRecognition) == [.apple, .indexOnline, .cloudflare])
    }

    @Test func freshSettingsUseNemotronInLocalAndIndexModes() throws {
        try withSession { session in
            #expect(session.localRecognitionEngine == "nemotron")
            #expect(ProcessingEngine.indexOnline.select(in: session))
            #expect(session.localRecognitionEngine == "nemotron")

            session.localRecognitionEngine = "qwen"
            #expect(ProcessingEngine.apple.select(in: session))
            #expect(session.localRecognitionEngine == "qwen")
        }
    }

    @Test func savedNemotron30BRemainsSelectedWhenChangingTranslationModes() throws {
        try withSession(preferences: ["localRecognitionEngine": "nemotronTranscribe"]) { session in
            #expect(session.localRecognitionEngine == "nemotronTranscribe")
            #expect(session.recognitionEngineTitle.contains("30B"))
            #expect(ProcessingEngine.indexOnline.select(in: session))
            #expect(session.localRecognitionEngine == "nemotronTranscribe")
            #expect(ProcessingEngine.apple.select(in: session))
            #expect(session.localRecognitionEngine == "nemotronTranscribe")
            session.localRecognitionEngine = "nemotron"
            #expect(session.localRecognitionEngine == "nemotron")
        }
    }

    @Test func liveNemotron30BBlocksConcurrentLocalTranslationOnlyWhenUsed() throws {
        try withSession(preferences: ["localRecognitionEngine": "nemotronTranscribe"]) { session in
            session.sourceLanguage = .english
            session.targetLanguage = .korean
            session.enableLocalTranslation(true)
            #expect(session.hasLiveNemotronTranslationConflict)

            session.useLiveOutputMode(.transcription)
            #expect(!session.hasLiveNemotronTranslationConflict)
            session.useLiveOutputMode(.translation)
            #expect(session.hasLiveNemotronTranslationConflict)

            session.enableOnlineIndexTranslation()
            #expect(!session.hasLiveNemotronTranslationConflict)
            session.useCloudflareTranslation()
            #expect(!session.hasLiveNemotronTranslationConflict)
        }
    }

    @Test func openAITranscriptionTitleShowsCloudProviderWithNemotronConfigured() throws {
        try withSession { session in
            session.useOpenAIMode(.transcription)
            #expect(session.localRecognitionEngine == "nemotron")
            #expect(session.processingEngineTitle == ProcessingEngine.openAI.title)
        }
    }

    @Test func openAICanUseLocalASRAndTextTranslation() throws {
        try withSession { session in
            session.useOpenAIMode(.translation)
            session.localRecognitionEngine = "qwen"
            session.useOpenAIOnDeviceRecognition(true)
            #expect(ProcessingEngine.current(for: session) == .openAI)
            #expect(session.localRecognitionEngine == "qwen")
            #expect(session.openAITranslationModel == .gpt6Luna)
            #expect(!session.isUsingOpenAIRealtime)
            #expect(!session.isUsingProviderRealtimeTranslation)
            #expect(!session.isTranscribeOnlyMode)
            #expect(session.openAITranscriptionModel == .off)
            #expect(session.processingEngineTitle.contains("GPT-6 Luna"))
            #expect(session.startReadinessAssessment().issue == .openAIAPIKeyMissing)
            session.hasOpenAIAPIKey = true
            #expect(session.startReadinessAssessment().canStart)
            session.useOpenAIOnDeviceRecognition(false)
            #expect(session.isUsingGPTTranscriptionMode)
            #expect(session.openAITranslationModel.usesTextTranslation)
            #expect(!session.isTranscribeOnlyMode)
        }
    }

    @Test func openAILocalRecognitionRestoresAndCannotChangeDuringCapture() throws {
        try withSession(preferences: [
            "openAITranslationModelID": "gpt-4.1-mini",
            "whisperRecognitionEnabled": true,
            "nemotronRecognitionEnabled": true,
        ]) { session in
            #expect(session.openAITranslationModel == .gpt6Luna)
            #expect(session.localRecognitionEngine == "nemotron")
            #expect(!session.isUsingOpenAIRealtime)
            session.isRunning = true
            session.useOpenAIOnDeviceRecognition(false)
            #expect(session.openAITranslationModel == .gpt6Luna)
            session.isRunning = false
            session.isStarting = true
            session.useOpenAIOnDeviceRecognition(false)
            #expect(session.openAITranslationModel == .gpt6Luna)
        }
    }

    @Test func previouslySelectedAppleSpeechIsRestored() throws {
        guard PlatformSupport.supportsAppleSpeech else { return }
        try withSession(preferences: ["whisperRecognitionEnabled": false]) { session in
            #expect(session.localRecognitionEngine == "apple")
        }
    }

    @Test func retiredWhisperKitSelectionsRestoreNemotron() throws {
        for model in ["tiny", "base", "small"] {
            try withSession(preferences: [
                "whisperRecognitionEnabled": true,
                "nemotronRecognitionEnabled": false,
                "whisperModel": model,
                "whisperModelFolder": "/old/WhisperKit",
            ]) { session in
                #expect(session.localRecognitionEngine == "nemotron")
                #expect(session.usesManagedSpeechRecognition)
                session.localRecognitionEngine = "whisper"
                #expect(session.localRecognitionEngine == "nemotron")
            }
        }
    }

    @Test func restoresOnlySupportedLegacyQwenModel() throws {
        for (previousModel, expectedEngine) in [
            ("Qwen/Qwen3-ASR-1.7B", "nemotron"),
            ("Qwen/Qwen3-ASR-0.6B", "qwen"),
        ] {
            try withSession(preferences: [
                "whisperRecognitionEnabled": true,
                "nemotronRecognitionEnabled": true,
                "qwenASRModel": previousModel,
                "openAITranslationModelID": "gpt-6-luna",
            ]) { session in
                #expect(session.localRecognitionEngine == expectedEngine)
                #expect(session.openAITranslationModel == .gpt6Luna)
                session.localRecognitionEngine = "qwen"
                #expect(session.qwenASRModel == ManagedASRRuntime.qwenModelID)
            }
        }
    }

    @Test func savedEngineTakesPrecedenceOverLegacySwitches() throws {
        try withSession(preferences: [
            "localRecognitionEngine": "qwen",
            "whisperRecognitionEnabled": true,
            "multitalkerRecognitionEnabled": true,
        ]) { session in
            #expect(session.localRecognitionEngine == "qwen")
            #expect(session.qwenASRModel == ManagedASRRuntime.qwenModelID)
        }
    }

    @Test func retiredMultitalkerSelectionRestoresNemotron() throws {
        let previousPreferences: [[String: Any]] = [
            ["localRecognitionEngine": "multitalker"],
            ["whisperRecognitionEnabled": true, "multitalkerRecognitionEnabled": true],
        ]
        for preferences in previousPreferences {
            try withSession(preferences: preferences) { session in
                #expect(session.localRecognitionEngine == "nemotron")
                session.localRecognitionEngine = "multitalker"
                #expect(session.localRecognitionEngine == "nemotron")
            }
        }
    }

    @Test func nemotronWithAppleTranslationRequiresTranslationAssetsOnly() throws {
        guard PlatformSupport.supportsAppleSpeech else { return }
        try withSession { session in
            session.modelAvailabilityByModelID = [
                IntelligenceModel.appleSystem.id: .init(state: .downloadRequired, detail: ""),
                IntelligenceModel.appleSpeechOnly.id: .init(state: .downloadRequired, detail: ""),
                IntelligenceModel.appleOnDevice.id: .init(state: .installed, detail: ""),
            ]
            #expect(session.startReadinessAssessment().canStart)
        }
    }

    @Test func retiredGraniteSelectionRestoresNemotronWithoutChangingOnlineTranslation() throws {
        var configuration = LocalTranslationConfiguration()
        configuration.onlineIndex = true
        try withSession(preferences: [
            "whisperRecognitionEnabled": true,
            "nemotronRecognitionEnabled": true,
            "graniteRecognitionEnabled": true,
            "localTranslationConfiguration": try JSONEncoder().encode(configuration),
        ]) { session in
            #expect(session.localRecognitionEngine == "nemotron")
            #expect(session.qwenASRModel.isEmpty)
            #expect(ProcessingEngine.current(for: session) == .indexOnline)
        }
    }

    @Test func keyPresenceEnablesOnlyItsProvider() throws {
        try withSession { session in
            #expect(ProcessingEngine.allCases.filter { $0.canSelect(in: session) } == [.apple, .indexOnline])
            let providers: [(CredentialProvider, ReferenceWritableKeyPath<TranslationSessionStore, Bool>)] = [
                (.cloudflare, \.hasCloudflareAPIKey),
                (.openAI, \.hasOpenAIAPIKey), (.gemini, \.hasGeminiAPIKey),
                (.meta, \.hasMetaAPIKey), (.azure, \.hasAzureSpeechAPIKey),
                (.nari, \.hasNariAPIKey), (.grok, \.hasGrokAPIKey), (.qwen, \.hasQwenAPIKey),
            ]
            for (provider, keyPath) in providers {
                setKeys(session, enabled: false)
                session[keyPath: keyPath] = true
                for engine in ProcessingEngine.allCases {
                    let hasKey = engine.credentialProvider == nil || engine.credentialProvider == provider
                    #expect(engine.canSelect(in: session) == (engine.isAvailable && hasKey))
                }
            }
        }
    }

    @Test func missingKeysAndCaptureLockRejectSelection() throws {
        try withSession { session in
            for engine in ProcessingEngine.allCases where engine.credentialProvider != nil {
                #expect(!engine.select(in: session))
                #expect(ProcessingEngine.current(for: session) == .apple)
            }
            setKeys(session, enabled: true)
            session.useGrokSTTMode()
            for (running, starting, paused) in [(true, false, false), (false, true, false), (true, false, true)] {
                session.isRunning = running
                session.isStarting = starting
                session.isPaused = paused
                for engine in ProcessingEngine.allCases {
                    #expect(!engine.select(in: session))
                    #expect(ProcessingEngine.current(for: session) == .grok)
                }
            }
        }
    }

    @Test func enabledModesSwitchAndPreserveGeminiPreference() throws {
        try withSession { session in
            setKeys(session, enabled: true)
            session.useGeminiMode(.gemini35TranscribeLive)
            for engine in ProcessingEngine.selectableCases {
                #expect(engine.select(in: session))
                #expect(ProcessingEngine.current(for: session) == engine)
                if engine == .gemini {
                    #expect(session.geminiTranslationModel == .gemini35TranscribeLive)
                }
            }
            #expect(ProcessingEngine.apple.select(in: session))
            #expect(ProcessingEngine.current(for: session) == .apple)
        }
    }

    @Test func generalSettingsPermitSelectionWithoutAKeyAndRespectMediaLock() throws {
        try withSession { session in
            #expect(!ProcessingEngine.gemini.select(in: session))
            #expect(!ProcessingEngine.gemini.select(in: session, requiresAPIKey: false, isMediaActive: true))
            #expect(ProcessingEngine.current(for: session) == .apple)
            #expect(ProcessingEngine.gemini.select(in: session, requiresAPIKey: false))
            #expect(ProcessingEngine.current(for: session) == .gemini)
            #expect(!session.hasGeminiAPIKey)
        }
    }

    @Test func onlineIndexSwitchesIndependentlyOfLocalTranslation() throws {
        try withSession { session in
            var config = session.localTranslation
            config.enabled = false
            config.baseURL = "http://localhost:1235/v1"
            config.modelID = "index-translate-9b"
            session.localTranslation = config
            let recognition = session.recognitionEngineTitle

            #expect(ProcessingEngine.indexOnline.select(in: session))
            #expect(ProcessingEngine.current(for: session) == .indexOnline)
            #expect(session.isUsingLocalTranslation)
            #expect(session.localTranslation.activeModelID == LocalTranslationConfiguration.indexModelID)
            #expect(session.recognitionEngineTitle == recognition)
            session.useLiveOutputMode(.transcription)
            #expect(ProcessingEngine.current(for: session) == .indexOnline)
            #expect(!session.isUsingLocalTranslation)
            session.useLiveOutputMode(.translation)
            #expect(session.isUsingLocalTranslation)

            #expect(ProcessingEngine.apple.select(in: session))
            #expect(ProcessingEngine.current(for: session) == .apple)
            #expect(session.localTranslation == config)

            session.enableLocalTranslation(true)
            #expect(ProcessingEngine.indexOnline.select(in: session))
            #expect(ProcessingEngine.apple.select(in: session))
            #expect(session.isUsingLocalTranslation)
            #expect(session.localTranslation.activeModelID == config.modelID)
        }
    }

    @Test func sameModeDoesNotResetOutputPreferences() throws {
        try withSession { session in
            setKeys(session, enabled: true)
            session.useAppleDefaultMode()
            session.useTranscribeOnlyMode()
            #expect(ProcessingEngine.apple.select(in: session))
            #expect(session.isTranscribeOnlyMode)
            #expect(ProcessingEngine.grok.select(in: session))
            session.useTranslationMode()
            #expect(ProcessingEngine.grok.select(in: session))
            #expect(!session.isTranscribeOnlyMode)
        }
    }

    @Test func settingsRemainAccessibleWithoutKeysAndDuringCaptureWithoutSwitchingMode() throws {
        try withSession { session in
            session.useTranscribeOnlyMode()
            session.isStarting = true
            let source = session.sourceLanguage
            let target = session.targetLanguage
            let dubbing = session.isDubbingEnabled
            for engine in ProcessingEngine.selectableCases {
                engine.requestSettings(in: session)
                #expect(session.requestedSettingsCategoryID == (engine.credentialProvider == nil ? "general" : "apiKeys"))
                #expect(session.requestedAPIKeyProvider == engine.credentialProvider)
                #expect(ProcessingEngine.current(for: session) == .apple)
                #expect(session.isTranscribeOnlyMode)
                #expect(session.sourceLanguage == source && session.targetLanguage == target)
                #expect(session.isDubbingEnabled == dubbing)
            }
            session.requestAPIKeySettings()
            #expect(session.requestedAPIKeyProvider == nil)
        }
    }

    @Test func tooltipFollowsTheModelThatSelectingTheRowWillUse() throws {
        try withSession { session in
            let defaultNari = ProcessingEngine.nari.information(in: session)
            #expect(defaultNari.modelID == NariTranscriptionModel.qwen3ASRFast.rawValue)
            #expect(defaultNari.price.contains("0.12"))
            session.useNariSTTMode()
            session.nariTranscriptionModel = .qwen3ASR
            #expect(ProcessingEngine.nari.information(in: session).price.contains("0.06"))
            session.nariTranscriptionModel = .qwen3ASRFree
            let retired = ProcessingEngine.nari.information(in: session)
            #expect(!retired.price.contains("US$"))
            session.useAppleDefaultMode()
            #expect(ProcessingEngine.nari.information(in: session).modelID == defaultNari.modelID)

            session.useGeminiMode(.gemini35TranscribeLive)
            session.useAppleDefaultMode()
            let preferred = ProcessingEngine.gemini.information(in: session)
            #expect(preferred.modelID == GeminiTranslationModel.gemini35TranscribeLive.rawValue)
            #expect(preferred.price.contains("0.009"))
            #expect(ProcessingEngine.current(for: session) == .apple)
            #expect(session.requestedSettingsCategoryID == nil)
        }
    }

    @Test func tooltipPricesDistinguishStreamingEstimatesPromotionsAndRetiredModels() {
        #expect(ProcessingModeInfo.information(for: .grok).price.contains("0.20"))
        #expect(!ProcessingModeInfo.information(for: .grok).price.contains("0.10"))
        #expect(ProcessingModeInfo.information(for: .azure).price.contains("2026-12-31"))
        #expect(ProcessingModeInfo.information(for: .gemini).price.contains("0.0368"))
        for model in [NariTranscriptionModel.qwen3ASRFree, .qwen3ASRFastFree] {
            #expect(!ProcessingModeInfo.information(for: .nari, nariModel: model).price.contains("US$"))
        }
        for engine in ProcessingEngine.allCases {
            let info = ProcessingModeInfo.information(for: engine)
            #expect(info.tooltip.split(separator: "\n").count == 2)
        }
    }

}
