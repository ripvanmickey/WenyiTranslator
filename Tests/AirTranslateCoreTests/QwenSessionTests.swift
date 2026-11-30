import Foundation
import Security
import Testing
@testable import AirTranslate

@Suite(.serialized)
@MainActor
struct QwenSessionTests {
    private func withSession(_ body: (TranslationSessionStore, UserDefaults, URL) throws -> Void) throws {
        let name = "QwenSessionTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let session = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
            settingsDefaults: defaults, transcriptsDirectoryURL: directory)
        session.hasQwenAPIKey = false
        defer {
            session.finishQwenPipelineForTesting()
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        try body(session, defaults, directory)
    }

    @Test func defaultAndOtherProvidersArePreserved() throws {
        try withSession { session, _, _ in
            #expect(!session.isUsingQwenTranslation)
            #expect(ProcessingEngine.current(for: session) == .apple)
            session.hasQwenAPIKey = true
            for engine in ProcessingEngine.selectableCases where engine != .qwen {
                session.useQwenTranslationMode()
                #expect(session.isUsingProviderRealtimeTranslation && !session.isTranscribeOnlyMode)
                #expect(session.qwenTranslationModel.rawValue == "qwen3.8-livetranslate-flash-realtime")
                #expect(!session.isDubbingEnabled)
                session.hasCloudflareAPIKey = true
                session.hasOpenAIAPIKey = true
                session.hasGeminiAPIKey = true
                session.hasMetaAPIKey = true
                session.hasGrokAPIKey = true
                #expect(engine.select(in: session))
                #expect(!session.isUsingQwenTranslation)
                #expect(ProcessingEngine.current(for: session) == engine)
            }
        }
    }

    @Test func readinessRequiresKeyAndWorkspaceButNoAppleAssets() throws {
        try withSession { session, _, _ in
            session.useQwenTranslationMode()
            #expect(session.startReadinessAssessment().issue == .qwenConfigurationMissing)
            session.hasQwenAPIKey = true
            for value in ["", "https://host", "x.y", "a/b", "a?b", "x\n", "-abc", "abc-", String(repeating: "a", count: 64)] {
                session.qwenWorkspaceID = value
                #expect(!session.startReadinessAssessment().canStart)
            }
            session.qwenWorkspaceID = "workspace-example"
            #expect(session.startReadinessAssessment().canStart)
            session.useQuickTargetLanguage(session.sourceLanguage)
            #expect(session.targetLanguage == session.sourceLanguage)
            #expect(!session.isTranscribeOnlyMode)
        }
    }

    @Test func audio31ReadinessRequiresKeyButNotWorkspace() throws {
        try withSession { session, _, _ in
            session.useQwenTranslationMode()
            session.qwenTranslationModel = .audio31RealtimePlus
            session.qwenWorkspaceID = ""
            #expect(session.startReadinessAssessment().issue == .qwenConfigurationMissing)

            session.hasQwenAPIKey = true
            #expect(session.hasQwenConfiguration)
            #expect(session.startReadinessAssessment().canStart)
            session.useAppleDefaultMode()
            #expect(session.hasQwenConfiguration)
        }
    }

