import Foundation
import Testing
@testable import AirTranslate

@Suite(.serialized)
@MainActor
struct OpenAIUnifiedModeTests {
    private let japanese = LanguageOption(id: "ja-JP", title: "Japanese", locale: Locale(identifier: "ja-JP"))
    private func withSession(seed: [String: Any] = [:], usesOpenAILiveByDefault: Bool = false,
                             _ body: (TranslationSessionStore, UserDefaults, URL) throws -> Void) throws {
        let name = "OpenAIUnifiedModeTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (key, value) in seed { defaults.set(value, forKey: key) }
        let session = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
            settingsDefaults: defaults, transcriptsDirectoryURL: directory, usesOpenAILiveByDefault: usesOpenAILiveByDefault)
        session.hasOpenAIAPIKey = true
        defer {
            session.isRunning = false
            session.isStarting = false
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        try body(session, defaults, directory)
    }

    @Test func oneProviderSwitchesModelsAndPricesWithoutFallingBackToApple() throws {
        try withSession { session, _, _ in
            #expect(ProcessingEngine.allCases.filter { $0.credentialProvider == .openAI } == [.openAI])
            #expect(ProcessingEngine.openAI.select(in: session))
            #expect(session.openAITranscriptionModel == .gptLiveTranscribe)
            #expect(session.openAITranslationModel.usesTextTranslation)
            #expect(ProcessingEngine.openAI.information(in: session).price.contains("0.017"))
            session.useLiveOutputMode(.transcription)
            #expect(ProcessingEngine.current(for: session) == .openAI)
            #expect(session.openAITranscriptionModel == .gptLiveTranscribe)
            #expect(session.openAITranslationModel == .off)
            #expect(session.isTranscribeOnlyMode && !session.isDubbingEnabled)
            #expect(ProcessingEngine.openAI.information(in: session).price.contains("0.017"))
            session.useLiveOutputMode(.translation)
            #expect(ProcessingEngine.current(for: session) == .openAI)
            #expect(session.openAITranscriptionModel == .gptLiveTranscribe)
            #expect(session.openAITranslationModel.usesTextTranslation)
            #expect(!session.isTranscribeOnlyMode)
        }
    }

