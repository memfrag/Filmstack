//
//  Filmstack
//

import Foundation
import Security
import Testing
@testable import Filmstack

/// Exercises the real Keychain under a throwaway service name, so the user's
/// own TMDB key is never touched.
@Suite(.serialized)
struct KeychainAPIKeyStoreTests {

    private let service = "io.apparata.Filmstack.tests.\(UUID().uuidString)"
    private let account = "tmdb-read-access-token"
    private var store: KeychainAPIKeyStore {
        KeychainAPIKeyStore(service: service, account: account)
    }

    @Test func savesLoadsAndDeletes() throws {
        defer { try? store.deleteTMDBToken() }

        #expect(try store.loadTMDBToken() == nil)
        try store.saveTMDBToken("first")
        #expect(try store.loadTMDBToken() == "first")

        try store.saveTMDBToken("second")
        #expect(try store.loadTMDBToken() == "second")

        try store.deleteTMDBToken()
        #expect(try store.loadTMDBToken() == nil)
    }

    @Test func migrationKeepsTheKey() throws {
        defer { try? store.deleteTMDBToken() }

        try store.saveTMDBToken("key")
        store.migrateToSynchronizable()
        #expect(try store.loadTMDBToken() == "key")
    }

    #if os(iOS)
    @Test func savesASyncedItem() throws {
        defer { try? store.deleteTMDBToken() }

        try store.saveTMDBToken("key")
        #expect(itemExists(synchronizable: true))
        #expect(!itemExists(synchronizable: false))
    }

    @Test func migratesALocalOnlyItem() throws {
        defer { try? store.deleteTMDBToken() }

        // A key saved the way the app did before syncing was added.
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data("old".utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        #expect(SecItemAdd(add as CFDictionary, nil) == errSecSuccess)
        #expect(itemExists(synchronizable: false))

        store.migrateToSynchronizable()

        #expect(itemExists(synchronizable: true))
        #expect(!itemExists(synchronizable: false))
        #expect(try store.loadTMDBToken() == "old")
    }

    private func itemExists(synchronizable: Bool) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: synchronizable
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }
    #endif
}
