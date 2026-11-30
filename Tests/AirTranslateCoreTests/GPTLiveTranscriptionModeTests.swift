import Foundation
import Testing
@testable import AirTranslate
import AirTranslateCore

private final class GPTLiveTranscriptionRecorder: LiveSpeechTranscriberDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let transcriptSignal = DispatchSemaphore(value: 0)
    private var storedTranscripts: [String] = []
    private var storedErrors: [Error] = []

    var transcripts: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storedTranscripts
    }

    var errors: [Error] {
        lock.lock()
        defer { lock.unlock() }
        return storedErrors
    }

    func liveSpeechTranscriber(
        _ transcriber: LiveSpeechTranscriber,
        didRecognize text: String,
        language: LanguageOption,
        confidence: Double
    ) {
        lock.lock()
        storedTranscripts.append(text)
        lock.unlock()
        transcriptSignal.signal()
    }

    func liveSpeechTranscriber(_ transcriber: LiveSpeechTranscriber, didFail error: Error) {
        lock.lock()
        storedErrors.append(error)
        lock.unlock()
    }

    func waitForNextTranscript() async -> Bool {
        await waitForSignal(transcriptSignal)
    }
}

private func waitForSignal(_ semaphore: DispatchSemaphore) async -> Bool {
    await withCheckedContinuation { continuation in
        DispatchQueue.global().async {
            continuation.resume(
                returning: semaphore.wait(timeout: .now() + 1) == .success
            )
        }
    }
}

private final class RealtimeTranscriptDeliveryPause: @unchecked Sendable {
    private let didPause = DispatchSemaphore(value: 0)
    private let mayResume = DispatchSemaphore(value: 0)

    func pause() {
        didPause.signal()
        mayResume.wait()
    }

    func waitUntilPaused() async -> Bool {
        await waitForSignal(didPause)
    }

    func resume() {
        mayResume.signal()
    }
}

@Suite(.serialized)
struct GPTLiveTranscriptionModeTests {
    @Test
    func liveTranscriptionModelHasCanonicalRawValue() {
        #expect(OpenAIRealtimeTranscriptionModel.gptLiveTranscribe.rawValue == "gpt-live-transcribe")
        #expect(OpenAIRealtimeTranscriptionModel.gptLiveTranscribe.isEnabled)
    }

    @Test
    func transcriptionSessionUsesCanonicalLiveTranscriptionContract() throws {
        let data = try OpenAIRealtimeTranscriber.transcriptionSessionUpdateData(
            language: .korean,
            modelID: OpenAIRealtimeTranscriptionModel.gptLiveTranscribe.rawValue,
            videoContext: VideoTranscriptionContext(
                title: "BMW iX3", summary: "A vehicle review", keywords: ["BMW", "bZ4X"]
            )
        )
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let session = try #require(object["session"] as? [String: Any])
        let audio = try #require(session["audio"] as? [String: Any])
        let input = try #require(audio["input"] as? [String: Any])
        let format = try #require(input["format"] as? [String: Any])
        let transcription = try #require(input["transcription"] as? [String: Any])

        #expect(session["type"] as? String == "transcription")
        #expect(format["type"] as? String == "audio/pcm")
        #expect(format["rate"] as? Int == 24_000)
        #expect(input["turn_detection"] is NSNull)
        #expect(transcription["model"] as? String == "gpt-live-transcribe")
        #expect(transcription["languages"] as? [String] == ["ko"])
        #expect(transcription["language"] == nil)
        #expect(transcription["delay"] as? String == "low")
        #expect((transcription["prompt"] as? String)?.contains("BMW iX3") == true)
        #expect((transcription["prompt"] as? String)?.contains("A vehicle review") == true)
        #expect(transcription["keywords"] as? [String] == ["BMW", "bZ4X"])
    }

