import Foundation
import Security

enum GeminiAPIKeyStore: KeychainAPIKeyStore {
    typealias Failure = GeminiAPIKeyStoreError

    static let service = "AirTranslate.Gemini"
    static let account = "GEMINI_API_KEY"
}

enum GeminiAPIKeyStoreError: KeychainAPIKeyStoreFailure {
    case emptyKey
    case invalidStoredKey
    case keychainStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .emptyKey:
            AppText.geminiAPIKeyEmpty
        case .invalidStoredKey:
            AppText.geminiAPIKeyInvalidStoredValue
        case let .keychainStatus(status):
            AppText.geminiAPIKeychainFailed(status)
        }
    }
}
