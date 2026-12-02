import Foundation
import Security
import Testing
@testable import AirTranslate

struct APIKeyStoreWriteTests {
    private enum TestStore: KeychainAPIKeyStore {
        typealias Failure = MetaAPIKeyStoreError

        static let service = "AirTranslate.Tests.APIKeyStoreWrite"
        static let account = "TEST_PLACEHOLDER"
    }

    @Test func failedUpdateDoesNotAttemptToInsert() {
        #expect(throws: MetaAPIKeyStoreError.self) {
            try TestStore.saveAPIKey(
                "test-placeholder",
                updateItem: { _, _ in errSecAuthFailed },
                addItem: { _, _ in
                    Issue.record("A failed update of an existing item must not try to add it.")
                    return errSecSuccess
                }
            )
        }
    }

    @Test func concurrentFirstSaveRetriesTheUpdate() throws {
        var calls: [String] = []
        let expectedData = Data("test-placeholder".utf8)
        try TestStore.saveAPIKey(
            " test-placeholder ",
            updateItem: { query, attributes in
                calls.append("update")
                #expect((query as NSDictionary)[kSecAttrService] as? String == TestStore.service)
                #expect((attributes as NSDictionary)[kSecValueData] as? Data == expectedData)
                return calls.count == 1 ? errSecItemNotFound : errSecSuccess
            },
            addItem: { query, _ in
                calls.append("add")
                #expect((query as NSDictionary)[kSecAttrAccount] as? String == TestStore.account)
                #expect((query as NSDictionary)[kSecValueData] as? Data == expectedData)
                return errSecDuplicateItem
            }
        )
        #expect(calls == ["update", "add", "update"])
    }
}