    @Test func firstLaunchDefaultsToCloudASRAndTextTranslationAndKeepsSavedMode() throws {
        try withSession(usesOpenAILiveByDefault: true) { session, defaults, directory in
            #expect(session.isUsingGPTTranscriptionMode)
            #expect(session.openAITranslationModel.usesTextTranslation)
            #expect(!session.isTranscribeOnlyMode)
            session.hasOpenAIAPIKey = false
            #expect(session.startReadinessAssessment().issue == .openAIAPIKeyMissing)
            session.hasOpenAIAPIKey = true
            #expect(session.startReadinessAssessment().canStart)
            session.audioInputSource = .microphone
            #expect(session.startReadinessAssessment().canStart)
            let restored = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
                settingsDefaults: defaults, transcriptsDirectoryURL: directory, usesOpenAILiveByDefault: true)
            #expect(restored.isUsingGPTTranscriptionMode && !restored.isTranscribeOnlyMode)
            #expect(restored.openAITranslationModel.usesTextTranslation)
            session.useAppleDefaultMode()
            let local = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
                settingsDefaults: defaults, transcriptsDirectoryURL: directory, usesOpenAILiveByDefault: true)
            #expect(ProcessingEngine.current(for: local) == .apple)
        }
    }

    @Test func internalRoundTripPreservesLanguageAndCaptionPreferences() throws {
        try withSession { session, _, _ in
            session.useOpenAIMode(.translation)
            session.targetLanguage = japanese
            session.floatingCaptionDisplayMode = .originalAndTranslation
            session.useOpenAIMode(.transcription)
            #expect(session.floatingCaptionDisplayMode == .original)
            session.sourceLanguage = .korean
            #expect(session.targetLanguage == japanese)
            session.useOpenAIMode(.translation)
            #expect(session.targetLanguage == japanese)
            #expect(session.floatingCaptionDisplayMode == .originalAndTranslation)
        }
    }

    @Test func lastOutputSurvivesProviderChangeAndRelaunch() throws {
        try withSession { session, defaults, directory in
            session.useOpenAIMode(.transcription)
            session.useAppleDefaultMode()
            #expect(session.preferredOpenAIOutputMode == .transcription)
            #expect(ProcessingEngine.openAI.information(in: session).modelID == "gpt-live-transcribe")
            let restored = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
                settingsDefaults: defaults, transcriptsDirectoryURL: directory)
            #expect(ProcessingEngine.current(for: restored) == .apple)
            restored.useOpenAIMode()
            #expect(restored.isUsingGPTTranscriptionMode)
            #expect(restored.preferredOpenAIOutputMode == .transcription)
        }
    }

    @Test func legacyTranscriptionRestoresWithoutNewPreferenceKey() throws {
        try withSession(seed: [
            "openAITranscriptionModelID": "gpt-live-transcribe",
            "openAITranslationModelID": "off",
            "selectedModelID": "apple-speech-only",
            "sourceLanguageID": LanguageOption.english.id,
            "targetLanguageID": japanese.id,
            "providerVoiceOutputEnabled": false,
        ]) { session, _, _ in
            #expect(ProcessingEngine.current(for: session) == .openAI)
            #expect(session.openAIOutputMode == .transcription)
            #expect(session.preferredOpenAIOutputMode == .transcription)
            #expect(session.targetLanguage == japanese)
            session.useOpenAIMode(.translation)
            #expect(session.targetLanguage == japanese)
            #expect(!session.isDubbingEnabled)
        }
    }

    @Test func transcriptionRelaunchKeepsHiddenTranslationSettings() throws {
        try withSession { session, defaults, directory in
            session.useOpenAIMode(.translation)
            session.targetLanguage = japanese
            session.isDubbingEnabled = false
            session.useOpenAIMode(.transcription)
            session.sourceLanguage = .korean
            let restored = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
                settingsDefaults: defaults, transcriptsDirectoryURL: directory)
            #expect(restored.isUsingGPTTranscriptionMode)
            #expect(restored.targetLanguage == japanese)
            restored.useOpenAIMode(.translation)
            #expect(restored.targetLanguage == japanese)
            #expect(!restored.isDubbingEnabled)
        }
    }

    @Test func implicitSelectionKeepsTheActiveOutputAfterLegacyHelper() throws {
        try withSession { session, _, _ in
            session.useOpenAIMode(.transcription)
            session.useTranslationMode()
            #expect(session.isUsingGPTTranscriptionMode && !session.isTranscribeOnlyMode)
            session.useOpenAIMode()
            #expect(session.isUsingGPTTranscriptionMode && !session.isTranscribeOnlyMode)
            #expect(session.preferredOpenAIOutputMode == .translation)
            session.useAppleDefaultMode()
            session.useOpenAIMode()
            #expect(session.isUsingGPTTranscriptionMode && !session.isTranscribeOnlyMode)
        }
    }

    @Test func captureLockAndReselectionPreserveCurrentConfiguration() throws {
        try withSession { session, _, _ in
            session.useOpenAIMode(.translation)
            session.isDubbingEnabled = false
            session.targetLanguage = japanese
            session.useOpenAIMode(.translation)
            #expect(!session.isDubbingEnabled && session.targetLanguage == japanese)
            for (running, starting, paused) in [(true, false, false), (false, true, false), (true, false, true)] {
                session.isRunning = running
                session.isStarting = starting
                session.isPaused = paused
                session.useOpenAIMode(.transcription)
                session.useLiveOutputMode(.transcription)
                #expect(session.isUsingGPTTranscriptionMode && !session.isTranscribeOnlyMode)
                #expect(session.preferredOpenAIOutputMode == .translation)
            }
            session.isRunning = false
            session.isStarting = false
            session.isPaused = false
            session.useOpenAIMode(.transcription)
            #expect(ProcessingEngine.openAI.select(in: session))
            #expect(session.isUsingGPTTranscriptionMode)
        }
    }
}
