import Foundation
import Security

enum GrokAPIKeyStore: KeychainAPIKeyStore {
    typealias Failure = GrokAPIKeyStoreError

    static let service = "AirTranslate.Grok"
    static let account = "XAI_API_KEY"

    static func normalizedAPIKey(_ key: String) throws -> String {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw GrokAPIKeyStoreError.emptyKey }
        guard trimmedKey.utf8.allSatisfy({ $0 >= 0x21 && $0 <= 0x7E }) else {
            throw GrokAPIKeyStoreError.invalidStoredKey
        }
        return trimmedKey
    }
}

enum GrokAPIKeyStoreError: KeychainAPIKeyStoreFailure {
    case emptyKey
    case invalidStoredKey
    case keychainStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .emptyKey:
            GrokCopy.keyInvalid
        case .invalidStoredKey:
            GrokCopy.keyInvalid
        case let .keychainStatus(status):
            "Grok 钥匙串操作失败（\(status)）"
        }
    }
}
