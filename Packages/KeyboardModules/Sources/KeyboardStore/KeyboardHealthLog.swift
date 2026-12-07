import Foundation

/// What went wrong with the keyboard itself (FullKeyboard's `KeyboardHealth`): its main thread stalling, memory running
/// short, controllers outliving the app they served. Its last 500 lines and a week back at most, in the group's
/// `Library/Application Support`, which the backup carries.
nonisolated public enum KeyboardHealthLog {
    public struct Line: Codable, Sendable {
        public var at: Date
        public var text: String
    }

    /// Written while a keyboard is on screen and cleared when it hides: if a newer process still finds an earlier one,
    /// iOS ended that keyboard process while it was on screen.
    public struct Breadcrumb: Codable, Sendable {
        public var pid: Int32
        public var app: String?
        public var at: Date
        public var alive: Int
        public var availableMB: Int

        public init(pid: Int32, app: String?, at: Date = .now, alive: Int, availableMB: Int) {
            self.pid = pid
            self.app = app
            self.at = at
            self.alive = alive
            self.availableMB = availableMB
        }
    }

    private static var file: StoredFile<[Line]>? {
        AppGroup.library.map { StoredFile($0.appending(path: "Application Support/keyboard-health.json")) }
    }

    private static var breadcrumbFile: StoredFile<Breadcrumb>? {
        AppGroup.library.map { StoredFile($0.appending(path: "Application Support/keyboard-alive.json")) }
    }

    private static let queue = DispatchQueue(label: "com.itorah.iikblab.keyboard-health-log", qos: .utility)

    public static func write(_ text: String) {
        let line = Line(at: .now, text: text)
        queue.async {
            guard let file else { return }
            let kept = (file.read().value ?? []).filter { line.at.timeIntervalSince($0.at) < 7 * 86_400 }.suffix(499)
            file.save(kept + [line])
        }
    }

    public static func markShown(_ breadcrumb: Breadcrumb, onKilled: @escaping @Sendable (Breadcrumb) -> Void) {
        queue.async {
            guard let breadcrumbFile else { return }
            if let prior = breadcrumbFile.read().value, prior.pid != breadcrumb.pid {
                onKilled(prior)
            }
            breadcrumbFile.save(breadcrumb)
        }
    }

    public static func clearShown(pid: Int32) {
        queue.async {
            guard let breadcrumbFile else { return }
            if let prior = breadcrumbFile.read().value, prior.pid != pid { return }
            breadcrumbFile.remove()
        }
    }

    public static func read() -> [Line] {
        file?.read().value ?? []
    }
}
