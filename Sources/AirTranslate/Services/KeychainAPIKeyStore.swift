import Foundation
import Security

protocol KeychainAPIKeyStoreFailure: LocalizedError {
    static var emptyKey: Self { get }
    static var invalidStoredKey: Self { get }
    static func keychainStatus(_ status: OSStatus) -> Self
}

protocol KeychainAPIKeyStore {
    associatedtype Failure: KeychainAPIKeyStoreFailure

    static var service: String { get }
    static var account: String { get }
    static func normalizedAPIKey(_ key: String) throws -> String
}

extension KeychainAPIKeyStore {
    static func hasAPIKey() -> Bool {
        var item: CFTypeRef?
        return SecItemCopyMatching(presenceQuery() as CFDictionary, &item) == errSecSuccess
    }

    static func readAPIKey() throws -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure.keychainStatus(status) }
        guard let data = item as? Data, let key = String(data: data, encoding: .utf8) else {
            throw Failure.invalidStoredKey
        }
        return key
    }

    static func saveAPIKey(
        _ key: String,
        updateItem: (CFDictionary, CFDictionary) -> OSStatus = SecItemUpdate,
        addItem: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemAdd
    ) throws {
        let data = Data(try normalizedAPIKey(key).utf8)
        let query = baseQuery()
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let update = updateItem(query as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw Failure.keychainStatus(update) }

        let newItem = query.merging(attributes) { _, value in value }
        let add = addItem(newItem as CFDictionary, nil)
        // A concurrent first save can insert the item between the update and add.
        let status = add == errSecDuplicateItem
            ? updateItem(query as CFDictionary, attributes as CFDictionary)
            : add
        guard status == errSecSuccess else { throw Failure.keychainStatus(status) }
    }

    static func normalizedAPIKey(_ key: String) throws -> String {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw Failure.emptyKey }
        return trimmedKey
    }

    static func deleteAPIKey() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Failure.keychainStatus(status)
        }
    }

    static func presenceQuery() -> [String: Any] {
        var query = baseQuery()
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUISkip
        return query
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
