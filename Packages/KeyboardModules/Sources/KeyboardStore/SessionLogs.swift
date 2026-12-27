import CoreFoundation
import Foundation
import KeyboardCore

// Called from MemoryStore.queue as well as the app's main actor; keep disk I/O executor-independent.
nonisolated public enum SessionLogs {
    public static let mostBytes = 64 << 20

    nonisolated public struct Archive: Sendable {
        public let first: Date
        public let last: Date
        public let sessions: Int
        public let size: Int

        init?(_ files: [Saved]) {
            guard let first = files.last, let last = files.first else { return nil }
            self.first = first.date
            self.last = last.date
            sessions = files.count
            size = files.reduce(0) { $0 + $1.size }
        }
    }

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
                if newLock { try? SessionLogs.excludeFromBackup(lock) }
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
            try? SessionLogs.excludeFromBackup(url)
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

        func archive() -> Archive? { Archive(saved()) }

        fileprivate static func removeShares(in folder: URL) throws {
            do {
                try FileManager.default.removeItem(at: folder.appending(path: "Share"))
            } catch CocoaError.fileNoSuchFile {}
        }

        func makeShareFile(afterSession: @escaping @Sendable () -> Void = {}) async throws -> URL {
            try await Task.detached(priority: .userInitiated) {
                try self.share(afterSession: afterSession)
            }.value
        }

        private func share(afterSession: () -> Void) throws -> URL {
            guard let folder else { throw CocoaError(.fileNoSuchFile) }
            let directory = folder.appending(path: "Share")
            let part = directory.appending(path: UUID().uuidString)
            let manager = FileManager.default
            let snapshot = locked { url -> (UUID, [Saved], Int, FileHandle) in
                guard case .enabled(let id) = try read(url) else { throw CancellationError() }
                var skipped = 0
                let files = try SessionLogs.contents(in: folder) { skipped += 1 }
                guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }
                try Self.removeShares(in: folder)
                try manager.createDirectory(at: directory, withIntermediateDirectories: false)
                try SessionLogs.excludeFromBackup(directory)
                try Data().write(to: part, options: .withoutOverwriting)  // file: temporary typing log
                return (id, files, skipped, try FileHandle(forWritingTo: part))  // file: temporary typing log
            }
            guard let (id, files, unavailable, output) = snapshot else { throw CocoaError(.fileReadUnknown) }
            defer { try? manager.removeItem(at: part) }
            let first: Date
            let last: Date
            do {
                try output.write(contentsOf: Data("{\"version\":\(SessionArchive.version),\"sessions\":[".utf8))
                var writer = SessionArchive()
                var included = [Saved]()
                var skipped = unavailable
                for file in files.reversed() {
                    let entry: Data
                    do {
                        entry = try autoreleasepool {
                            let data = try Data(contentsOf: file.url, options: .mappedIfSafe)  // file: typing log
                            guard var session = try JSONSerialization.jsonObject(with: data) as? SessionArchive.Object,
                                let steps = session["steps"] as? [SessionArchive.Object],
                                steps.allSatisfy({ $0["input"] is SessionArchive.Object })
                            else { throw SessionArchive.Failure.invalidLog }
                            session["savedAt"] = file.date.ISO8601Format()
                            var candidate = writer
                            let merged = try candidate.append(session, null: NSNull()) {
                                ($0 as? NSObject)?.isEqual($1) == true
                            }
                            let encoded = try JSONSerialization.data(withJSONObject: merged)
                            writer = candidate
                            return encoded
                        }
                    } catch {
                        skipped += 1
                        continue
                    }
                    if !included.isEmpty { try output.write(contentsOf: Data(",".utf8)) }
                    try output.write(contentsOf: entry)
                    included.append(file)
                    afterSession()
                }
                guard let oldest = included.first, let newest = included.last else {
                    throw SessionArchive.Failure.invalidLog
                }
                first = oldest.date
                last = newest.date
                try output.write(contentsOf: Data("],\"skipped\":\(skipped)}".utf8))
                try output.close()
            } catch {
                try? output.close()
                throw error
            }
            let start = SessionLogs.name(at: first)
            let end = SessionLogs.stamp(last)
            let result = directory.appending(path: "\(start) - \(end).json")
            guard
                let published = locked({ url -> URL in
                    guard case .enabled(id) = try read(url) else { throw CancellationError() }
                    try manager.moveItem(at: part, to: result)
                    return result
                })
            else { throw CancellationError() }
            return published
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
                try Self.removeShares(in: folder)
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
        "iikb typing " + stamp(date)
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        return formatter.string(from: date)
    }

    public static func save(_ log: SessionLog, as name: String) {
        save(log, as: name, generation: nil)
    }

    public static func save(_ log: SessionLog, as name: String, generation: UUID?) {
        guard let generation else { return }
        store.save(log, as: name, generation: generation)
    }

    private static func excludeFromBackup(_ url: URL) throws {
        var file = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
    }

    private static func persist(_ log: SessionLog, as name: String, in folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        let data = try encoder.encode(log.compacted())
        guard data.count <= mostBytes else { return }
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try excludeFromBackup(folder)
        let target = folder.appending(path: "\(name).json")
        let part = folder.appending(path: ".pending")
        unlink(part.path)
        defer { unlink(part.path) }
        try data.write(to: part, options: .withoutOverwriting)  // file: unpublished keyboard checkpoint
        if let start = log.startedAt.flatMap({ try? Date($0, strategy: .iso8601) }) {
            try manager.setAttributes([.modificationDate: start], ofItemAtPath: part.path)
        }
        guard rename(part.path, target.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        var kept = 0
        let files = try contents(in: folder)
        let expired = files.filter { saved in
            kept += saved.size
            return kept > mostBytes
        }
        if !expired.isEmpty { try Store.removeShares(in: folder) }
        for file in expired.reversed() { try manager.removeItem(at: file.url) }
    }

    public static func archive() -> Archive? { store.archive() }

    public static func makeShareFile() async throws -> URL { try await store.makeShareFile() }

    public static func saved() -> [Saved] {
        store.saved()
    }

    static func saved(in folder: URL) -> [Saved] {
        (try? contents(in: folder, onUnreadable: {})) ?? []
    }

    private static func contents(in folder: URL, onUnreadable: (() -> Void)? = nil) throws -> [Saved] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        return try files.filter { $0.pathExtension == "json" }.compactMap { url -> Saved? in
            do {
                let values = try url.resourceValues(forKeys: keys)
                guard let size = values.fileSize, let date = values.contentModificationDate
                else { throw CocoaError(.fileReadUnknown) }
                return Saved(url: url, date: date, size: size)
            } catch {
                guard let onUnreadable else { throw error }
                onUnreadable()
                return nil
            }
        }.sorted { $0.date == $1.date ? $0.url.lastPathComponent > $1.url.lastPathComponent : $0.date > $1.date }
    }

    public static func delete(_ saved: Saved) {
        store.delete(saved)
    }

    @discardableResult public static func deleteAll() -> Bool {
        store.deleteAll(legacyOptIn: { legacyOptIn })
    }
}
