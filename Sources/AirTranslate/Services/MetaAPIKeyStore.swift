import Foundation
import Security

enum MetaAPIKeyStore: KeychainAPIKeyStore {
    typealias Failure = MetaAPIKeyStoreError

    static let service = "AirTranslate.Meta"
    static let account = "MODEL_API_KEY"
}

enum MetaAPIKeyStoreError: KeychainAPIKeyStoreFailure {
    case emptyKey
    case invalidStoredKey
    case keychainStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .emptyKey:
            AppText.metaAPIKeyEmpty
        case .invalidStoredKey:
            AppText.metaAPIKeyInvalidStoredValue
        case let .keychainStatus(status):
            AppText.metaAPIKeychainFailed(status)
        }
    }
}
