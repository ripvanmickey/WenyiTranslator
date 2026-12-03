import Foundation
import Testing
@testable import AirTranslate

struct LiveMusicSettingsTests {
    @Test @MainActor
    func musicFilteringIsOptInAndRestoresTheSavedPreference() throws {
        let suite = "LiveMusicSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        func makeSession() -> TranslationSessionStore {
            TranslationSessionStore(modelAvailabilityProvider: { _, _ in [:] }, settingsDefaults: defaults)
        }

        let initial = makeSession()
        #expect(!initial.skipsMusicWhileListening)
        initial.skipsMusicWhileListening = true

        let restored = makeSession()
        #expect(restored.skipsMusicWhileListening)
        restored.skipsMusicWhileListening = false
        #expect(!makeSession().skipsMusicWhileListening)
    }
}