    @Test func settingsRestoreAndRealtimeVoiceStaysOff() throws {
        try withSession { session, defaults, directory in
            session.useQwenTranslationMode()
            session.qwenWorkspaceID = "workspace-example"
            session.targetLanguage = .korean
            session.audioInputSource = .microphone
            session.isDubbingEnabled = true
            session.useAppleDefaultMode()
            session.useQwenTranslationMode()
            #expect(!session.isDubbingEnabled)
            let restored = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
                settingsDefaults: defaults, transcriptsDirectoryURL: directory)
            #expect(restored.isUsingQwenTranslation)
            #expect(!restored.isUsingGemini && !restored.isUsingOpenAIRealtime && !restored.isUsingGrokSTT)
            #expect(restored.qwenWorkspaceID == "workspace-example")
            #expect(!restored.isDubbingEnabled)
            #expect(restored.targetLanguage == .korean)
            #expect(restored.audioInputSource == .microphone)
        }
    }

    @Test func realtimeModelPreferenceRestoresAndSurvivesModeSwitch() throws {
        try withSession { session, defaults, directory in
            session.hasQwenAPIKey = true
            session.useQwenTranslationMode()
            session.qwenTranslationModel = .audio31RealtimePlus
            session.useAppleDefaultMode()
            #expect(session.qwenTranslationModel == .off)
            #expect(session.preferredQwenModel == .audio31RealtimePlus)
            #expect(defaults.string(forKey: "preferredQwenTranslationModelID") == "qwen-audio-3.1-realtime-plus")
            session.useQwenTranslationMode()
            #expect(session.qwenTranslationModel == .audio31RealtimePlus)

            let restored = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] },
                settingsDefaults: defaults, transcriptsDirectoryURL: directory)
            #expect(restored.qwenTranslationModel == .audio31RealtimePlus)
            #expect(ProcessingModeInfo.information(for: .qwen, qwenModel: restored.qwenTranslationModel).modelID
                == "qwen-audio-3.1-realtime-plus")
        }
    }

    @Test(arguments: QwenTranslationModel.selectableCases)
    func macAudioKeepsLinkedTurnsInSourceOrderAndSavesBothTracks(_ model: QwenTranslationModel) throws {
        try withSession { session, _, directory in
            session.useQwenTranslationMode()
            session.qwenTranslationModel = model
            session.audioInputSource = .systemAudio
            session.isTranscriptPersistenceEnabled = true
            session.savedTranscriptContentMode = .originalAndTranslation
            session.savesTranscriptTimestamps = true
            let active = session.activateLiveCallbackPipelineForTesting()
            @MainActor func deliver(_ event: QwenCaptionEvent) {
                session.deliverQwenCaptionForTesting(event, generation: active.generation)
            }

            deliver(.sourceStarted("first"))
            deliver(.sourceStarted("second"))
            deliver(.source(id: "second", text: "質問があります。", update: .final))
            deliver(.link(inputID: "second", outputID: "answer-b"))
            deliver(.translation(id: "answer-b", text: "我有个问题。", update: .final))
            deliver(.translation(id: "answer-a", text: "谢", update: .delta))
            #expect(session.lines.map(\.translatedText) == ["我有个问题。"])
            deliver(.link(inputID: "first", outputID: "answer-a"))
            deliver(.source(id: "first", text: "ありが", update: .snapshot))
            deliver(.source(id: "first", text: "ありがとうございます", update: .snapshot))
            #expect(session.lines.first?.sourceText == "ありがとうございます")
            #expect(session.lines.first?.translatedText == "谢")
            deliver(.source(id: "first", text: "ありがとうございます。", update: .final))
            session.isPaused = true
            deliver(.translation(id: "answer-a", text: "谢谢。", update: .final))
            deliver(.source(id: "third", text: "ありがとうございます。", update: .final))
            deliver(.link(inputID: "third", outputID: "answer-c"))
            deliver(.translation(id: "answer-c", text: "谢谢。", update: .final))
            deliver(.translation(id: "unlinked", text: "不得并入其他发言。", update: .final))

            let originals = ["ありがとうございます。", "質問があります。", "ありがとうございます。"]
            let translations = ["谢谢。", "我有个问题。", "谢谢。"]
            #expect(session.lines.map(\.sourceText) == originals)
            #expect(session.lines.map(\.translatedText) == translations)
            #expect(session.lines.map(\.translatedSourceText) == originals)
            #expect(Set(session.lines.map(\.id)).count == 3)
            #expect(session.lines.allSatisfy { $0.isFinal && $0.hasConfirmedTranslation })

            session.finishQwenPipelineForTesting()
            deliver(.source(id: "stale", text: "stale", update: .final))
            #expect(session.lines.map(\.translatedText) == translations)
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            let sourceFile = try #require(files.first { $0.lastPathComponent.hasSuffix("_original.txt") })
            let translationFile = try #require(files.first { $0.lastPathComponent.hasSuffix("_translation.txt") })
            let sourceLines = try String(contentsOf: sourceFile, encoding: .utf8).split(whereSeparator: \.isNewline)
            let translationLines = try String(contentsOf: translationFile, encoding: .utf8).split(whereSeparator: \.isNewline)
            #expect(sourceLines.map { SavedTranscriptTimestamp.removingPrefix(from: String($0)) } == originals)
            #expect(translationLines.map { SavedTranscriptTimestamp.removingPrefix(from: String($0)) } == translations)
            #expect(sourceLines.map { $0.prefix(15) } == translationLines.map { $0.prefix(15) })
        }
    }

    @Test func reconnectCanReuseProviderIDsAndCancelledOutputStaysWithItsSource() throws {
        var turns = QwenCaptionTurns()
        let firstUpdate = turns.receive(.source(id: "same", text: "第一段", update: .final))
        let first = try #require(firstUpdate)
        #expect(turns.receive(.link(inputID: "same", outputID: "output")) == nil)
        _ = turns.receive(.translation(id: "output", text: "Interrupted", update: .delta))
        let cancelledUpdate = turns.receive(.cancelTranslation("output"))
        let cancelled = try #require(cancelledUpdate)
        #expect(cancelled.id == first.id)
        #expect(cancelled.translation.isFinal && cancelled.translation.text.isEmpty)
        #expect(cancelled.source.text == "第一段")
        turns.beginConnection()
        let nextUpdate = turns.receive(.source(id: "same", text: "第二段", update: .final))
        let next = try #require(nextUpdate)
        #expect(next.id != first.id)
        #expect(next.order > first.order)
        #expect(next.translation.text.isEmpty)
    }

    @Test func missingCredentialsDoNotEraseCaptionsAndSwitchClearsOwnFailure() throws {
        try withSession { session, _, _ in
            session.useQwenTranslationMode()
            let active = session.activateLiveCallbackPipelineForTesting()
            session.deliverQwenCaptionForTesting(.source(id: "turn", text: "keep", update: .final), generation: active.generation)
            session.finishQwenPipelineForTesting()
            session.start()
            #expect(!session.isStarting && !session.isRunning)
            #expect(session.lines.last?.sourceText == "keep")
            #expect(session.captureStartRecoveryAction == .apiKeys)
            session.useAppleDefaultMode()
            #expect(session.captureStartFailureMessage == nil)
        }
    }

    @Test func systemCaptureStopDrainsBeforeInvalidatingGeneration() throws {
        try withSession { session, _, _ in
            session.useQwenTranslationMode()
            let active = session.activateLiveCallbackPipelineForTesting()
            session.stopQwenFromSystemMenuForTesting(generation: active.generation)
            #expect(session.isFinishingQwenTranslation && session.isRunning)
            session.deliverQwenCaptionForTesting(.source(id: "turn", text: "last", update: .final), generation: active.generation)
            session.deliverQwenCaptionForTesting(.link(inputID: "turn", outputID: "answer"), generation: active.generation)
            session.deliverQwenCaptionForTesting(.translation(id: "answer", text: "마지막", update: .final), generation: active.generation)
            #expect(session.lines.last?.translatedText == "마지막")
        }
    }

    @Test func emptyFinalRetractsPartialFromCaptionOverlayAndPendingSave() throws {
        try withSession { session, _, directory in
            session.setFloatingCaptionPresentationActive(true)
            session.useQwenTranslationMode()
            session.isTranscriptPersistenceEnabled = true
            let active = session.activateLiveCallbackPipelineForTesting()
            session.deliverQwenCaptionForTesting(.source(id: "turn", text: "wrong", update: .delta), generation: active.generation)
            #expect(!session.floatingSourceText.isEmpty)
            #expect(!session.checkpointQwenTranscriptForTesting())
            session.deliverQwenCaptionForTesting(.source(id: "turn", text: "", update: .final), generation: active.generation)
            #expect(session.lines.isEmpty)
            #expect(session.floatingSourceText.isEmpty && session.floatingTranslationText.isEmpty)
            session.finishQwenPipelineForTesting()
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            #expect(files.filter { $0.pathExtension == "txt" }.isEmpty)
        }
    }

    @Test func keyPresenceNeverReadsSecretAndValidationRejectsHeaderInjection() throws {
        let query = QwenAPIKeyStore.presenceQuery()
        #expect(query[kSecAttrService as String] as? String == "AirTranslate.Qwen")
        #expect(query[kSecReturnData as String] == nil)
        #expect(query[kSecUseAuthenticationUI as String] as? String == kSecUseAuthenticationUISkip as String)
        #expect(try QwenAPIKeyStore.normalizedAPIKey(" test-placeholder ") == "test-placeholder")
        for value in ["", "a b", "test\r\nheader", "test\u{0}value"] {
            #expect(throws: QwenAPIKeyStoreError.self) { try QwenAPIKeyStore.normalizedAPIKey(value) }
        }
    }
}
