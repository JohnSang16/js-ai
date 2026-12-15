import Foundation
import Security

/// The backend address and token live in the Keychain only, never in source control or UserDefaults.
enum Keychain {
    private static let service = "com.johnsang.dailyagent"
    /// The app group doubles as a keychain access group, so the widget can read the address and token too.
    static let group = "group.com.johnsang.dailyagent"

    static func set(_ value: String, for account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        add[kSecAttrAccessGroup as String] = group
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Items saved before the widget existed sit in the app's private group: rewrite them into the shared one.
    static func shareWithWidget() {
        for a in ["baseURL", "token"] { if let v = get(a) { set(v, for: a) } }
    }
}
