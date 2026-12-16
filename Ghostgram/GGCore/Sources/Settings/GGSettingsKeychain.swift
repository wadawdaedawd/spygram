import Foundation
import Security

/// A single backup of the exported mod settings kept in the iOS Keychain. Unlike the files in the
/// container it survives reinstalling the app, so it can restore settings through the import
/// screen's diff. The item is accessible after the first unlock only on this device.
public enum GGSettingsKeychain {
    public static let service = "org.spygram.settings.backup"
    private static let account = "mods"

    private static var baseQuery: [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: GGSettingsKeychain.service,
            kSecAttrAccount as String: GGSettingsKeychain.account
        ]
    }

    public static func save(_ data: Data) -> Bool {
        let query = GGSettingsKeychain.baseQuery
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecSuccess {
            status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        } else if status == errSecItemNotFound {
            var add = query
            add.merge(attributes) { _, new in new }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        return status == errSecSuccess
    }

    public static func load() -> Data? {
        var query = GGSettingsKeychain.baseQuery
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne as Any
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else {
            return nil
        }
        return item as? Data
    }

    /// When the current backup was written, read from the keychain item's metadata so the
    /// value survives reinstalls and needs no second item.
    public static func savedAt() -> Date? {
        var query = GGSettingsKeychain.baseQuery
        query[kSecReturnAttributes as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne as Any
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let attributes = item as? [String: Any] else {
            return nil
        }
        return attributes[kSecAttrModificationDate as String] as? Date ?? attributes[kSecAttrCreationDate as String] as? Date
    }
}
