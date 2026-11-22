import Foundation
import Security

/// The Sync API password, kept in the keychain and never in preferences or backups.
enum Keychain {
    private static let service = "yourownweigh.sync-password"

    private static func query(_ server: URL) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: server.absoluteString]
    }

    static func password(for server: URL) -> String? {
        var query = query(server)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func setPassword(_ password: String, for server: URL) -> Bool {
        SecItemDelete(query(server) as CFDictionary)
        var item = query(server)
        item[kSecValueData] = Data(password.utf8)
        // Readable after the first unlock so a background refresh can sign in.
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func removePassword(for server: URL) {
        SecItemDelete(query(server) as CFDictionary)
    }
}
