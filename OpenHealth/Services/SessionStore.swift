import Foundation
import Security

/// What the app remembers between launches about who is signed in.
struct StoredSession: Codable, Sendable, Equatable {
    /// The Open Health server's API token.
    var token: String
    /// Apple's stable user identifier, used to check the Apple ID credential is still valid.
    var appleUserID: String
    /// Shown on Account. Kept so an offline launch still shows the name.
    var name: String?
}

protocol SessionStore: Sendable {
    func load() -> StoredSession?
    func save(_ session: StoredSession) throws
    func clear()
}

/// Keeps the session in the Keychain, on this device only.
struct KeychainSessionStore: SessionStore {
    struct Failure: Error { let status: OSStatus }

    var service = "health.openhealth.session"
    var account = "current"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func load() -> StoredSession? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    func save(_ session: StoredSession) throws {
        let data = try JSONEncoder().encode(session)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func clear() {
        SecItemDelete(query as CFDictionary)
    }
}
