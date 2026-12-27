import Foundation

/// What went wrong with the keyboard itself (FullKeyboard's `KeyboardHealth`): its main thread stalling, memory running
/// short, controllers outliving the app they served. Its last 500 lines and a week back at most, in the group's
/// `Library/Application Support`, which the backup carries.
nonisolated public enum KeyboardHealthLog {
    public struct Line: Codable, Sendable {
        public var at: Date
        public var text: String
        /// A `Fault`; nil in a line written before builds kept one, whose fault nobody can count.
        public var fault: String?

        public init(at: Date, text: String, fault: String? = nil) {
            self.at = at
            self.text = text
            self.fault = fault
        }
    }

    /// What a line is about, which the app's problem report counts. The text stays here: it can name an app.
    public enum Fault: String, Sendable, CaseIterable {
        case stall, memoryWarning, unexpectedEnd, stuckKey, lostDictation
        /// Worth a line, but nothing the person would have noticed.
        case other
    }

    private static let kept: TimeInterval = 7 * 86_400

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

    private static let queue = DispatchQueue(label: "com.itorah.niv.keyboard-health-log", qos: .utility)

    public static func write(_ text: String, _ fault: Fault) {
        let line = Line(at: .now, text: text, fault: fault.rawValue)
        queue.async {
            guard let file else { return }
            let kept = (file.read().value ?? []).filter { line.at.timeIntervalSince($0.at) < Self.kept }.suffix(499)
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

    /// How often each fault was noted in the last week, or nil when the log can't say.
    public static func faults() -> [Fault: Int]? {
        switch file?.read() {
        case nil, .unreadable: nil
        case .missing: [:]
        case .value(let lines): count(lines, now: .now)
        }
    }

    /// Lines without a known fault never pass for a clean week: alone, they make the answer nil.
    static func count(_ lines: [Line], now: Date) -> [Fault: Int]? {
        let recent = lines.filter { now.timeIntervalSince($0.at) < kept }
        let faults = recent.compactMap { $0.fault.flatMap(Fault.init) }
        let counts = Dictionary(faults.filter { $0 != .other }.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.isEmpty && faults.count < recent.count ? nil : counts
    }
}
