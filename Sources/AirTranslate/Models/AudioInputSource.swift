import Foundation

enum AudioInputSource: String, CaseIterable, Identifiable {
    case systemAudio
    case microphone
    case musicApp

    var id: String { rawValue }

    var usesSystemAudioCapture: Bool { self != .microphone }

    var title: String {
        switch self {
        case .systemAudio:
            AppText.systemAudioInput
        case .microphone:
            AppText.microphoneInput
        case .musicApp:
            AppText.musicAppInput
        }
    }
}
