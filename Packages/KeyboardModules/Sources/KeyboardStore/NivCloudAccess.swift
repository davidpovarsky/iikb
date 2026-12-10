import Foundation
import Security

/// The app and extension share only this pilot access code via the existing App Group Keychain.
nonisolated public enum NivCloudAccess {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.itorah.niv.cloud-prediction",
         kSecAttrAccount as String: "pilot",
         kSecAttrAccessGroup as String: AppGroup.id,
         kSecAttrSynchronizable as String: false]
    }

    public static func valid(_ code: String) -> Bool {
        code.utf8.count == 43 && code.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }

    public static func load() -> String? {
        var attributes = query
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data, let code = String(data: data, encoding: .utf8), valid(code)
        else { return nil }
        return code
    }

    @discardableResult
    public static func save(_ code: String) -> Bool {
        guard valid(code) else { return false }
        let values: [String: Any] = [kSecValueData as String: Data(code.utf8),
                                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        return SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    public static func remove() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
