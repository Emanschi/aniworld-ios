import Foundation
import Observation
import Security
import WebKit

/// Persists the optional `aniworld.to` login cookie (`remember_token`) in the iOS Keychain
/// and keeps it synchronized with `HTTPCookieStorage.shared` (used by `AniworldKit`'s `URLSession`).
///
/// Only cookies for `.aniworld.to` are stored; `HTTPCookieStorage` never sends them to external
/// video hosters (VOE / Vidmoly), even across `302` redirects from `/r?t=...`.
@MainActor
@Observable
final class AniworldAuthStore {
    private static let keychainService = "com.aniworldios.app.aniworld-auth"
    private static let keychainAccount = "remember_token"

    private struct StoredCookie: Codable {
        var name: String
        var value: String
        var expiresAt: TimeInterval?
    }

    private(set) var isSignedIn = false

    init(restoreFromKeychain: Bool = true) {
        guard restoreFromKeychain, let stored = Self.readKeychain(), !stored.value.isEmpty else {
            isSignedIn = false
            return
        }
        if let exp = stored.expiresAt, Date(timeIntervalSince1970: exp) <= Date() {
            Self.deleteKeychain()
            isSignedIn = false
            return
        }
        Self.installInSharedStorage(stored)
        isSignedIn = true
    }

    /// The login can end while the app stays in memory; the status must not say "Angemeldet" then.
    func checkExpiry() {
        guard isSignedIn, let expiry = Self.readKeychain()?.expiresAt,
              Date(timeIntervalSince1970: expiry) <= Date() else { return }
        Self.deleteKeychain()
        isSignedIn = false
    }

    /// Inspects cookies from `WKWebsiteDataStore`, syncs relevant `aniworld.to`/`cloudflare`
    /// cookies into `HTTPCookieStorage.shared`, and persists `remember_token` if present.
    @discardableResult
    func syncAndCaptureLogin(from store: WKHTTPCookieStore) async -> Bool {
        let cookies = await store.allCookies()
        var captured: StoredCookie?
        for cookie in cookies where Self.isSiteOrChallengeDomain(cookie.domain) {
            HTTPCookieStorage.shared.setCookie(cookie)
            if Self.isAuthCookie(cookie), !cookie.value.isEmpty {
                captured = StoredCookie(
                    name: cookie.name,
                    value: cookie.value,
                    expiresAt: cookie.expiresDate?.timeIntervalSince1970
                )
            }
        }
        if let captured {
            Self.writeKeychain(captured)
            isSignedIn = true
            return true
        }
        return false
    }

    /// Clears the saved account token and removes `aniworld.to` cookies from both stores.
    func signOut() async {
        Self.deleteKeychain()
        isSignedIn = false
        for cookie in HTTPCookieStorage.shared.cookies ?? [] where cookie.domain.lowercased().contains("aniworld.to") {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
        let store = WKWebsiteDataStore.default().httpCookieStore
        let webCookies = await store.allCookies()
        for cookie in webCookies where cookie.domain.lowercased().contains("aniworld.to") {
            await store.deleteCookie(cookie)
        }
    }

    static func isSiteOrChallengeDomain(_ domain: String) -> Bool {
        let lower = domain.lowercased()
        return lower.contains("aniworld.to") || lower.contains("cloudflare")
    }

    static func isAuthCookie(_ cookie: HTTPCookie) -> Bool {
        guard cookie.domain.lowercased().contains("aniworld.to") else { return false }
        return cookie.name == "remember_token" || cookie.name.hasPrefix("remember_")
    }

    private static func installInSharedStorage(_ stored: StoredCookie) {
        let expiry = stored.expiresAt.map { Date(timeIntervalSince1970: $0) }
            ?? Date(timeIntervalSinceNow: 365 * 24 * 60 * 60)
        var props: [HTTPCookiePropertyKey: Any] = [
            .domain: ".aniworld.to",
            .path: "/",
            .name: stored.name,
            .value: stored.value,
            .secure: "TRUE",
            .expires: expiry,
        ]
        props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE"
        if let cookie = HTTPCookie(properties: props) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    // MARK: Keychain

    private static func writeKeychain(_ stored: StoredCookie) {
        guard let data = try? JSONEncoder().encode(stored) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    private static func readKeychain() -> StoredCookie? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(StoredCookie.self, from: data)
    }

    private static func deleteKeychain() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
