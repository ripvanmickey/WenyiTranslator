import AppKit
import Testing
@testable import AirTranslate

@Suite @MainActor
struct VideoSubtitleOverlayTests {
    @Test func waitingMediaOverlayCanBeClosed() async throws {
        let application = NSApplication.shared
        let existingWindows = Set(application.windows.map(ObjectIdentifier.init))
        let store = VideoSubtitlePreloadStore()
        store.toggleOverlay()
        defer {
            if store.overlayVisible { store.toggleOverlay() }
        }

        let panel = try #require(application.windows.first {
            $0 is NSPanel && !existingWindows.contains(ObjectIdentifier($0))
        })
        defer { panel.contentView = nil }
        for _ in 0..<20 where panel.identifier?.rawValue != AirTranslateWindowID.floatingCaptions {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(store.overlayPlaybackPart == nil)
        #expect(panel.identifier?.rawValue == AirTranslateWindowID.floatingCaptions)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.hidesOnDeactivate)
        #expect(!panel.ignoresMouseEvents)

        store.toggleOverlay()
        #expect(!panel.isVisible)
        #expect(!store.overlayVisible)
    }
}