    @Test
    func clientCommitsSpeechAndClearsSustainedSilence() {
        var detector = OpenAILiveTurnDetector(sampleRate: 24_000)
        let spokenAudio = Data(repeating: 16, count: 3_840)
        let silence = Data(repeating: 0, count: 3_840)

        #expect(detector.append(spokenAudio) == nil)
        for _ in 0..<3 { #expect(detector.append(silence) == nil) }
        #expect(detector.append(silence) == .commit)
        for _ in 0..<31 { #expect(detector.append(silence) == nil) }
        #expect(detector.append(silence) == .clear)
        #expect(detector.append(spokenAudio) == nil)
        #expect(detector.append(spokenAudio) == nil)
        #expect(detector.finish() == .commit)
        #expect(detector.finish() == nil)
    }

    @Test
    func whisperDisablesVADAndTranslationOnlySendsSupportedConfiguration() throws {
        let whisper = try OpenAIRealtimeTranscriber.transcriptionSessionUpdateData(
            language: .korean, modelID: OpenAIRealtimeTranscriptionModel.gptRealtimeWhisper.rawValue)
        let object = try #require(JSONSerialization.jsonObject(with: whisper) as? [String: Any])
        let session = try #require(object["session"] as? [String: Any])
        let audio = try #require(session["audio"] as? [String: Any])
        let input = try #require(audio["input"] as? [String: Any])
        let transcription = try #require(input["transcription"] as? [String: Any])
        #expect(input["turn_detection"] is NSNull)
        #expect(transcription["language"] as? String == "ko")
        #expect(transcription["languages"] == nil)
        #expect(transcription["delay"] as? String == "low")

        let translated = try OpenAIRealtimeTranscriber.translationSessionUpdateData(language: .korean)
        let translationObject = try #require(JSONSerialization.jsonObject(with: translated) as? [String: Any])
        let translationSession = try #require(translationObject["session"] as? [String: Any])
        let translationAudio = try #require(translationSession["audio"] as? [String: Any])
        let translationInput = try #require(translationAudio["input"] as? [String: Any])
        let output = try #require(translationAudio["output"] as? [String: Any])
        #expect(translationInput["turn_detection"] == nil)
        #expect(translationInput["format"] == nil)
        #expect(output["language"] as? String == "ko")
    }

    @Test
    func interleavedTranscriptionItemsKeepIndependentBuffers() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"one","previous_item_id":null}"#
        )
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"two","previous_item_id":"one"}"#
        )
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"one","delta":"Hello "}"#)
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"two","delta":"Good "}"#)
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"one","transcript":"Hello one"}"#)
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"two","transcript":"Good two"}"#)

        #expect(recorder.transcripts.suffix(2) == ["Hello one", "Good two"])
        #expect(!recorder.transcripts.contains(where: { $0.contains("Hello") && $0.contains("Good") }))
    }

    @Test
    func reverseCompletionUsesCommittedItemOrder() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"one","previous_item_id":null}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.created","previous_item_id":"one","item":{"id":"assistant","role":"assistant","content":[{"type":"output_text"}]}}"#
        )
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"two","previous_item_id":"assistant"}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"two","transcript":"Second"}"#
        )

        #expect(recorder.transcripts.isEmpty)

        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"one","transcript":"First"}"#
        )

        #expect(recorder.transcripts == ["First", "Second"])
    }

    @Test
    func completionBeforeLifecycleMetadataWaitsForCausalOrder() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"two","transcript":"Second"}"#
        )
        #expect(recorder.transcripts.isEmpty)

        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"one","previous_item_id":null}"#
        )
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"two","previous_item_id":"one"}"#
        )
        #expect(recorder.transcripts.isEmpty)

        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"one","transcript":"First"}"#
        )

        #expect(recorder.transcripts == ["First", "Second"])
    }

    @Test
    func orphanTerminalRecoversAfterBoundedMetadataGrace() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"orphan","transcript":"Recovered"}"#
        )
        for index in 0..<8 {
            transcriber.handleEventText(
                #"{"type":"conversation.item.created","item":{"id":"metadata-\#(index)","role":"assistant","content":[{"type":"output_text"}]}}"#
            )
        }

        #expect(recorder.transcripts == ["Recovered"])
        #expect(transcriber.trackedRealtimeTimelineItemCount == 0)
    }

    @Test
    func orphanTerminalRecoversAfterElapsedMetadataGrace() async throws {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"orphan","transcript":"Final caption"}"#
        )
        #expect(recorder.transcripts.isEmpty)

        #expect(await recorder.waitForNextTranscript())

        #expect(recorder.transcripts == ["Final caption"])
        #expect(transcriber.trackedRealtimeTimelineItemCount == 0)
    }

    @Test
    func terminalWithMissingPredecessorRecoversAfterElapsedMetadataGrace() async throws {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"last","previous_item_id":"missing"}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"last","transcript":"Last caption"}"#
        )
        #expect(recorder.transcripts.isEmpty)

        #expect(await recorder.waitForNextTranscript())

        #expect(recorder.transcripts == ["Last caption"])
        #expect(transcriber.trackedRealtimeTimelineItemCount == 0)
    }

    @Test
    func immediateStopFlushesTerminalWithoutLateDuplicate() async throws {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"last","transcript":"Final caption"}"#
        )
        #expect(recorder.transcripts.isEmpty)

        transcriber.stop()
        #expect(recorder.transcripts == ["Final caption"])

        try await Task.sleep(for: .milliseconds(150))
        #expect(recorder.transcripts == ["Final caption"])
    }

    @Test
    func stopAtomicallyClaimsRegisteredTerminalPausedAfterDrain() async {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        let deliveryPause = RealtimeTranscriptDeliveryPause()
        transcriber.delegate = recorder
        transcriber.onRealtimeTranscriptsQueuedForDeliveryForTesting = {
            deliveryPause.pause()
        }
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"last","previous_item_id":null}"#
        )

        let completionTask = Task.detached {
            transcriber.handleEventText(
                #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"last","transcript":"Registered final"}"#
            )
        }
        let reachedDrain = await deliveryPause.waitUntilPaused()
        transcriber.stop()
        deliveryPause.resume()
        await completionTask.value

        #expect(reachedDrain)
        #expect(recorder.transcripts == ["Registered final"])
    }

    @Test
    func stopAtomicallyClaimsTerminalPausedAfterDelayedDrain() async throws {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        let deliveryPause = RealtimeTranscriptDeliveryPause()
        transcriber.delegate = recorder
        transcriber.onRealtimeTranscriptsQueuedForDeliveryForTesting = {
            deliveryPause.pause()
        }
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"last","transcript":"Delayed final"}"#
        )

        let reachedDrain = await deliveryPause.waitUntilPaused()
        transcriber.stop()
        deliveryPause.resume()
        try await Task.sleep(for: .milliseconds(150))

        #expect(reachedDrain)
        #expect(recorder.transcripts == ["Delayed final"])
    }

    @Test
    func staleCompletionPausedAfterValidationCannotMutateNextGeneration() async {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        let validationPause = RealtimeTranscriptDeliveryPause()
        transcriber.delegate = recorder
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"stale","previous_item_id":null}"#
        )
        let retiredGeneration = transcriber.currentConnectionGeneration
        transcriber.onRealtimeEventValidatedBeforeMutationForTesting = {
            validationPause.pause()
        }

        let staleEventTask = Task.detached {
            transcriber.handleEventText(
                #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"stale","transcript":"Stale final"}"#,
                generation: retiredGeneration
            )
        }
        let reachedValidation = await validationPause.waitUntilPaused()
        transcriber.stop()
        transcriber.onRealtimeEventValidatedBeforeMutationForTesting = nil
        validationPause.resume()
        await staleEventTask.value

        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"fresh","previous_item_id":null}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"fresh","transcript":"Fresh final"}"#
        )

        #expect(reachedValidation)
        #expect(recorder.transcripts == ["Fresh final"])
    }

    @Test
    func itemIDLessCompletionQueuedAtomicallyBeforeConcurrentStop() async {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        let mutationPause = RealtimeTranscriptDeliveryPause()
        let stopStarted = DispatchSemaphore(value: 0)
        transcriber.delegate = recorder
        transcriber.onRealtimeTimelineMutationValidatedForTesting = {
            mutationPause.pause()
        }

        let completionTask = Task.detached {
            transcriber.handleEventText(
                #"{"type":"conversation.item.input_audio_transcription.completed","transcript":"Itemless final"}"#
            )
        }
        let reachedMutation = await mutationPause.waitUntilPaused()
        let stopTask = Task.detached {
            stopStarted.signal()
            transcriber.stop()
        }
        let didStartStop = await waitForSignal(stopStarted)
        await Task.yield()
        mutationPause.resume()
        await completionTask.value
        await stopTask.value

        #expect(reachedMutation)
        #expect(didStartStop)
        #expect(recorder.transcripts == ["Itemless final"])
    }

    @Test
    func linkedAndUnlinkedItemsUseStableTopologicalOrder() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"child","transcript":"Child"}"#
        )
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"unlinked","previous_item_id":null}"#
        )
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"root","previous_item_id":null}"#
        )
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"child","previous_item_id":"root"}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"root","transcript":"Root"}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"unlinked","transcript":"Unlinked"}"#
        )

        #expect(recorder.transcripts == ["Unlinked", "Root", "Child"])
    }

    @Test
    func longTimelineKeepsOnlyBoundedPendingState() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        var previousItemID: String?
        for index in 0..<2_000 {
            let itemID = "item-\(index)"
            let previousJSON = previousItemID.map { "\"\($0)\"" } ?? "null"
            transcriber.handleEventText(
                #"{"type":"input_audio_buffer.committed","item_id":"\#(itemID)","previous_item_id":\#(previousJSON)}"#
            )
            transcriber.handleEventText(
                #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"\#(itemID)","transcript":"Transcript \#(index)"}"#
            )
            previousItemID = itemID
        }

        #expect(recorder.transcripts.count == 2_000)
        #expect(recorder.transcripts.first == "Transcript 0")
        #expect(recorder.transcripts.last == "Transcript 1999")
        #expect(
            transcriber.trackedRealtimeTimelineItemCount
                <= OpenAIRealtimeTranscriber.maximumTrackedRealtimeTimelineItemCount
        )
    }

    @Test
    func pendingTimelineOverflowReportsSanitizedFailureInsteadOfSilentlyDroppingTranscript() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        for index in 0...OpenAIRealtimeTranscriber.maximumTrackedRealtimeTimelineItemCount {
            transcriber.handleEventText(
                #"{"type":"input_audio_buffer.committed","item_id":"pending-\#(index)","previous_item_id":null}"#
            )
        }

        #expect(recorder.transcripts.isEmpty)
        #expect(recorder.errors.count == 1)
        #expect(recorder.errors.first?.localizedDescription == AppText.openAIInvalidResponse)
        #expect(
            transcriber.trackedRealtimeTimelineItemCount
                <= OpenAIRealtimeTranscriber.maximumTrackedRealtimeTimelineItemCount
        )
    }

    @Test
    func failedItemReleasesItsPerItemThrottleAndKeepsSessionUsable() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"failed","previous_item_id":null}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.delta","item_id":"failed","delta":"draft"}"#
        )
        #expect(transcriber.realtimeTranscriptionThrottleCount == 1)

        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.failed","item_id":"failed"}"#
        )
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"next","previous_item_id":"failed"}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"next","transcript":"Recovered"}"#
        )

        #expect(transcriber.realtimeTranscriptionThrottleCount == 0)
        #expect(recorder.errors.isEmpty)
        #expect(recorder.transcripts.last == "Recovered")
    }

    @Test
    func stopRejectsEventsFromRetiredConnectionGeneration() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder
        let retiredGeneration = transcriber.currentConnectionGeneration

        transcriber.stop()
        transcriber.handleEventText(
            #"{"type":"error"}"#,
            generation: retiredGeneration
        )

        #expect(recorder.errors.isEmpty)
    }

    @Test
    func completionWithoutDeltaPublishesOnceAndIgnoresDelayedDelta() async throws {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"one","previous_item_id":null}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"one","transcript":"Final text"}"#
        )
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.delta","item_id":"one","delta":"late secret-bearing delta"}"#
        )
        try await Task.sleep(for: .milliseconds(80))

        #expect(recorder.transcripts == ["Final text"])
    }

    @Test
    func saturatedSendWindowReportsDroppedAudioDuration() {
        let transcriber = OpenAIRealtimeTranscriber()
        let callbackRecorder = RealtimeAudioDegradationRecorder()
        transcriber.onAudioTransportDegraded = { callbackRecorder.record($0) }
        let fortyMillisecondsOfPCM16 = 24_000 * 2 * 40 / 1_000

        for _ in 0..<48 {
            #expect(transcriber.reserveAudioSendSlot(audioByteCount: fortyMillisecondsOfPCM16))
        }
        #expect(!transcriber.reserveAudioSendSlot(audioByteCount: fortyMillisecondsOfPCM16))

        let degradation = transcriber.audioTransportDegradation
        #expect(callbackRecorder.events.count == 1)
        #expect(degradation?.provider == .openAI)
        #expect(degradation?.policy == .dropNewest)
        #expect(degradation?.phase == .sendWindow)
        #expect(degradation?.droppedChunkCount == 1)
        #expect(abs((degradation?.droppedAudioDuration ?? 0) - 0.04) < 0.000_1)
        #expect(degradation?.pendingSendCount == 48)
        #expect(degradation?.pendingSendLimit == 48)

        for _ in 0..<48 {
            transcriber.releaseAudioSendSlot()
        }
    }

    @Test
    func realtimeErrorsDoNotExposeSensitiveDiagnostics() {
        let secret = "test-secret-key"
        let authenticatedURL = URL(
            string: "wss://api.openai.com/v1/realtime?intent=transcription&key=\(secret)"
        )!
        let rawError = NSError(
            domain: NSURLErrorDomain,
            code: NSURLErrorCannotConnectToHost,
            userInfo: [
                NSURLErrorFailingURLErrorKey: authenticatedURL,
                NSLocalizedDescriptionKey: "Authorization: Bearer \(secret)"
            ]
        )

        let publicError = OpenAIRealtimeTranscriber.publicConnectionError(from: rawError)

        #expect(publicError.localizedDescription == AppText.openAIRealtimeConnectionFailed)
        #expect(!publicError.localizedDescription.contains(secret))
        #expect(!publicError.localizedDescription.contains("Bearer"))
    }

    @Test
    func realtimeFailuresDistinguishAuthenticationQuotaAndNetwork() {
        let raw = NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse,
                          userInfo: [NSLocalizedDescriptionKey: "Bearer private-test-key"])
        let denied = OpenAIRealtimeTranscriber.publicConnectionError(from: raw, statusCode: 401)
        let forbidden = OpenAIRealtimeTranscriber.publicConnectionError(from: raw, statusCode: 403)
        let limited = OpenAIRealtimeTranscriber.publicConnectionError(from: raw, statusCode: 429)
        let quota = OpenAIRealtimeTranscriber.publicServerError(code: "insufficient_quota", type: nil)
        let timeout = OpenAIRealtimeTranscriber.publicConnectionError(from: URLError(.timedOut))
        #expect(denied.localizedDescription.contains("401"))
        #expect(forbidden.localizedDescription.contains("403"))
        #expect(limited.localizedDescription.contains("429"))
        #expect(quota.localizedDescription != limited.localizedDescription)
        #expect(timeout.localizedDescription != AppText.openAIRealtimeConnectionFailed)
        for error in [denied, forbidden, limited, quota, timeout] {
            #expect(!error.localizedDescription.contains("private-test-key"))
        }
        let unknown = OpenAIRealtimeTranscriber.publicServerError(code: "Bearer private-test-key", type: nil)
        #expect(unknown.localizedDescription == AppText.openAIRealtimeConnectionFailed)
    }

    @Test
    func serverErrorEventsDoNotExposeProviderMessages() {
        let transcriber = OpenAIRealtimeTranscriber()
        let recorder = GPTLiveTranscriptionRecorder()
        transcriber.delegate = recorder

        transcriber.handleEventText(
            #"{"type":"error","error":{"message":"Authorization: Bearer test-secret-key"}}"#
        )

        #expect(recorder.errors.count == 1)
        #expect(recorder.errors.first?.localizedDescription == AppText.openAIRealtimeConnectionFailed)
        #expect(!recorder.errors.contains(where: { $0.localizedDescription.contains("test-secret-key") }))
    }

    @Test
    @MainActor
    func openAIProxyFailureStopsTheMatchingStoreGeneration() async throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        let pipeline = session.activateLiveCallbackPipelineForTesting()

        pipeline.openAITranscriber.handleEventText(#"{"type":"error"}"#)
        await Task.yield()

        #expect(!session.isRunning)
        #expect(session.statusMessage == AppText.openAIRealtimeConnectionFailed)
    }

    @Test
    @MainActor
    func pendingTimelineOverflowStopsTheActiveStoreGeneration() async throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        let pipeline = session.activateLiveCallbackPipelineForTesting()

        for index in 0...OpenAIRealtimeTranscriber.maximumTrackedRealtimeTimelineItemCount {
            pipeline.openAITranscriber.handleEventText(
                #"{"type":"input_audio_buffer.committed","item_id":"pending-\#(index)","previous_item_id":null}"#
            )
        }
        await Task.yield()

        #expect(!session.isRunning)
        #expect(session.statusMessage == AppText.openAIInvalidResponse)
    }

    @Test
    @MainActor
    func itemTranscriptionFailureDoesNotStopButConnectionFailureStillDoes() async throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        let pipeline = session.activateLiveCallbackPipelineForTesting()

        pipeline.openAITranscriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.failed","item_id":"failed"}"#
        )
        await Task.yield()
        #expect(session.isRunning)

        pipeline.openAITranscriber.handleEventText(#"{"type":"error"}"#)
        await Task.yield()
        #expect(!session.isRunning)
        #expect(session.statusMessage == AppText.openAIRealtimeConnectionFailed)
    }

    @Test
    @MainActor
    func storeStopFlushesLastTerminalBeforeTranscriptTeardown() throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        let pipeline = session.activateLiveCallbackPipelineForTesting()

        pipeline.openAITranscriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"last","transcript":"Saved final caption"}"#
        )
        session.stop()

        #expect(!session.isRunning)
        #expect(session.lines.contains(where: { $0.sourceText.contains("Saved final caption") }))
    }

    @Test
    @MainActor
    func storeStopClaimsRegisteredTerminalPausedAfterDrainBeforeAutosave() async throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        let pipeline = session.activateLiveCallbackPipelineForTesting()
        let transcriber = pipeline.openAITranscriber
        let deliveryPause = RealtimeTranscriptDeliveryPause()
        transcriber.onRealtimeTranscriptsQueuedForDeliveryForTesting = {
            deliveryPause.pause()
        }
        transcriber.handleEventText(
            #"{"type":"input_audio_buffer.committed","item_id":"last","previous_item_id":null}"#
        )

        let completionTask = Task.detached {
            transcriber.handleEventText(
                #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"last","transcript":"Store final"}"#
            )
        }
        let reachedDrain = await deliveryPause.waitUntilPaused()
        session.stop()
        deliveryPause.resume()
        await completionTask.value

        #expect(reachedDrain)
        #expect(!session.isRunning)
        #expect(
            session.lines.filter { $0.sourceText.contains("Store final") }.count == 1
        )
    }

    @Test
    @MainActor
    func storeStopFlushesItemIDLessTerminalBeforeAutosave() throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        let pipeline = session.activateLiveCallbackPipelineForTesting()

        pipeline.openAITranscriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","transcript":"Itemless store final"}"#
        )
        session.stop()

        #expect(
            session.lines.filter { $0.sourceText.contains("Itemless store final") }.count == 1
        )
    }

    @Test
    @MainActor
    func macAudioLiveTurnsKeepOrderedBilingualRowsAndSaveRepeats() async throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        session.useOpenAIMode(.translation)
        session.audioInputSource = .systemAudio
        session.sourceLanguage = try #require(LanguageOption.supported.first { $0.id == "ja-JP" })
        session.targetLanguage = try #require(LanguageOption.supported.first { $0.id == "zh-CN" })
        session.isTranscriptPersistenceEnabled = true
        session.savesTranscriptTimestamps = false
        session.savedTranscriptContentMode = .originalAndTranslation
        let originals = ["スライドの準備をします。", "ありがとうございます。", "ありがとうございます。"]
        let translations = ["我会准备幻灯片。", "谢谢。", "谢谢。"]
        session.translationForTesting = { invocation in
            invocation.text == originals[0] ? translations[0] : translations[1]
        }
        let transcriber = session.activateLiveCallbackPipelineForTesting().openAITranscriber

        transcriber.handleEventText(#"{"type":"input_audio_buffer.committed","item_id":"first","previous_item_id":null}"#)
        transcriber.handleEventText(#"{"type":"input_audio_buffer.committed","item_id":"second","previous_item_id":"first"}"#)
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"second","transcript":"\#(originals[1])"}"#)
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"first","transcript":"\#(originals[0])"}"#)
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"third","transcript":"\#(originals[2])"}"#)

        session.stop()
        try #require(await waitForStore { !session.isRunning })
        #expect(session.lines.map(\.sourceText) == originals)
        #expect(session.lines.map(\.translatedText) == translations)
        #expect(session.lines.map(\.translatedSourceText) == originals)
        #expect(session.lines.allSatisfy { $0.isFinal && $0.isTranslationComplete })

        let files = try FileManager.default.contentsOfDirectory(at: fixture.transcriptsDirectoryURL, includingPropertiesForKeys: nil)
        let original = try #require(files.first { $0.lastPathComponent.hasSuffix("_original.txt") })
        let translation = try #require(files.first { $0.lastPathComponent.hasSuffix("_translation.txt") })
        let savedOriginal = try String(contentsOf: original, encoding: .utf8)
        let savedTranslation = try String(contentsOf: translation, encoding: .utf8)
        #expect(savedOriginal.split(whereSeparator: \.isNewline).map(String.init) == originals)
        #expect(savedTranslation.split(whereSeparator: \.isNewline).map(String.init) == translations)
    }

    @Test
    @MainActor
    func macAudioLiveTranslationJoinsUnfinishedTurnsAndSavesTheTail() async throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        session.useOpenAIMode(.translation)
        session.audioInputSource = .systemAudio
        session.sourceLanguage = try #require(LanguageOption.supported.first { $0.id == "ja-JP" })
        session.targetLanguage = try #require(LanguageOption.supported.first { $0.id == "zh-CN" })
        session.isTranscriptPersistenceEnabled = true
        session.savesTranscriptTimestamps = false
        session.savedTranscriptContentMode = .originalAndTranslation

        let first = "窓にすき間があって、"
        let second = "外の音"
        let ending = "がそのまま聞こえます。"
        let sentence = first + second + ending
        let next = "窓を閉めましょう。"
        let tail = "部屋を出るときは"
        let originals = [sentence, next, tail]
        let translations = ["窗户有条缝，外面的声音直接传进来。", "把窗户关上吧。", "离开房间时"]
        var translationInputs: [String] = []
        session.translationForTesting = { invocation in
            translationInputs.append(invocation.text)
            return originals.firstIndex(of: invocation.text).map { translations[$0] } ?? "意外的字幕片段"
        }
        let transcriber = session.activateLiveCallbackPipelineForTesting().openAITranscriber

        func commit(_ id: String, after predecessor: String? = nil) {
            let previousID = predecessor.map { "\"\($0)\"" } ?? "null"
            transcriber.handleEventText(
                #"{"type":"input_audio_buffer.committed","item_id":"\#(id)","previous_item_id":\#(previousID)}"#
            )
        }

        func complete(_ id: String, text: String) {
            transcriber.handleEventText(
                #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"\#(id)","transcript":"\#(text)"}"#
            )
        }

        commit("first")
        complete("first", text: first)
        try #require(await waitForStore { session.lines.last?.sourceText == first })
        let sentenceID = try #require(session.lines.last?.id)
        #expect(session.lines.last?.isFinal == false)

        commit("second", after: "first")
        complete("second", text: second)
        try #require(await waitForStore { session.lines.last?.sourceText == first + second })
        #expect(session.lines.map(\.id) == [sentenceID])
        #expect(translationInputs.isEmpty)

        commit("ending", after: "second")
        let partial = "がそのまま"
        transcriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.delta","item_id":"ending","delta":"\#(partial)"}"#
        )
        try #require(await waitForStore { session.lines.last?.sourceText == first + second + partial })
        #expect(session.lines.map(\.id) == [sentenceID])
        complete("ending", text: ending)
        try #require(await waitForStore { session.lines.last?.isTranslationComplete == true })
        #expect(session.lines.first?.id == sentenceID)
        #expect(session.lines.map(\.sourceText) == [sentence])
        #expect(translationInputs == [sentence])

        commit("next", after: "ending")
        complete("next", text: next)
        try #require(await waitForStore {
            session.lines.last?.sourceText == next && session.lines.last?.isTranslationComplete == true
        })

        commit("tail", after: "next")
        complete("tail", text: tail)
        try #require(await waitForStore { session.lines.last?.sourceText == tail })
        #expect(session.lines.last?.isFinal == false)
        #expect(translationInputs == [sentence, next])

        session.stop()
        try #require(await waitForStore { !session.isRunning })
        #expect(translationInputs == originals)
        #expect(session.lines.map(\.sourceText) == originals)
        #expect(session.lines.map(\.translatedText) == translations)
        #expect(session.lines.map(\.translatedSourceText) == originals)
        #expect(session.lines.allSatisfy { $0.isFinal && $0.isTranslationComplete })

        let files = try FileManager.default.contentsOfDirectory(at: fixture.transcriptsDirectoryURL, includingPropertiesForKeys: nil)
        let original = try #require(files.first { $0.lastPathComponent.hasSuffix("_original.txt") })
        let translation = try #require(files.first { $0.lastPathComponent.hasSuffix("_translation.txt") })
        let savedOriginal = try String(contentsOf: original, encoding: .utf8)
        let savedTranslation = try String(contentsOf: translation, encoding: .utf8)
        #expect(savedOriginal.split(whereSeparator: \.isNewline).map(String.init) == originals)
        #expect(savedTranslation.split(whereSeparator: \.isNewline).map(String.init) == translations)
    }

    @Test
    @MainActor
    func liveTurnFinalReplacesItsPartialWithoutRewritingEarlierRows() async throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        session.useGPTTranscriptionMode()
        let transcriber = session.activateLiveCallbackPipelineForTesting().openAITranscriber

        transcriber.handleEventText(#"{"type":"input_audio_buffer.committed","item_id":"first","previous_item_id":null}"#)
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"first","transcript":"First complete sentence."}"#)
        try #require(await waitForStore { session.lines.last?.isFinal == true })
        let first = try #require(session.lines.first)

        transcriber.handleEventText(#"{"type":"input_audio_buffer.committed","item_id":"second","previous_item_id":"first"}"#)
        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"second","delta":"Misheard first draft"}"#)
        try #require(await waitForStore { session.lines.last?.sourceText == "Misheard first draft" })
        let draft = try #require(session.lines.last)
        #expect(!draft.isFinal)
        #expect(draft.id != first.id)

        transcriber.handleEventText(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"second","transcript":"Corrected second sentence."}"#)
        try #require(await waitForStore { session.lines.last?.isFinal == true })
        #expect(session.lines.map(\.id) == [first.id, draft.id])
        #expect(session.lines.map(\.sourceText) == ["First complete sentence.", "Corrected second sentence."])
    }

    @Test
    @MainActor
    func staleProxyRecognitionCannotPolluteRestartedStoreGeneration() async throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        let firstPipeline = session.activateLiveCallbackPipelineForTesting()
        firstPipeline.openAITranscriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","transcript":"queued-stale"}"#
        )
        session.stop()
        let secondPipeline = session.activateLiveCallbackPipelineForTesting()

        firstPipeline.openAITranscriber.delegate = session
        firstPipeline.openAITranscriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","transcript":"retired-stale"}"#
        )
        secondPipeline.openAITranscriber.handleEventText(
            #"{"type":"conversation.item.input_audio_transcription.completed","transcript":"fresh"}"#
        )
        await Task.yield()

        #expect(session.lines.contains(where: { $0.sourceText.contains("queued-stale") }))
        #expect(!session.lines.contains(where: { $0.sourceText.contains("retired-stale") }))
        #expect(session.lines.contains(where: { $0.sourceText.contains("fresh") }))
        session.stop()
    }

    @Test
    @MainActor
    func gptTranscriptionTransitionIsSourceOnlyAndRequiresOpenAIKey() throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session
        session.useGPTRealtimeMode()
        session.hasOpenAIAPIKey = false

        session.useGPTTranscriptionMode()

        #expect(session.openAITranscriptionModel == .gptLiveTranscribe)
        #expect(session.openAITranslationModel == .off)
        #expect(session.geminiTranslationModel == .off)
        #expect(session.isUsingOpenAIRealtime)
        #expect(!session.isUsingOpenAIRealtimeTranslation)
        #expect(session.isTranscribeOnlyMode)
        #expect(!session.shouldShowTranslationPane)
        #expect(session.floatingCaptionDisplayMode == .original)
        #expect(!session.isDubbingEnabled)
        #expect(session.startReadinessAssessment().issue == .openAIAPIKeyMissing)
    }

    @Test
    @MainActor
    func gptTranslationStillUsesTranslationModelAndWhisperSidecar() throws {
        let fixture = try makeTranscriptionSession()
        defer { cleanup(fixture) }
        let session = fixture.session

        session.useGPTRealtimeMode()

        #expect(session.openAITranslationModel == .gptRealtimeTranslate)
        #expect(session.openAITranscriptionModel == .off)
        #expect(OpenAIRealtimeTranscriptionModel.gptRealtimeWhisper.rawValue == "gpt-realtime-whisper")
    }

    @Test
    @MainActor
    func restorePreservesGPTTranscriptionMode() throws {
        let fixture = try makeTranscriptionSession { defaults in
            defaults.set(IntelligenceModel.appleSpeechOnly.rawValue, forKey: "selectedModelID")
            defaults.set(OpenAIRealtimeTranscriptionModel.gptLiveTranscribe.rawValue, forKey: "openAITranscriptionModelID")
            defaults.set(OpenAIRealtimeTranslationModel.gptRealtimeTranslate.rawValue, forKey: "openAITranslationModelID")
            defaults.set(GeminiTranslationModel.gemini35LiveTranslate.rawValue, forKey: "geminiTranslationModelID")
        }
        defer { cleanup(fixture) }
        let session = fixture.session

        #expect(session.isUsingGPTTranscriptionMode)
        #expect(session.openAITranslationModel == .off)
        #expect(session.geminiTranslationModel == .off)
        #expect(session.selectedModel == .appleSpeechOnly)
    }

    private struct TranscriptionSessionFixture {
        let session: TranslationSessionStore
        let defaults: UserDefaults
        let defaultsSuiteName: String
        let transcriptsDirectoryURL: URL
    }

    @MainActor
    private func waitForStore(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @MainActor
    private func makeTranscriptionSession(
        configureDefaults: (UserDefaults) -> Void = { _ in }
    ) throws -> TranscriptionSessionFixture {
        let defaultsSuiteName = "AirTranslateGPTLiveTranscriptionModeTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: defaultsSuiteName))
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        configureDefaults(defaults)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(defaultsSuiteName, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let session = TranslationSessionStore(
            modelAvailabilityProvider: { _, _ in [:] },
            settingsDefaults: defaults,
            transcriptsDirectoryURL: directory
        )
        return TranscriptionSessionFixture(
            session: session,
            defaults: defaults,
            defaultsSuiteName: defaultsSuiteName,
            transcriptsDirectoryURL: directory
        )
    }

    @MainActor
    private func cleanup(_ fixture: TranscriptionSessionFixture) {
        fixture.session.stop()
        fixture.defaults.removePersistentDomain(forName: fixture.defaultsSuiteName)
        try? FileManager.default.removeItem(at: fixture.transcriptsDirectoryURL)
    }
}
