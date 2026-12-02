import CoreMedia
import Foundation
import Testing
@testable import AirTranslate

@MainActor
private final class ControlledScheduledTranslator {
    struct Call {
        let invocation: TranslationInvocationForTesting
        var continuation: CheckedContinuation<String, Error>?
        var cancellationObserved = false
    }

    let cooperatesWithCancellation: Bool
    private(set) var calls: [Call] = []
    private(set) var activeCount = 0
    private(set) var maximumActiveCount = 0

    init(cooperatesWithCancellation: Bool) {
        self.cooperatesWithCancellation = cooperatesWithCancellation
    }

    func translate(_ invocation: TranslationInvocationForTesting) async throws -> String {
        let index = calls.count
        calls.append(Call(invocation: invocation))
        activeCount += 1
        maximumActiveCount = max(maximumActiveCount, activeCount)
        defer { activeCount -= 1 }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                calls[index].continuation = continuation
            }
        } onCancel: {
            Task { @MainActor in
                self.calls[index].cancellationObserved = true
                if self.cooperatesWithCancellation {
                    self.complete(index, with: .failure(CancellationError()))
                }
            }
        }
    }

    func complete(_ index: Int, with result: Result<String, Error>) {
        guard calls.indices.contains(index), let continuation = calls[index].continuation else { return }
        calls[index].continuation = nil
        continuation.resume(with: result)
    }

    func publish(_ text: String, from index: Int) {
        calls[index].invocation.progress(text)
    }

    func releaseAll() {
        for index in calls.indices {
            complete(index, with: .failure(CancellationError()))
        }
    }
}

private struct SchedulingEvent {
    let stage: String
    let id: UUID
    let values: [String: Double]
}

@MainActor
private final class SchedulingEventRecorder {
    var events: [SchedulingEvent] = []
}

private enum DelayedSchedulingError: LocalizedError {
    case previousSession

    var errorDescription: String? { "Previous translation failed." }
}

@Suite
@MainActor
struct TranslationSchedulingTests {
    @Test
    func identicalPartialAndFinalReuseOneTranslationAndCompleteOnce() async throws {
        let fixture = makeFixture(cooperatesWithCancellation: true)
        defer { fixture.cleanup() }
        let session = fixture.session
        let source = "An unchanged complete phrase."
        deliver(source, segment: 1, revision: 1, final: false, to: session)
        #expect(await waitUntil { fixture.translator.calls.count == 1 })
        deliver(source, segment: 1, revision: 2, final: true, to: session)
        #expect(session.lines.last?.isFinal == true)
        #expect(!fixture.translator.calls[0].cancellationObserved)

        let translated = "변하지 않은 문장입니다."
        fixture.translator.publish(translated, from: 0)
        let revisionAfterProgress = try #require(session.lines.last?.revision)
        #expect(session.lines.last?.isTranslationComplete == false)
        fixture.translator.publish(translated, from: 0)
        #expect(session.lines.last?.revision == revisionAfterProgress)
        #expect(fixture.recorder.events.filter { $0.stage == "translation.apply" }.count == 1)

        fixture.translator.complete(0, with: .success(translated))
        #expect(await waitUntil { fixture.recorder.events.contains { $0.stage == "translation.result" } })
        #expect(fixture.translator.calls.count == 1)
        #expect(session.lines.last?.revision == revisionAfterProgress + 1)
        #expect(session.lines.last?.isFinal == true)
        #expect(session.lines.last?.isTranslationComplete == true)
        #expect(session.pendingTranslationSourceTextForTesting.isEmpty)
        #expect(fixture.recorder.events.filter { $0.stage == "translation.queued" }.count == 1)
        #expect(fixture.recorder.events.filter { $0.stage == "translation.coalesced_final" }.count == 1)
        #expect(fixture.recorder.events.filter { $0.stage == "translation.apply" }.count == 2)
        assertCompleteEventAccounting(fixture.recorder)
    }

