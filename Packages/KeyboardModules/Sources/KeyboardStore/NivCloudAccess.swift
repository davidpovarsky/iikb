import CryptoKit
import Foundation
import Security

nonisolated public struct NivCloudSession: Codable, Sendable {
    public let token: String
    public let expiresAt: Date

    public init(token: String, expiresAt: Date) {
        self.token = token
        self.expiresAt = expiresAt
    }

    var hasValidToken: Bool {
        token.utf8.count == 43
            && token.utf8.allSatisfy {
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
            }
    }

    public var isValid: Bool { hasValidToken && expiresAt.timeIntervalSinceNow > 0 }
}

nonisolated struct NivCloudCredentialStore {
    private let service: String
    private let accessGroup: String?

    init(service: String, accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    private func query(account: String? = nil, rejected: Bool = false) -> [String: Any] {
        var result: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: rejected ? service + ".rejected" : service,
            kSecAttrSynchronizable as String: false,
        ]
        if let account { result[kSecAttrAccount as String] = account }
        if let accessGroup { result[kSecAttrAccessGroup as String] = accessGroup }
        return result
    }

    private func rejectionQuery(_ token: String) -> [String: Any] {
        let digest = SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
        return query(account: digest, rejected: true)
    }

    private func accepts(_ token: String) -> Bool {
        SecItemCopyMatching(rejectionQuery(token) as CFDictionary, nil) == errSecItemNotFound
    }

    func session() -> NivCloudSession? {
        var attributes = query(account: "installation-v2")
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data, let session = try? JSONDecoder().decode(NivCloudSession.self, from: data),
            session.isValid, accepts(session.token)
        else { return nil }
        return session
    }

    @discardableResult
    func save(_ session: NivCloudSession) -> Bool {
        guard session.isValid, accepts(session.token), let data = try? JSONEncoder().encode(session) else {
            return false
        }
        let key = query(account: "installation-v2")
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(key as CFDictionary, values as CFDictionary)
        if status != errSecSuccess {
            guard status == errSecItemNotFound,
                SecItemAdd(key.merging(values) { _, new in new } as CFDictionary, nil) == errSecSuccess
            else { return false }
        }
        return self.session()?.token == session.token
    }

    @discardableResult
    func reject(_ token: String) -> Bool {
        guard NivCloudSession(token: token, expiresAt: .distantFuture).hasValidToken else { return false }
        let values: [String: Any] = [
            kSecValueData as String: Data([1]),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemAdd(rejectionQuery(token).merging(values) { _, new in new } as CFDictionary, nil)
        return status == errSecSuccess || status == errSecDuplicateItem
    }

    @discardableResult
    func remove() -> Bool {
        let status = SecItemDelete(query(account: "installation-v2") as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { return false }
        let rejected = SecItemDelete(query(rejected: true) as CFDictionary)
        return rejected == errSecSuccess || rejected == errSecItemNotFound
    }

    func removeLegacyCode() {
        SecItemDelete(query(account: "pilot") as CFDictionary)
    }
}

nonisolated public enum NivCloudAccess {
    private static let store = NivCloudCredentialStore(
        service: "com.itorah.niv.cloud-prediction", accessGroup: AppGroup.id)

    public static func session() -> NivCloudSession? { store.session() }
    public static func load() -> String? { store.session()?.token }

    @discardableResult
    public static func save(_ session: NivCloudSession) -> Bool { store.save(session) }

    @discardableResult
    public static func reject(_ token: String) -> Bool { store.reject(token) }

    @discardableResult
    public static func remove() -> Bool { store.remove() }

    public static func removeLegacyCode() { store.removeLegacyCode() }
}
