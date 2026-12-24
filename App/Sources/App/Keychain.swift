import Foundation
import Security

/// Secrets (the Fly.io token, the Reacher secret, the proxy password) in the login keychain, never in defaults.
/// Uses the file-based login keychain: the data protection keychain needs an application-identifier
/// entitlement (a provisioning profile), which a Developer ID app doesn't carry, and fails with -34018.
enum Keychain {
    static let service = "com.macloving.mailsure"

    #if DEBUG
    /// Offscreen renders and unit tests never read or change the person's secrets.
    nonisolated(unsafe) static var isOff = MailSureApp.isHostingUnitTests
    #endif

    enum Item: String {
        case flyToken = "fly-token"
        /// The secret of the server MailSure deployed on Fly.io.
        case reacherSecret = "reacher-secret"
        /// The secret of the person's own Reacher server.
        case customSecret = "custom-reacher-secret"
        case proxyPassword = "proxy-password"
        /// The app password of the mailbox that sends test emails.
        case mailboxPassword = "mailbox-password"
    }

    static func read(_ item: Item) -> String? {
        #if DEBUG
        if isOff { return nil }
        #endif
        var query = baseQuery(item)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ value: String?, for item: Item) -> Bool {
        #if DEBUG
        if isOff { return true }
        #endif
        guard let value, !value.isEmpty else {
            SecItemDelete(baseQuery(item) as CFDictionary)
            return true
        }
        let data = Data(value.utf8)
        let status = SecItemUpdate(baseQuery(item) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery(item)
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    private static func baseQuery(_ item: Item) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: item.rawValue,
        ]
    }
}
