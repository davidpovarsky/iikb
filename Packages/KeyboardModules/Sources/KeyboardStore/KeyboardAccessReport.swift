import Foundation
import notify

/// Evidence from the real keyboard extension, rather than inferring permissions from clipboard history.
/// The signal contains only timestamp and flags. A successful clipboard read is observed, never probed for this report.
public struct KeyboardAccessReport: Codable, Sendable, Equatable {
    public var at: UInt64
    public var fullAccess: Bool
    public var groupAvailable: Bool
    public var pasteObserved: Bool?

    private static var hostIdentifier: String {
        let bundle = Bundle.main
        if bundle.bundleURL.pathExtension == "appex",
            let host = Bundle(url: bundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent()),
            let identifier = host.bundleIdentifier {
            return identifier
        }
        return bundle.bundleIdentifier ?? "com.itorah.iikblab"
    }

    private static var signal: String { hostIdentifier + ".keyboard.access-observation" }
    private static let lastKey = "keyboard.access.observation"
    private static let token: Int32 = {
        var value: Int32 = 0
        return notify_register_check(signal, &value) == 0 ? value : -1
    }()

    private var packed: UInt64 {
        (at << 5) | 1 | (fullAccess ? 2 : 0) | (groupAvailable ? 4 : 0)
            | (pasteObserved == nil ? 0 : 8) | (pasteObserved == true ? 16 : 0)
    }

    private init?(packed: UInt64) {
        guard packed & 1 != 0, packed >> 5 > 0 else { return nil }
        at = packed >> 5
        fullAccess = packed & 2 != 0
        groupAvailable = packed & 4 != 0
        pasteObserved = packed & 8 == 0 ? nil : packed & 16 != 0
    }

    public init(at: UInt64, fullAccess: Bool, groupAvailable: Bool, pasteObserved: Bool?) {
        self.at = at
        self.fullAccess = fullAccess
        self.groupAvailable = groupAvailable
        self.pasteObserved = pasteObserved
    }

    private static var receipt: StoredFile<KeyboardAccessReport>? {
        AppGroup.library.map { StoredFile($0.appending(path: "keyboard-access-observation.json")) }
    }

    /// Called on appearance and after actual paste operations. A nil paste value does not invent an observation.
    public static func publish(fullAccess: Bool, pasteObserved: Bool? = nil) {
        let previous = UserDefaults.standard.object(forKey: lastKey) as? NSNumber
        let last = previous.flatMap { Self(packed: $0.uint64Value) }
        var value = Self(at: UInt64(Date.now.timeIntervalSince1970 * 1000), fullAccess: fullAccess,
                         groupAvailable: fullAccess && AppGroup.library != nil,
                         pasteObserved: fullAccess ? pasteObserved ?? last?.pasteObserved : nil)
        if value.groupAvailable, receipt?.save(value) != true { value.groupAvailable = false }
        UserDefaults.standard.set(NSNumber(value: value.packed), forKey: lastKey)
        if token >= 0 { notify_set_state(token, value.packed) }
        notify_post(signal)
    }

    /// The newest observed extension state; not a claim that iOS has not changed the switches since.
    public static func latest() -> Self? {
        var state: UInt64 = 0
        let notified = token >= 0 && notify_get_state(token, &state) == 0 ? Self(packed: state) : nil
        let shared = receipt?.read().value
        let previous = (UserDefaults.standard.object(forKey: lastKey) as? NSNumber)
            .flatMap { Self(packed: $0.uint64Value) }
        let recent = [notified, shared, previous].compactMap { $0 }.max { $0.at < $1.at }
        if let recent { UserDefaults.standard.set(NSNumber(value: recent.packed), forKey: lastKey) }
        return recent
    }

    public static func observe(_ handler: @escaping @MainActor @Sendable () -> Void) -> Int32 {
        var token: Int32 = 0
        notify_register_dispatch(signal, &token, .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
        return token
    }
}
