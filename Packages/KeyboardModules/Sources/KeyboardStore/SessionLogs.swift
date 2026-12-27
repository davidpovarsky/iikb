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
            try? withLock(name, body)
        }

        private func withLock<T>(_ name: String = ".session-log.lock", _ body: (URL) throws -> T) throws -> T {
            guard let library else { throw CocoaError(.fileNoSuchFile) }
            let manager = FileManager.default
            try manager.createDirectory(at: library, withIntermediateDirectories: true)
            let lock = library.appending(path: name)
            let consent = library.appending(path: ".session-log-consent")
            let creating = !manager.fileExists(atPath: lock.path)
            var directory: Int32 = -1
            defer { if directory >= 0 { close(directory) } }
            if creating, name == ".session-log.lock" {
                directory = open(library.path, O_RDONLY | O_NOFOLLOW)
                guard directory >= 0, flock(directory, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
            }
            let fd = open(lock.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)  // file: lock
            if fd < 0, errno == ENOSPC, directory >= 0 { return try body(consent) }
            guard fd >= 0 else { throw CocoaError(.fileLocking) }
            defer { close(fd) }
            guard flock(fd, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
            if creating { try? SessionLogs.excludeFromBackup(lock) }
            return try body(consent)
        }

        private func read(_ url: URL) -> Consent? {
            do {
                let data = try Data(contentsOf: url)  // file: typing log consent
                return try JSONDecoder().decode(Consent.self, from: data)
            } catch CocoaError.fileReadNoSuchFile {
                return nil
            } catch {
                return .disabled
            }
        }

        private func write(_ state: Consent, to url: URL) throws {
            let data = try JSONEncoder().encode(state)
            do {
                try data.write(to: url, options: .atomic)  // file: typing log consent
            } catch {
                switch state {
                case .purging: break
                case .enabled:
                    guard (error as? CocoaError)?.code == .fileWriteOutOfSpace,
                        case .enabled = read(url)
                    else { throw error }
                case .disabled: throw error
                }
                // file: revoke or rotate existing consent when no replacement can be allocated
                let fd = open(url.path, O_WRONLY | O_NOFOLLOW)
                guard fd >= 0 else { throw error }
                let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                let length = try file.seekToEnd()
                try file.seek(toOffset: 0)
                var record = data
                if length > data.count, length <= 4096 {
                    record.append(contentsOf: repeatElement(32, count: Int(length) - data.count))
                }
                try file.write(contentsOf: record)
                if length > record.count { try file.truncate(atOffset: UInt64(record.count)) }
                try file.close()
            }
            // An atomic write keeps the old file's permissions: replacing an unreadable consent stays unreadable.
            chmod(url.path, 0o600)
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
                switch read(url) {
                case .enabled(let generation): return .enabled(generation)
                case .disabled: return .off
                case .purging: return .pendingDeletion
                case nil:
                    guard let legacyOptIn else { return try hasSessions() ? .unavailable : .off }
                    guard legacyOptIn else {
                        try write(.disabled, to: url)
                        migrated()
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
                guard case .enabled = read(url), let folder else { return [] }
                return SessionLogs.saved(in: folder)
            } ?? []
        }

        private static let process = UUID().uuidString + "-"

        func archive() -> Archive? {
            maintain()
            return Archive(saved())
        }

        func maintain() {
            guard Bundle.main.bundleURL.pathExtension != "appex" else { return }
            _ = locked { url in
                switch read(url) {
                case .purging: try finishPurge(at: url, resume: false)
                case .enabled: if let folder { try Self.removeAbandonedShares(in: folder) }
                case .disabled, nil: break
                }
            }
        }

        private static func removeAbandonedShares(in folder: URL) throws {
            let manager = FileManager.default
            do {
                let share = folder.appending(path: "Share")
                for file in try manager.contentsOfDirectory(at: share, includingPropertiesForKeys: nil)
                where !file.lastPathComponent.hasPrefix(process) {
                    try manager.removeItem(at: file)
                }
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {}
        }

        func finishSharing(_ file: URL) {
            let directory = file.deletingLastPathComponent()
            guard Bundle.main.bundleURL.pathExtension != "appex", let folder,
                directory.lastPathComponent.hasPrefix(Self.process),
                directory.deletingLastPathComponent().standardizedFileURL.path
                    == folder.appending(path: "Share").standardizedFileURL.path
            else { return }
            _ = locked { _ in try FileManager.default.removeItem(at: directory) }
        }

        fileprivate static func removeShares(in folder: URL) throws {
            do {
                try FileManager.default.removeItem(at: folder.appending(path: "Share"))
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {}
        }

        @concurrent func makeShareFile(
            afterSession: @Sendable () -> Void = {}, afterPublish: @Sendable () -> Void = {}
        ) async throws -> URL {
            try Task.checkCancellation()
            guard Bundle.main.bundleURL.pathExtension != "appex", let folder else { throw CocoaError(.fileNoSuchFile) }
            let directory = folder.appending(path: "Share").appending(path: Self.process + UUID().uuidString)
            let part = directory.appending(path: ".pending")
            let manager = FileManager.default
            var complete = false
            defer { if !complete { try? manager.removeItem(at: directory) } }
            let snapshot = locked { url -> (UUID, [Saved], Int, FileHandle) in
                guard case .enabled(let id) = read(url) else { throw CancellationError() }
                try Task.checkCancellation()
                try Self.removeAbandonedShares(in: folder)
                var skipped = 0
                let files = try SessionLogs.contents(in: folder) { skipped += 1 }
                guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }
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
                var run: SessionArchive.Run?
                var oldest: Date?
                var newest: Date?
                var skipped = unavailable
                for file in files.reversed() {
                    try Task.checkCancellation()
                    let offset = try output.offset()
                    var candidate = writer
                    var pending = run
                    guard
                        try autoreleasepool(invoking: {
                            try append(file, to: output, writer: &candidate, run: &pending, first: oldest == nil)
                        })
                    else {
                        try output.truncate(atOffset: offset)
                        try output.seek(toOffset: offset)
                        skipped += 1
                        continue
                    }
                    writer = candidate
                    run = pending
                    if oldest == nil { oldest = file.date }
                    newest = file.date
                    afterSession()
                }
                try Task.checkCancellation()
                guard let oldest, let newest else {
                    throw SessionArchive.Failure.invalidLog
                }
                try finish(run, to: output)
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
                guard case .enabled(id) = read(url) else { throw CancellationError() }
                try manager.moveItem(at: part, to: result)
                return result
            }
            guard let published else { throw CancellationError() }
            afterPublish()
            try Task.checkCancellation()
            complete = true
            return published
        }

        private func finish(_ run: SessionArchive.Run?, to output: FileHandle) throws {
            guard let run else { return }
            var suffix = try JSONSerialization.data(withJSONObject: run.header)
            suffix.replaceSubrange(0..<1, with: "],".utf8)
            try output.write(contentsOf: suffix)
        }

        private func append(
            _ file: Saved, to output: FileHandle, writer: inout SessionArchive, run: inout SessionArchive.Run?,
            first: Bool
        ) throws -> Bool {
            // file: one complete checkpoint, including legacy sessions larger than the recording limit
            guard let data = try? Data(contentsOf: file.url, options: .mappedIfSafe),
                data.count <= SessionLogs.mostBytes
            else { return false }
            guard let ranges = try? data.withUnsafeBytes({ try SessionArchive.stepRanges($0) }),
                let start = ranges.first?.lowerBound, let end = ranges.last?.upperBound
            else {
                guard data.count <= 4 << 20,
                    var session = try? JSONSerialization.jsonObject(with: data) as? SessionArchive.Object,
                    let steps = session["steps"] as? [SessionArchive.Object],
                    steps.allSatisfy({ $0["input"] is SessionArchive.Object })
                else { return false }
                session["savedAt"] = file.date.ISO8601Format()
                guard
                    let merged = try? writer.append(
                        session, null: NSNull(),
                        equal: {
                            ($0 as? NSObject)?.isEqual($1) == true
                        }), let encoded = try? JSONSerialization.data(withJSONObject: merged)
                else { return false }
                try finish(run, to: output)
                run = nil
                if !first { try output.write(contentsOf: Data(",".utf8)) }
                try output.write(contentsOf: encoded)
                return true
            }
            let metadata = data[..<start] + data[end...]
            guard var header = try? JSONSerialization.jsonObject(with: metadata) as? SessionArchive.Object,
                header.removeValue(forKey: "steps") is [Any], header["build"] is String
            else { return false }
            header["savedAt"] = file.date.ISO8601Format()
            if run?.extend(header) != true {
                try finish(run, to: output)
                run = SessionArchive.Run(header)
                if !first { try output.write(contentsOf: Data(",".utf8)) }
                try output.write(contentsOf: Data(#"{"steps":["#.utf8))
            }
            var hasBase = false
            for range in ranges {
                try Task.checkCancellation()
                let batch: (Data, Int)? = autoreleasepool {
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
                    guard let bytes = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
                    return (bytes, merged.count)
                }
                guard let (bytes, count) = batch else { return false }
                if count == 0 { continue }
                if run?.count != 0 { try output.write(contentsOf: Data(",".utf8)) }
                try output.write(contentsOf: bytes.dropFirst().dropLast())
                run?.count += count
            }
            return true
        }

        func change(_ enabled: Bool, publish: () -> Void = {}) -> Bool {
            do {
                try setEnabled(enabled, publish: publish)
                return true
            } catch {
                return false
            }
        }

        func setEnabled(_ enabled: Bool, publish: () throws -> Void = {}) throws {
            try withLock { url in
                if enabled {
                    switch read(url) {
                    case .purging: throw CocoaError(.fileWriteNoPermission)
                    case nil: if try hasSessions() { throw CocoaError(.fileReadUnknown) }
                    case .disabled, .enabled: break
                    }
                    try write(.enabled(UUID()), to: url)
                    try publish()
                } else {
                    try publish()
                    try purge(at: url, resume: false)
                }
            }
        }

        private func purge(at url: URL, resume: Bool) throws {
            let missing = read(url) == nil
            do {
                try write(.purging(resume: false), to: url)
            } catch {
                guard missing || unlink(url.path) == 0 else { throw error }
            }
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
            do {
                try erase(legacyOptIn: legacyOptIn, publish: publish)
                return true
            } catch {
                return false
            }
        }

        func erase(legacyOptIn: () -> Bool?, publish: (Bool) throws -> Void) throws {
            try withLock { url in
                let resume: Bool
                switch read(url) {
                case nil: resume = legacyOptIn() == true
                case .disabled, .purging: resume = false
                case .enabled: resume = true
                }
                try publish(false)
                try purge(at: url, resume: resume)
                if resume { try publish(true) }
            }
        }

        func delete(_ saved: Saved) throws {
            guard let folder,
                saved.url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path,
                saved.url.pathExtension == "json"
            else { throw CocoaError(.fileNoSuchFile) }
            try withLock { url in
                try Self.removeShares(in: folder)
                if case .enabled = read(url) { try write(.enabled(UUID()), to: url) }
                try FileManager.default.removeItem(at: saved.url)
            }
        }

        func save(_ log: SessionLog, as name: String, generation: UUID, beforePublish: () -> Void = {}) {
            guard let folder, !name.contains("/"),
                log.segment != nil
                    ? (!log.steps.isEmpty || log.cut != nil) : log.steps.contains(where: { $0.edits != nil }),
                let chunks = try? SessionLogs.encode(log)
            else { return }
            _ = locked(".session-log.writer") { _ in
                let part = folder.appending(path: ".pending-" + UUID().uuidString)
                let output = locked { url -> FileHandle in
                    guard case .enabled(generation) = read(url) else { throw CancellationError() }
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try SessionLogs.excludeFromBackup(folder)
                    let prefix = ".pending-"
                    for entry in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
                        guard
                            entry == ".pending"
                                || (entry.hasPrefix(prefix)
                                    && UUID(uuidString: String(entry.dropFirst(prefix.count))) != nil)
                        else { continue }
                        let old = folder.appending(path: entry)
                        if unlink(old.path) != 0 && errno != ENOENT { throw CocoaError(.fileWriteUnknown) }
                    }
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
                    guard case .enabled(generation) = read(url) else { return }
                    let suffix = log.segment.map { String(format: " %020lld", $0.number) } ?? ""
                    try SessionLogs.publish(part, as: name + suffix, in: folder)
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
        "Niv typing " + stamp(date)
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
            // WARNING: Cutting at zero can shrink the header by dropping rankings, even before the first step fits.
            guard size <= limit else { throw CheckpointFull() }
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
            if count == 0, log.segment != nil {
                metadata.cutCheckpoint(at: 0)
                chunks = [try header()]
                guard chunks[0].count + 2 <= limit else { return nil }
            }
            guard log.segment != nil || log.steps.prefix(count).contains(where: { $0.edits != nil }) else { return nil }
        }
        chunks.append(Data("]}".utf8))
        return chunks
    }

    nonisolated private struct CheckpointFull: Error {}

    private static func publish(_ part: URL, as name: String, in folder: URL) throws {
        let manager = FileManager.default
        let target = folder.appending(path: "\(name).json")
        guard rename(part.path, target.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        var remaining = mostBytes
        var files = [(seconds: Int, nanos: Int, name: String, size: Int)]()
        for name in try manager.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".json") {
            var info = stat()
            guard stat(folder.path + "/" + name, &info) == 0 else { throw CocoaError(.fileReadUnknown) }
            #if os(Linux)
                let time = info.st_mtim
            #else
                let time = info.st_mtimespec
            #endif
            files.append((time.tv_sec, time.tv_nsec, name, Int(info.st_size)))
            remaining -= Int(info.st_size)
        }
        guard remaining < 0 else { return }
        // WARNING: Clock rollback can make this checkpoint look older than every previous recording.
        for file in files.sorted(by: <) where file.name != target.lastPathComponent {
            try manager.removeItem(at: folder.appending(path: file.name))
            remaining += file.size
            if remaining >= 0 { break }
        }
    }

    public static func archive() -> Archive? { store.archive() }

    public static func makeShareFile() async throws -> URL { try await store.makeShareFile() }

    public static func finishSharing(_ file: URL) {
        DispatchQueue.global(qos: .utility).async { store.finishSharing(file) }
    }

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

    public static func delete(_ saved: Saved) throws {
        try store.delete(saved)
    }

    static func publishLegacy(_ enabled: Bool, shared: UserDefaults) {
        shared.set(enabled, forKey: "sessionLog")
        let own = UserDefaults.standard
        own.set(enabled, forKey: "sessionLog")
        own.set(enabled, forKey: "seen.sessionLog")
        if !enabled {
            shared.synchronize()
            own.synchronize()
        }
    }

    @discardableResult public static func deleteAll() -> Bool {
        guard let shared = UserDefaults(suiteName: AppGroup.id) else { return false }
        return store.deleteAll(legacyOptIn: { legacyOptIn }, publish: { publishLegacy($0, shared: shared) })
    }
}
