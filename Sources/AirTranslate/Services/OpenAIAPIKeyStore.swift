import Foundation
import Security

enum OpenAIAPIKeyStore {
    private static let service = "AirTranslate.OpenAI"
    private static let account = "OPENAI_API_KEY"
    private static let cache = APIKeyReadCache()

    static func hasAPIKey() -> Bool {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(presenceQuery() as CFDictionary, &item)
        return status == errSecSuccess
    }

    static func readAPIKey() throws -> String? {
        try cache.read { try readFromKeychain(allowsInteraction: false) }
    }

    /// Called only when the user chooses to authorize or reveal the saved key.
    static func authorizeAPIKey() throws -> String? {
        try cache.read(retryAfterFailure: true) { try readFromKeychain(allowsInteraction: true) }
    }

    private static func readFromKeychain(allowsInteraction: Bool) throws -> String? {
        let query = readQuery(allowsInteraction: allowsInteraction)
        var item: CFTypeRef?
        let status: OSStatus
        if allowsInteraction {
            status = SecItemCopyMatching(query as CFDictionary, &item)
        } else {
            // The legacy file-based Keychain can ignore the per-query UI option.
            // Scope its process-level switch to this single, serialized read.
            var previous = DarwinBoolean(false)
            let currentStatus = SecKeychainGetUserInteractionAllowed(&previous)
            guard currentStatus == errSecSuccess else {
                throw OpenAIAPIKeyStoreError.keychainStatus(currentStatus)
            }
            let interactionStatus = SecKeychainSetUserInteractionAllowed(false)
            guard interactionStatus == errSecSuccess else {
                throw OpenAIAPIKeyStoreError.keychainStatus(interactionStatus)
            }
            defer { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
            status = SecItemCopyMatching(query as CFDictionary, &item)
        }
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw OpenAIAPIKeyStoreError.keychainStatus(status)
        }
        guard let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else {
            throw OpenAIAPIKeyStoreError.invalidStoredKey
        }
        return key
    }

    static func saveAPIKey(_ key: String) throws {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw OpenAIAPIKeyStoreError.emptyKey }
        guard let data = trimmedKey.data(using: .utf8) else {
            throw OpenAIAPIKeyStoreError.invalidStoredKey
        }
        try cache.replace {
            let attributes: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
            let update = SecItemUpdate(baseQuery() as CFDictionary, attributes as CFDictionary)
            if update == errSecSuccess { return trimmedKey }
            guard update == errSecItemNotFound else {
                throw OpenAIAPIKeyStoreError.keychainStatus(update)
            }
            var query = baseQuery()
            query.merge(attributes) { _, new in new }
            let status = SecItemAdd(query as CFDictionary, nil)
            guard status == errSecSuccess else { throw OpenAIAPIKeyStoreError.keychainStatus(status) }
            return trimmedKey
        }
    }

    static func deleteAPIKey() throws {
        try cache.replace {
            let status = SecItemDelete(baseQuery() as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw OpenAIAPIKeyStoreError.keychainStatus(status)
            }
            return nil
        }
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    static func presenceQuery() -> [String: Any] {
        var query = baseQuery()
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUISkip
        return query
    }

    static func readQuery(allowsInteraction: Bool) -> [String: Any] {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        if !allowsInteraction {
            query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        }
        return query
    }
}

enum OpenAIAPIKeyStoreError: LocalizedError {
    case emptyKey
    case invalidStoredKey
    case keychainStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .emptyKey:
            AppText.openAIAPIKeyEmpty
        case .invalidStoredKey:
            AppText.openAIAPIKeyInvalidStoredValue
        case let .keychainStatus(status):
            if status == errSecUserCanceled || status == errSecAuthFailed || status == errSecInteractionNotAllowed {
                AppText.ui(
                    "请在「设置 → API 密钥 → OpenAI」点击「授权访问」。如果钥匙串提示，选择「始终允许」可为当前版本保留授权。",
                    "Choose Authorize Access under Settings → API Keys → OpenAI. If Keychain asks, choose Always Allow to remember this version.",
                    "「設定 → API キー → OpenAI」で「アクセスを許可」を選択してください。キーチェーンの確認で「常に許可」を選ぶと、このバージョンへの許可が保存されます。"
                )
            } else {
                AppText.openAIAPIKeychainFailed(status)
            }
        }
    }
}
