import Foundation
import Security

nonisolated enum InstallID {
    // Never substitute a new ID on a read error (for example before first unlock).
    static func current() -> String? {
        let key: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.nonauthors.centre.install",
            kSecAttrAccount as String: "install"
        ]
        var query = key
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            let id = UUID().uuidString
            var entry = key
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            entry[kSecValueData as String] = Data(id.utf8)
            switch SecItemAdd(entry as CFDictionary, nil) {
            case errSecSuccess:
                return id
            case errSecDuplicateItem:
                // Another request won the first-use race.
                guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
            default:
                return nil
            }
        } else if status != errSecSuccess {
            return nil
        }
        guard let data = item as? Data, let id = String(data: data, encoding: .utf8),
              UUID(uuidString: id) != nil else { return nil }
        return id
    }
}
