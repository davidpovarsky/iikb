import Foundation
import Security

nonisolated public struct NivCloudSession: Codable, Sendable {
    public let token: String
    public let expiresAt: Date

    public init(token: String, expiresAt: Date) {
        self.token = token
        self.expiresAt = expiresAt
    }

    public var isValid: Bool {
        token.utf8.count == 43
            && token.utf8.allSatisfy {
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
            } && expiresAt.timeIntervalSinceNow > 0
    }
}

/// Installation-scoped credential, available to the containing app and extension only.
nonisolated public enum NivCloudAccess {
    private static func query(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.itorah.niv.cloud-prediction",
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: AppGroup.id,
            kSecAttrSynchronizable as String: false,
        ]
    }

    public static func session() -> NivCloudSession? {
        var attributes = query(account: "installation-v2")
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data, let session = try? JSONDecoder().decode(NivCloudSession.self, from: data),
            session.isValid
        else { return nil }
        return session
    }

    public static func load() -> String? { session()?.token }

    @discardableResult
    public static func save(_ session: NivCloudSession) -> Bool {
        guard session.isValid, let data = try? JSONEncoder().encode(session) else { return false }
        let key = query(account: "installation-v2")
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(key as CFDictionary, values as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        return SecItemAdd(key.merging(values) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    public static func remove() -> Bool {
        let status = SecItemDelete(query(account: "installation-v2") as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    public static func removeLegacyCode() {
        SecItemDelete(query(account: "pilot") as CFDictionary)
    }
}
