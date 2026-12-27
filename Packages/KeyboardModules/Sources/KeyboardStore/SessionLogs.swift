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

        private func locked<T>(_ name: String = ".session-log.lock", _ body: (URL) throws -> T) -> T? {
            guard let library else { return nil }
            do {
                try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
                let lock = library.appending(path: name)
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
                if data.isEmpty { return .purging(resume: false) }
                return try JSONDecoder().decode(Consent.self, from: data)
            } catch CocoaError.fileReadNoSuchFile {
                return nil
            }
        }

        private func write(_ state: Consent, to url: URL) throws {
            // file: typing log consent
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
                case .purging:
                    do {
                        try finishPurge(at: url, resume: false)
                        return .off
                    } catch {
                        return .pendingDeletion
                    }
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
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {}
        }

        @concurrent func makeShareFile(
            afterSession: @Sendable () -> Void = {}, afterPublish: @Sendable () -> Void = {}
        ) async throws -> URL {
            try Task.checkCancellation()
            guard let folder else { throw CocoaError(.fileNoSuchFile) }
            let directory = folder.appending(path: "Share").appending(path: UUID().uuidString)
            let part = directory.appending(path: ".pending")
            let manager = FileManager.default
            var complete = false
            defer { if !complete { try? manager.removeItem(at: directory) } }
            let snapshot = locked { url -> (UUID, [Saved], Int, FileHandle) in
                guard case .enabled(let id) = try read(url) else { throw CancellationError() }
                var skipped = 0
                let files = try SessionLogs.contents(in: folder) { skipped += 1 }
                guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }
                try Task.checkCancellation()
                try Self.removeShares(in: folder)
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
                try SessionLogs.excludeFromBackup(directory)
                try Data().write(to: part, options: .withoutOverwriting)  // file: temporary typing log
                return (id, files, skipped, try FileHandle(forWritingTo: part))  // file: temporary typing log
            }
            guard let (id, files, unavailable, output) = snapshot else {
                try Task.checkCancellation()
                throw CocoaError(.fileReadUnknown)
            }
            let first: Date
            let last: Date
            do {
                try output.write(contentsOf: Data("{\"version\":\(SessionArchive.version),\"sessions\":[".utf8))
                var writer = SessionArchive()
                var oldest: Date?
                var newest: Date?
                var skipped = unavailable
                for file in files.reversed() {
                    try Task.checkCancellation()
                    let offset = try output.offset()
                    var candidate = writer
                    guard
                        try autoreleasepool(invoking: {
                            try append(file, to: output, writer: &candidate, first: oldest == nil)
                        })
                    else {
                        try output.truncate(atOffset: offset)
                        try output.seek(toOffset: offset)
                        skipped += 1
                        continue
                    }
                    writer = candidate
                    if oldest == nil { oldest = file.date }
                    newest = file.date
                    afterSession()
                }
                try Task.checkCancellation()
                guard let oldest, let newest else {
                    throw SessionArchive.Failure.invalidLog
                }
                first = oldest
                last = newest
                try output.write(contentsOf: Data("],\"skipped\":\(skipped)}".utf8))
                try output.close()
            } catch {
                try? output.close()
                throw error
            }
            let start = SessionLogs.name(at: first)
            let end = SessionLogs.stamp(last)
            let result = directory.appending(path: "\(start) - \(end).json")
            let published = locked { url in
                try Task.checkCancellation()
                guard case .enabled(id) = try read(url) else { throw CancellationError() }
                try manager.moveItem(at: part, to: result)
                return result
            }
            guard let published else { throw CancellationError() }
            afterPublish()
            try Task.checkCancellation()
            complete = true
            return published
        }

        private func append(
            _ file: Saved, to output: FileHandle, writer: inout SessionArchive, first: Bool
        ) throws -> Bool {
            // file: one complete checkpoint, including legacy sessions larger than the recording limit
            guard let data = try? Data(contentsOf: file.url, options: .mappedIfSafe),
                let ranges = try? data.withUnsafeBytes({ try SessionArchive.stepRanges($0) }),
                let start = ranges.first?.lowerBound, let end = ranges.last?.upperBound
            else { return false }
            let metadata = data[..<start] + data[end...]
            guard var header = try? JSONSerialization.jsonObject(with: metadata) as? SessionArchive.Object,
                header.removeValue(forKey: "steps") is [Any], header["build"] is String
            else { return false }
            header["savedAt"] = file.date.ISO8601Format()
            guard var prefix = try? JSONSerialization.data(withJSONObject: header) else { return false }
            prefix.removeLast()
            prefix.append(contentsOf: #","steps":["#.utf8)
            if !first { try output.write(contentsOf: Data(",".utf8)) }
            try output.write(contentsOf: prefix)
            var hasBase = false
            for (index, range) in ranges.enumerated() {
                try Task.checkCancellation()
                let batch: Data? = autoreleasepool {
                    var array = Data("[".utf8)
                    array.append(data[range])
                    array.append(contentsOf: "]".utf8)
                    guard let steps = try? JSONSerialization.jsonObject(with: array) as? [SessionArchive.Object],
                        ranges.count == 1 || !steps.isEmpty,
                        steps.allSatisfy({ $0["input"] is SessionArchive.Object }),
                        let merged = try? writer.appendSteps(
                            steps, hasBase: &hasBase, null: NSNull(),
                            equal: {
                                ($0 as? NSObject)?.isEqual($1) == true
                            })
                    else { return nil }
                    return try? JSONSerialization.data(withJSONObject: merged)
                }
                guard let batch else { return false }
                if index > 0 { try output.write(contentsOf: Data(",".utf8)) }
                try output.write(contentsOf: batch.dropFirst().dropLast())
            }
            try output.write(contentsOf: Data("]}".utf8))
            return true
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
            // file: truncation revokes consent without allocating a replacement on a full disk
            let fd = open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
            close(fd)
            revoked()
            try finishPurge(at: url, resume: resume)
        }

        private func finishPurge(at url: URL, resume: Bool) throws {
            guard let folder else { throw CocoaError(.fileNoSuchFile) }
            let manager = FileManager.default
            do {
                for file in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                    do {
                        try manager.removeItem(at: file)
                    } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {}
                }
                try manager.removeItem(at: folder)
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {}
            if resume {
                try write(.enabled(UUID()), to: url)
            } else {
                try? write(.disabled, to: url)
            }
        }

        func deleteAll(legacyOptIn: () -> Bool? = { nil }, publish: (Bool) -> Void = { _ in }) -> Bool {
            locked { url in
                let resume: Bool
                do {
                    switch try read(url) {
                    case nil: resume = legacyOptIn() == true
                    case .disabled: resume = false
                    case .purging: resume = false
                    case .enabled: resume = true
                    }
                } catch is DecodingError {
                    resume = false
                }
                do {
                    try purge(at: url, resume: resume)
                    publish(resume)
                } catch {
                    if case .purging = try read(url) { publish(false) }
                    throw error
                }
                return true
            } ?? false
        }

        func delete(_ saved: Saved) {
            guard let folder,
                saved.url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
            else { return }
            _ = locked { url in
                try Self.removeShares(in: folder)
                if case .enabled = try read(url) { try write(.enabled(UUID()), to: url) }
                try FileManager.default.removeItem(at: saved.url)
            }
        }

        func save(_ log: SessionLog, as name: String, generation: UUID, beforePublish: () -> Void = {}) {
            guard let folder, !name.contains("/"), log.steps.contains(where: { $0.edits != nil }),
                let chunks = try? SessionLogs.encode(log)
            else { return }
            _ = locked(".session-log.writer") { _ in
                let part = folder.appending(path: ".pending")
                let output = locked { url -> FileHandle in
                    guard case .enabled(generation) = try read(url) else { throw CancellationError() }
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try SessionLogs.excludeFromBackup(folder)
                    unlink(part.path)
                    try Data().write(to: part, options: .withoutOverwriting)  // file: unpublished keyboard checkpoint
                    return try FileHandle(forWritingTo: part)  // file: unpublished keyboard checkpoint
                }
                guard let output else { return }
                defer { unlink(part.path) }
                do {
                    for chunk in chunks { try output.write(contentsOf: chunk) }
                    try output.close()
                } catch {
                    try? output.close()
                    throw error
                }
                if let start = log.startedAt.flatMap({ try? Date($0, strategy: .iso8601) }) {
                    try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: part.path)
                }
                beforePublish()
                _ = locked { url in
                    guard case .enabled(generation) = try read(url) else { return }
                    try SessionLogs.publish(part, as: name, in: folder)
                }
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

    private static func encode(_ log: SessionLog) throws -> [Data] {
        if let chunks = try encode(log, omitAllMemory: false) { return chunks }
        guard let chunks = try encode(log, omitAllMemory: true) else { throw SessionArchive.Failure.invalidLog }
        return chunks
    }

    private static func encode(_ log: SessionLog, omitAllMemory: Bool) throws -> [Data]? {
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        guard var metadata = log.checkpointHeader(omitAllMemory: omitAllMemory) else {
            throw SessionArchive.Failure.invalidLog
        }
        func header() throws -> Data {
            var data = try encoder.encode(metadata)
            data.removeLast()
            data.append(contentsOf: #","steps":["#.utf8)
            return data
        }
        let limit = 4 << 20
        var chunks = [try header()]
        var size = chunks[0].count + 2
        var count = 0
        do {
            try metadata.visitSteps(compact: true) { step in
                let data = try autoreleasepool { try encoder.encode(step) }
                let extra = data.count + (count == 0 ? 0 : 1)
                guard size + extra <= limit else { throw CheckpointFull() }
                if count > 0 { chunks.append(Data(",".utf8)) }
                chunks.append(data)
                size += extra
                count += 1
            }
        } catch is CheckpointFull {
            guard omitAllMemory else { return nil }
            while count > 0 {
                metadata.cutCheckpoint(at: count)
                size -= chunks[0].count
                chunks[0] = try header()
                size += chunks[0].count
                if size <= limit { break }
                size -= chunks.removeLast().count
                count -= 1
                if count > 0 { size -= chunks.removeLast().count }
            }
            guard log.steps.prefix(count).contains(where: { $0.edits != nil }) else { return nil }
        }
        chunks.append(Data("]}".utf8))
        return chunks
    }

    nonisolated private struct CheckpointFull: Error {}

    private static func publish(_ part: URL, as name: String, in folder: URL) throws {
        let manager = FileManager.default
        let target = folder.appending(path: "\(name).json")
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
