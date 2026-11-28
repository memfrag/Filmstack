//
//  Filmstack
//

import Foundation
import Security

enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case dataConversionFailed

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "status \(status)"
            return "Keychain error: \(message)"
        case .dataConversionFailed:
            return "Could not read the API key from Keychain."
        }
    }
}

/// Keychain-backed `APIKeyStore` for the TMDB Read Access Token.
///
/// Stored as a generic password keyed by `service` + `account`, and synced
/// through iCloud Keychain (end-to-end encrypted) so the user's other devices
/// get the key too. Where syncing isn't available (no keychain entitlement in
/// an unsigned build) it falls back to an item on this device only.
///
/// Reads and deletes match both kinds of item, so keys saved before syncing was
/// added are still found; `migrateToSynchronizable()` moves them over.
final class KeychainAPIKeyStore: APIKeyStore {

    private let service: String
    private let account: String

    init(
        service: String = "\(Bundle.main.bundleIdentifier ?? "io.apparata.Filmstack").tmdb",
        account: String = "tmdb-read-access-token"
    ) {
        self.service = service
        self.account = account
    }

    func saveTMDBToken(_ token: String) throws {
        guard let data = token.data(using: .utf8) else {
            throw KeychainError.dataConversionFailed
        }

        // Replace any existing item, synced or not, so save is idempotent.
        try deleteTMDBToken()

        var synced = query(.synced)
        synced[kSecValueData as String] = data
        synced[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(synced as CFDictionary, nil)
        if status == errSecSuccess {
            return
        }
        guard status == errSecMissingEntitlement else {
            throw KeychainError.unexpectedStatus(status)
        }

        // No keychain entitlement (e.g. an unsigned build): keep it on this device.
        var local = query(.local)
        local[kSecValueData as String] = data
        local[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let localStatus = SecItemAdd(local as CFDictionary, nil)
        guard localStatus == errSecSuccess else {
            throw KeychainError.unexpectedStatus(localStatus)
        }
    }

    func loadTMDBToken() throws -> String? {
        try find(.synced)?.token ?? find(.local)?.token
    }

    func deleteTMDBToken() throws {
        for kind in [ItemKind.synced, .local] {
            let status = SecItemDelete(query(kind) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound || status == errSecMissingEntitlement else {
                throw KeychainError.unexpectedStatus(status)
            }
        }
    }

    /// Re-saves a key that's only on this device as a synced one, so devices
    /// set up before syncing was added share their key from now on.
    func migrateToSynchronizable() {
        guard (try? find(.synced)) == nil,
              let token = try? find(.local)?.token else {
            return
        }
        try? saveTMDBToken(token)
    }

    // MARK: - Queries

    private enum ItemKind {
        /// Synced through iCloud Keychain.
        case synced
        /// On this device only (the pre-sync item, or the unsigned-build fallback).
        case local
    }

    private struct Found {
        var token: String
    }

    private func find(_ kind: ItemKind) throws -> Found? {
        var query = query(kind)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        if status == errSecItemNotFound || status == errSecMissingEntitlement {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        guard let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            throw KeychainError.dataConversionFailed
        }
        return Found(token: token)
    }

    private func query(_ kind: ItemKind) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        switch kind {
        case .synced:
            query[kSecAttrSynchronizable as String] = true
            // Synced items live in the data protection keychain (the only one on iOS).
            query[kSecUseDataProtectionKeychain as String] = true
        case .local:
            // On the Mac this is the login keychain the key was first saved in.
            query[kSecAttrSynchronizable as String] = false
        }
        return query
    }
}