    @Test
    func coalescedFinalSupersedesPendingShorterPartialAndPreservesFinalTranslation() async throws {
        let fixture = makeFixture(cooperatesWithCancellation: true)
        defer { fixture.cleanup() }
        let session = fixture.session
        let source = "Book a flight to Seoul."
        let shorterSource = "Book a flight"
        let finalTranslation = "서울행 항공편을 예약하세요."

        deliver(source, segment: 1, revision: 1, final: false, to: session)
        try #require(await waitUntil { fixture.translator.calls.count == 1 })
        let lineID = try #require(session.lines.last?.id)
        let activeID = try #require(fixture.recorder.events.first { $0.stage == "translation.queued" }?.id)
        deliver(shorterSource, segment: 1, revision: 2, final: false, to: session)
        try #require(await waitUntil {
            fixture.recorder.events.filter { $0.stage == "translation.queued" }.count == 2
        })
        let pendingID = try #require(fixture.recorder.events.last { $0.stage == "translation.queued" }?.id)
        #expect(session.lines.last?.id == lineID)
        #expect(session.pendingTranslationSourceTextForTesting == shorterSource)
        #expect(fixture.translator.calls.count == 1)

        deliver(source, segment: 1, revision: 3, final: true, to: session)
        try #require(fixture.recorder.events.contains {
            $0.id == activeID && $0.stage == "translation.coalesced_final"
        })
        #expect(session.lines.last?.isFinal == true)
        #expect(session.pendingTranslationSourceTextForTesting.isEmpty)
        #expect(!fixture.translator.calls[0].cancellationObserved)
        fixture.translator.complete(0, with: .success(finalTranslation))
        try #require(await waitUntil {
            fixture.recorder.events.contains { $0.id == activeID && $0.stage == "translation.result" }
                && (!terminalEvents(for: pendingID, in: fixture.recorder).isEmpty
                    || fixture.translator.calls.count > 1)
        })

        // 회귀가 있으면 남은 B도 완료시켜 final A의 번역을 덮는지까지 확인한다.
        if let obsoleteCall = fixture.translator.calls.firstIndex(where: { $0.invocation.text == shorterSource }) {
            fixture.translator.complete(obsoleteCall, with: .success("항공편을 예약하세요."))
            try #require(await waitUntil { !terminalEvents(for: pendingID, in: fixture.recorder).isEmpty })
        }

        #expect(fixture.translator.calls.count == 1)
        #expect(fixture.translator.maximumActiveCount == 1)
        #expect(session.lines.last?.id == lineID)
        #expect(session.lines.last?.isFinal == true)
        #expect(session.lines.last?.sourceText == source)
        #expect(session.lines.last?.translatedSourceText == source)
        #expect(session.lines.last?.translatedText == finalTranslation)
        #expect(session.pendingTranslationSourceTextForTesting.isEmpty)
        #expect(terminalEvents(for: pendingID, in: fixture.recorder).map(\.stage) == ["translation.superseded"])
        #expect(!fixture.recorder.events.contains { $0.id == pendingID && $0.stage == "translation.start" })
        assertCompleteEventAccounting(fixture.recorder)
    }

    @Test
    func finalCancelsCooperativePartialAndStartsWithoutWaitingForItsNormalCompletion() async throws {
        let fixture = makeFixture(cooperatesWithCancellation: true)
        defer { fixture.cleanup() }
        let session = fixture.session

        deliver("Book a flight", segment: 1, revision: 1, final: false, to: session)
        #expect(await waitUntil { fixture.translator.calls.count == 1 })
        deliver("Book a flight to Seoul.", segment: 1, revision: 2, final: true, to: session)

        #expect(await waitUntil { fixture.translator.calls.count == 2 })
        #expect(fixture.translator.calls[0].cancellationObserved)
        #expect(fixture.translator.calls[1].invocation.text == "Book a flight to Seoul.")
        #expect(fixture.translator.maximumActiveCount == 1)
        fixture.translator.complete(1, with: .success("서울행 항공편을 예약하세요."))
        #expect(await waitUntil { session.lines.last?.translatedText == "서울행 항공편을 예약하세요." })
        #expect(session.lines.last?.isFinal == true)

        let queued = fixture.recorder.events.filter { $0.stage == "translation.queued" }
        #expect(queued.count == 2)
        let partialID = try #require(queued.first?.id)
        #expect(terminalEvents(for: partialID, in: fixture.recorder).map(\.stage) == ["translation.superseded"])
        #expect(!fixture.recorder.events.contains { $0.id == partialID && $0.stage == "translation.apply" })
        assertCompleteEventAccounting(fixture.recorder)
    }

    @Test
    func uncooperativePartialCannotPublishAfterFinalAndKeepsSingleExecutionSlot() async throws {
        let fixture = makeFixture(cooperatesWithCancellation: false)
        defer { fixture.cleanup() }
        let session = fixture.session

        deliver("A partial phrase", segment: 1, revision: 1, final: false, to: session)
        #expect(await waitUntil { fixture.translator.calls.count == 1 })
        deliver("A partial phrase is now final.", segment: 1, revision: 2, final: true, to: session)
        #expect(await waitUntil { fixture.translator.calls[0].cancellationObserved })
        let translatedBeforeLateProgress = session.lines.last?.translatedText
        fixture.translator.publish("적용되면 안 되는 중간 번역", from: 0)
        #expect(session.lines.last?.translatedText == translatedBeforeLateProgress)
        #expect(fixture.translator.calls.count == 1)

        fixture.translator.complete(0, with: .success("적용되면 안 되는 이전 번역"))
        #expect(await waitUntil { fixture.translator.calls.count == 2 })
        #expect(session.lines.last?.translatedText == translatedBeforeLateProgress)
        #expect(fixture.translator.maximumActiveCount == 1)
        fixture.translator.complete(1, with: .success("최종 번역입니다."))
        #expect(await waitUntil { session.lines.last?.translatedText == "최종 번역입니다." })
        assertCompleteEventAccounting(fixture.recorder)
    }

    @Test(arguments: [false, true])
    func stoppedRequestCannotPublishProgressSuccessOrOrdinaryErrorIntoRestartedSession(fails: Bool) async throws {
        let fixture = makeFixture(cooperatesWithCancellation: false)
        defer { fixture.cleanup() }
        let session = fixture.session
        let repeatedSource = "The same partial phrase"

        deliver(repeatedSource, segment: 1, revision: 1, final: false, to: session)
        #expect(await waitUntil { fixture.translator.calls.count == 1 })
        session.stop()
        _ = session.activateLiveCallbackPipelineForTesting()
        session.statusMessage = "Restarted session is listening."
        deliver(repeatedSource, segment: 2, revision: 1, final: false, to: session)
        let currentLineID = try #require(session.lines.last?.id)
        let expectedStatus = session.statusMessage
        let expectedText = session.lines.last?.translatedText
        #expect(session.pendingTranslationSourceTextForTesting == repeatedSource)
        #expect(fixture.translator.calls.count == 1)

        fixture.translator.publish("이전 세션의 진행 결과", from: 0)
        #expect(session.lines.last?.translatedText == expectedText)
        #expect(session.statusMessage == expectedStatus)
        fixture.translator.complete(0, with: fails ? .failure(DelayedSchedulingError.previousSession) : .success("이전 세션의 결과"))

        #expect(await waitUntil { fixture.translator.calls.count == 2 })
        #expect(session.lines.last?.id == currentLineID)
        #expect(session.lines.last?.translatedText == expectedText)
        #expect(session.statusMessage == expectedStatus)
        #expect(session.pendingTranslationSourceTextForTesting == repeatedSource)
        #expect(fixture.translator.maximumActiveCount == 1)
        fixture.translator.complete(1, with: .success("현재 세션의 번역입니다."))
        #expect(await waitUntil { session.lines.last?.translatedText == "현재 세션의 번역입니다." })
        #expect(session.pendingTranslationSourceTextForTesting.isEmpty)

        let firstID = try #require(fixture.recorder.events.first { $0.stage == "translation.queued" }?.id)
        #expect(terminalEvents(for: firstID, in: fixture.recorder).map(\.stage) == ["translation.cancelled"])
        assertCompleteEventAccounting(fixture.recorder)
    }

    @Test
    func repeatedFinalTextKeepsDistinctRequestIDsAndFinalOrderWhileReplayIsIgnored() async throws {
        let fixture = makeFixture(cooperatesWithCancellation: false)
        defer { fixture.cleanup() }
        let session = fixture.session

        deliver("Yes.", segment: 1, revision: 1, final: true, to: session)
        #expect(await waitUntil { fixture.translator.calls.count == 1 })
        deliver("Yes.", segment: 1, revision: 1, final: true, to: session)
        deliver("Yes.", segment: 2, revision: 1, final: true, to: session)
        deliver("A later partial phrase", segment: 3, revision: 1, final: false, to: session)
        #expect(fixture.translator.calls.count == 1)
        #expect(session.lines.count == 3)
        fixture.translator.complete(0, with: .success("첫 번째 확인."))
        #expect(await waitUntil { fixture.translator.calls.count == 2 })
        #expect(fixture.translator.calls[1].invocation.text == "Yes.")
        fixture.translator.complete(1, with: .success("두 번째 확인."))
        #expect(await waitUntil { fixture.translator.calls.count == 3 })
        #expect(fixture.translator.calls[2].invocation.text == "A later partial phrase")
        fixture.translator.complete(2, with: .success("뒤의 중간 문장."))
        #expect(await waitUntil { session.lines.last?.translatedText == "뒤의 중간 문장." })
        #expect(session.lines[0].translatedText == "첫 번째 확인.")
        #expect(session.lines[1].translatedText == "두 번째 확인.")
        #expect(fixture.translator.maximumActiveCount == 1)

        let queued = fixture.recorder.events.filter { $0.stage == "translation.queued" }
        #expect(queued.count == 3)
        #expect(Set(queued.map(\.id)).count == 3)
        for event in fixture.recorder.events where event.stage == "translation.start" {
            #expect(try #require(event.values["queue_ms"]) >= 0)
        }
        for event in fixture.recorder.events where event.stage == "translation.result" {
            #expect(try #require(event.values["elapsed_ms"]) >= 0)
        }
        assertCompleteEventAccounting(fixture.recorder)
    }

    @Test
    func onlyAppliedProgressRecordsFirstApplyAndEachRequestTerminatesOnce() async throws {
        let fixture = makeFixture(cooperatesWithCancellation: false)
        defer { fixture.cleanup() }
        deliver("A completed phrase.", segment: 1, revision: 1, final: true, to: fixture.session)
        #expect(await waitUntil { fixture.translator.calls.count == 1 })
        fixture.translator.publish("부분 번역", from: 0)
        fixture.translator.publish("두 번째 부분 번역", from: 0)
        fixture.translator.complete(0, with: .success("최종 번역입니다."))
        #expect(await waitUntil { fixture.session.lines.last?.translatedText == "최종 번역입니다." })

        let firstApply = fixture.recorder.events.filter { $0.stage == "translation.first_apply" }
        #expect(firstApply.count == 1)
        #expect(try #require(firstApply.first?.values["since_queued_ms"]) >= 0)
        assertCompleteEventAccounting(fixture.recorder)
    }

    @Test
    func resetCancelsQueuedFinalsWithoutStartingThem() async throws {
        let fixture = makeFixture(cooperatesWithCancellation: false)
        defer { fixture.cleanup() }
        deliver("The first final.", segment: 1, revision: 1, final: true, to: fixture.session)
        #expect(await waitUntil { fixture.translator.calls.count == 1 })
        deliver("The second final.", segment: 2, revision: 1, final: true, to: fixture.session)
        fixture.session.stop()
        fixture.translator.complete(0, with: .failure(DelayedSchedulingError.previousSession))
        #expect(await waitUntil { fixture.translator.activeCount == 0 })
        #expect(fixture.translator.calls.count == 1)
        #expect(fixture.recorder.events.filter { $0.stage == "translation.cancelled" }.count == 2)
        assertCompleteEventAccounting(fixture.recorder)
    }

    @Test
    func legacyJevPreferenceIsClearedAndTranslatesOriginalText() async throws {
        let fixture = makeFixture(cooperatesWithCancellation: true, hadJevEnabled: true)
        defer { fixture.cleanup() }
        #expect(fixture.defaults.object(forKey: "isJevSelectionEnabled") == nil)
        let source = "Keep the original text."
        deliver(source, segment: 1, revision: 1, final: true, to: fixture.session)
        try #require(await waitUntil { fixture.translator.calls.count == 1 })
        #expect(fixture.translator.calls[0].invocation.text == source)
        fixture.translator.complete(0, with: .success("원문을 유지하세요."))
        try #require(await waitUntil { fixture.session.lines.last?.translatedText == "원문을 유지하세요." })
        assertCompleteEventAccounting(fixture.recorder)
    }

    private struct Fixture {
        let session: TranslationSessionStore
        let translator: ControlledScheduledTranslator
        let recorder: SchedulingEventRecorder
        let defaults: UserDefaults
        let suiteName: String

        @MainActor
        func cleanup() {
            session.stop()
            translator.releaseAll()
            defaults.removePersistentDomain(forName: suiteName)
        }
    }

    private func makeFixture(cooperatesWithCancellation: Bool, hadJevEnabled: Bool = false) -> Fixture {
        let suiteName = "TranslationSchedulingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        if hadJevEnabled { defaults.set(true, forKey: "isJevSelectionEnabled") }
        let session = TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] }, settingsDefaults: defaults)
        let translator = ControlledScheduledTranslator(cooperatesWithCancellation: cooperatesWithCancellation)
        let recorder = SchedulingEventRecorder()
        session.sourceLanguage = .english
        session.targetLanguage = .korean
        session.isAppleSourceAutoDetectionEnabled = false
        session.isTranscriptPersistenceEnabled = false
        session.isDubbingEnabled = false
        session.openAITranslationModel = .off
        session.geminiTranslationModel = .off
        session.useTranslationMode()
        session.translationForTesting = { try await translator.translate($0) }
        session.translationEventForTesting = { stage, id, values in
            recorder.events.append(SchedulingEvent(stage: stage, id: id, values: values))
        }
        _ = session.activateLiveCallbackPipelineForTesting()
        return Fixture(session: session, translator: translator, recorder: recorder, defaults: defaults, suiteName: suiteName)
    }

    private func deliver(_ text: String, segment: Int, revision: Int, final: Bool, to session: TranslationSessionStore) {
        session.receiveCaptionForTesting(text, metadata: AppleSpeechRecognitionMetadata(
            segmentID: "apple:en:\(segment)", revision: revision, isFinal: final,
            audioRange: CMTimeRange(start: CMTime(seconds: Double(segment) * 2, preferredTimescale: 1_000),
                                    duration: CMTime(seconds: 1, preferredTimescale: 1_000)),
            sourceText: text, emittedAt: Date()
        ))
    }

    private func terminalEvents(for id: UUID, in recorder: SchedulingEventRecorder) -> [SchedulingEvent] {
        let terminalStages: Set<String> = ["translation.result", "translation.failed", "translation.cancelled", "translation.superseded"]
        return recorder.events.filter { $0.id == id && terminalStages.contains($0.stage) }
    }

    private func assertCompleteEventAccounting(_ recorder: SchedulingEventRecorder) {
        for queued in recorder.events where queued.stage == "translation.queued" {
            #expect(terminalEvents(for: queued.id, in: recorder).count == 1)
        }
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
        return condition()
    }
}
