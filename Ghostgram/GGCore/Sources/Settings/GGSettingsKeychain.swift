import Foundation
import Security

/// A single backup of the exported mod settings kept in the iOS Keychain. Unlike the files in the
/// container it survives reinstalling the app, so it can restore settings through the import
/// screen's diff. The item is accessible after the first unlock only on this device.
public enum GGSettingsKeychain {
    public static let service = "org.spygram.settings.backup"
    private static let account = "mods"

    /// Serialises access: export and import can run from different screens at the same time, and
    /// a delete + add fallback must not interleave with another save.
    private static let lock = NSLock()

    private static var baseQuery: [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: GGSettingsKeychain.service,
            kSecAttrAccount as String: GGSettingsKeychain.account
        ]
    }

    /// Writes the backup and reports success only when the copy reads back byte for byte.
    @discardableResult
    public static func save(_ data: Data) -> Bool {
        guard !data.isEmpty else {
            return false
        }
        lock.lock()
        defer { lock.unlock() }

        // Updating only kSecValueData keeps the item's class and accessibility: passing
        // kSecAttrAccessible to SecItemUpdate fails with errSecParam, which used to leave an
        // existing backup silently unwritten.
        let attributes: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = addItem(data)
        }
        if status != errSecSuccess && status != errSecInteractionNotAllowed {
            // An existing item Security refuses to update (wrong class, corrupted attributes):
            // rebuild it from scratch.
            SecItemDelete(baseQuery as CFDictionary)
            status = addItem(data)
        }
        guard status == errSecSuccess else {
            return false
        }
        return loadUnlocked() == data
    }

    private static func addItem(_ data: Data) -> OSStatus {
        var query = baseQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil)
    }

    public static func load() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked()
    }

    private static func loadUnlocked() -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne as Any
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else {
            return nil
        }
        return item as? Data
    }

    /// Size of the stored backup in bytes, read from the same item as `load()`.
    public static func byteCount() -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked()?.count
    }

    /// When the current backup was written, read from the keychain item's metadata so the
    /// value survives reinstalls and needs no second item.
    public static func savedAt() -> Date? {
        lock.lock()
        defer { lock.unlock() }
        var query = baseQuery
        query[kSecReturnAttributes as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne as Any
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let attributes = item as? [String: Any] else {
            return nil
        }
        return attributes[kSecAttrModificationDate as String] as? Date ?? attributes[kSecAttrCreationDate as String] as? Date
    }

    /// Removes the backup; a missing item counts as success.
    @discardableResult
    public static func delete() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let status = SecItemDelete(baseQuery as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
