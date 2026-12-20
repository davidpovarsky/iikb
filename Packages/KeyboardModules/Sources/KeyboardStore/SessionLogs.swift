import CoreFoundation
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

    nonisolated public enum Status: Equatable, Sendable {
        case unavailable
        case pendingDeletion
        case off
        case enabled(UUID)

        public var generation: UUID? {
            if case .enabled(let id) = self { return id }
            return nil
        }
    }

    nonisolated struct Store: Sendable {
        let library: URL?
        var folder: URL? { library?.appending(path: "SessionLogs") }

        nonisolated private enum Consent: Codable {
            case disabled
            case enabled(UUID)
            case purging(resume: Bool)
        }

        private func excludeFromBackup(_ url: URL) {
            var file = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? file.setResourceValues(values)
        }

        private func locked<T>(_ body: (URL) throws -> T) -> T? {
            guard let library else { return nil }
            do {
                try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
                let lock = library.appending(path: ".session-log.lock")
                let newLock = !FileManager.default.fileExists(atPath: lock.path)
                let fd = open(lock.path(percentEncoded: false), O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)  // file: lock
                guard fd >= 0 else { return nil }
                defer { close(fd) }
                guard flock(fd, LOCK_EX) == 0 else { return nil }
                defer { flock(fd, LOCK_UN) }
                if newLock { excludeFromBackup(lock) }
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
            excludeFromBackup(url)
        }

        private func hasSessions() throws -> Bool {
            guard let folder else { throw CocoaError(.fileNoSuchFile) }
            do {
                return try !FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty
            } catch CocoaError.fileReadNoSuchFile {
                return false
            }
        }

        func status(legacyOptIn: Bool? = nil, migrated: () -> Void = {}) -> Status {
            locked { url in
                switch try read(url) {
                case .enabled(let generation): return .enabled(generation)
                case .disabled: return .off
                case .purging: return .pendingDeletion
                case nil:
                    guard let legacyOptIn else { return try hasSessions() ? .unavailable : .off }
                    guard legacyOptIn else {
                        do {
                            try purge(at: url, resume: false, revoked: migrated)
                        } catch {
                            if case .purging = try read(url) { return .pendingDeletion }
                            throw error
                        }
                        return .off
                    }
                    let generation = UUID()
                    try write(.enabled(generation), to: url)
                    migrated()
                    return .enabled(generation)
                }
            } ?? .unavailable
        }

        func saved() -> [Saved] {
            locked { url in
                guard case .enabled = try read(url), let folder else { return [] }
                return SessionLogs.saved(in: folder)
            } ?? []
        }

        func change(_ enabled: Bool, publish: () -> Void = {}) -> Bool {
            locked { url in
                if enabled {
                    switch try read(url) {
                    case .purging: return false
                    case nil: if try hasSessions() { return false }
                    case .disabled: if try hasSessions() { try purge(at: url, resume: false) }
                    case .enabled: break
                    }
                    try write(.enabled(UUID()), to: url)
                    publish()
                } else {
                    try purge(at: url, resume: false, revoked: publish)
                }
                return true
            } ?? false
        }

        private func purge(at url: URL, resume: Bool, revoked: () -> Void = {}) throws {
            guard let folder else { throw CocoaError(.fileNoSuchFile) }
            try write(.purging(resume: resume), to: url)
            revoked()
            do {
                try FileManager.default.removeItem(at: folder)
            } catch CocoaError.fileNoSuchFile {}
            try write(resume ? .enabled(UUID()) : .disabled, to: url)
        }

        func deleteAll(legacyOptIn: () -> Bool? = { nil }, publish: (Bool) -> Void = { _ in }) -> Bool {
            locked { url in
                let resume: Bool
                do {
                    switch try read(url) {
                    case nil: resume = legacyOptIn() == true
                    case .disabled: resume = false
                    case .purging(let prior): resume = prior
                    case .enabled: resume = true
                    }
                } catch is DecodingError {
                    resume = false
                }
                try purge(at: url, resume: resume) { publish(resume) }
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

    static var legacyOptIn: Bool? {
        guard Bundle.main.bundleIdentifier == "com.itorah.niv",
            Bundle.main.bundleURL.pathExtension == "app", let shared = UserDefaults(suiteName: AppGroup.id)
        else { return nil }
        let legacy = shared.object(forKey: "sessionLog") ?? UserDefaults.standard.object(forKey: "sessionLog")
        guard let value = legacy as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return value.boolValue
    }

    public static var status: Status { store.status() }

    public static func begin() -> UUID? {
        status.generation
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
        store.saved()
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
        store.deleteAll(legacyOptIn: { legacyOptIn })
    }
}
