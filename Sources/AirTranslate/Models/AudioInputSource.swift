import Foundation

enum AudioInputSource: String, CaseIterable, Identifiable {
    case systemAudio
    case microphone
    case application

    var id: String { rawValue }

    static let selectableCases: [Self] = [.systemAudio, .microphone]

    var usesSystemAudioCapture: Bool { self != .microphone }

    var title: String {
        switch self {
        case .systemAudio:
            AppText.systemAudioInput
        case .microphone:
            AppText.microphoneInput
        case .application:
            AppText.applicationAudioInput
        }
    }
}
