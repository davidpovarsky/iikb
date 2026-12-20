import Foundation
import KeyboardCore

// Called from MemoryStore.queue as well as the app's main actor; keep disk I/O executor-independent.
nonisolated public enum SessionLogs {
    public static let mostBytes = 64 << 20

    nonisolated public struct Saved: Identifiable, Sendable {
        public let url: URL
        public let date: Date
        public let size: Int
        public var id: URL { url }
    }

    nonisolated struct Store: Sendable {
        let library: URL?
        var folder: URL? { library?.appending(path: "SessionLogs") }

        nonisolated private enum Consent: Codable {
            case disabled
            case enabled(UUID)
            case purging(resume: Bool)
        }

        private func locked<T>(_ body: (URL) throws -> T) -> T? {
            guard let library else { return nil }
            do {
                try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
                let lock = library.appending(path: ".session-log.lock")
                let fd = open(lock.path(percentEncoded: false), O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)  // file: lock
                guard fd >= 0 else { return nil }
                defer { close(fd) }
                guard flock(fd, LOCK_EX) == 0 else { return nil }
                defer { flock(fd, LOCK_UN) }
                return try body(library.appending(path: ".session-log-consent"))
            } catch {
                return nil
            }
        }

        private func read(_ url: URL) throws -> Consent? {
            do {
                let data = try Data(contentsOf: url)  // file: typing log consent
                return try JSONDecoder().decode(Consent.self, from: data)
            } catch CocoaError.fileReadNoSuchFile {
                return nil
            }
        }

        private func write(_ state: Consent, to url: URL) throws {
            // file: typing log consent, replaced atomically before deleting sessions
            try JSONEncoder().encode(state).write(to: url, options: .atomic)
        }

        func begin(optedIn: Bool) -> UUID? {
            guard optedIn else { return nil }
            return locked { url -> UUID? in
                switch try read(url) {
                case .enabled(let generation): return generation
                case .disabled, .purging: return nil
                case nil:
                    let generation = UUID()
                    try write(.enabled(generation), to: url)
                    return generation
                }
            } ?? nil
        }

        func change(_ enabled: Bool, publish: () -> Void = {}) -> Bool {
            locked { url in
                if enabled {
                    if case .purging = try read(url) { return false }
                    try write(.enabled(UUID()), to: url)
                } else {
                    try purge(at: url, resume: false)
                }
                publish()
                return true
            } ?? false
        }

        private func purge(at url: URL, resume: Bool) throws {
            guard let folder else { throw CocoaError(.fileNoSuchFile) }
            try write(.purging(resume: resume), to: url)
            do {
                try FileManager.default.removeItem(at: folder)
            } catch CocoaError.fileNoSuchFile {}
            try write(resume ? .enabled(UUID()) : .disabled, to: url)
        }

        func deleteAll(optedIn: Bool) -> Bool {
            locked { url in
                let resume: Bool
                switch try read(url) {
                case .disabled: resume = false
                case .purging(let prior): resume = prior && optedIn
                case .enabled, nil: resume = optedIn
                }
                try purge(at: url, resume: resume)
                return true
            } ?? false
        }

        func delete(_ saved: Saved) {
            guard let folder,
                saved.url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
            else { return }
            _ = locked { url in
                if case .enabled = try read(url) { try write(.enabled(UUID()), to: url) }
                try FileManager.default.removeItem(at: saved.url)
            }
        }

        func save(_ log: SessionLog, as name: String, generation: UUID) {
            guard let folder, !name.contains("/"), log.steps.contains(where: { $0.edits != nil }) else { return }
            _ = locked { url in
                guard case .enabled(let current) = try read(url), current == generation else { return }
                try SessionLogs.persist(log, as: name, in: folder)
            }
        }
    }

    static var store: Store { Store(library: AppGroup.library) }
    static var folder: URL? { store.folder }

    static var optedIn: Bool {
        UserDefaults(suiteName: AppGroup.id)?.object(forKey: "sessionLog") as? Bool == true
    }

    public static func begin() -> UUID? {
        store.begin(optedIn: optedIn)
    }

    public static func name(at date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        return "iikb typing \(formatter.string(from: date))"
    }

    public static func save(_ log: SessionLog, as name: String) {
        save(log, as: name, generation: nil)
    }

    public static func save(_ log: SessionLog, as name: String, generation: UUID?) {
        guard let generation else { return }
        store.save(log, as: name, generation: generation)
    }

    private static func persist(_ log: SessionLog, as name: String, in directory: URL) throws {
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        StoredFile<SessionLog>(folder.appending(path: "\(name).json")).save(log)
        var kept = 0
        for saved in saved(in: folder) {
            kept += saved.size
            if kept > mostBytes { try? FileManager.default.removeItem(at: saved.url) }
        }
    }

    public static func saved() -> [Saved] {
        guard let folder else { return [] }
        return saved(in: folder)
    }

    static func saved(in folder: URL) -> [Saved] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files =
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), let size = values.fileSize,
                let date = values.contentModificationDate
            else { return nil }
            return Saved(url: url, date: date, size: size)
        }.sorted { $0.date > $1.date }
    }

    public static func delete(_ saved: Saved) {
        store.delete(saved)
    }

    @discardableResult public static func deleteAll() -> Bool {
        store.deleteAll(optedIn: optedIn)
    }
}
