import Foundation
import Security

/// Where this device syncs to.
enum SyncTarget: Equatable {
    case folder
    case webDav(host: String, folder: String)
}

/// Address and user name are in UserDefaults, the password only in the keychain. None of it is synced.
enum WebDavCredentials {
    private static let key = "sync.webDav"
    private static let service = "com.aniworldios.app.webdav"

    private struct Stored: Codable {
        var url: String
        var user: String
        var folder: String
    }

    private static var stored: Stored? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
    }

    static var isStored: Bool { stored != nil }

    /// Without the password, which may be missing (e.g. signed with another Apple ID).
    static var summary: WebDavAccount? {
        stored.map { WebDavAccount(url: $0.url, user: $0.user, password: "", folder: $0.folder) }
    }

    static func load() -> WebDavAccount? {
        guard var account = summary, let password = password() else { return nil }
        account.password = password
        return account
    }

    /// False if the keychain refuses the password; nothing is stored then.
    static func save(_ account: WebDavAccount) -> Bool {
        clear()
        var item = query
        item[kSecValueData as String] = Data(account.password.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess,
              let data = try? JSONEncoder().encode(Stored(url: account.url, user: account.user, folder: account.folder))
        else { return false }
        UserDefaults.standard.set(data, forKey: key)
        return true
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
        SecItemDelete(query as CFDictionary)
    }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "sync"]
    }

    private static func password() -> String? {
        var item = query
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
