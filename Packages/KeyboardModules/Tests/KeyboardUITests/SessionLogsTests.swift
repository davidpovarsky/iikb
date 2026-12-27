import Foundation
import KeyboardCore
import Testing

@testable import KeyboardStore

@MainActor
struct SessionLogsTests {
    @Test func emptyLogCanBeSavedFromTheMemoryQueue() async {
        let log = SessionLog(build: "19")
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            MemoryStore.queue.async {
                SessionLogs.save(log, as: "synthetic-empty-regression")
                done.resume()
            }
        }
    }

    private var root: URL { FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }

    private func edited() throws -> SessionLog {
        let steps = [SessionLog.Step(.host, edits: [.insert("synthetic")])]
        let payload = try JSONEncoder().encode(steps)
        let json = "{\"build\":\"test\",\"steps\":" + String(decoding: payload, as: UTF8.self) + "}"
        return try JSONDecoder().decode(SessionLog.self, from: Data(json.utf8))
    }

    @Test func editedLogRoundTripsFromTheMemoryQueue() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        let folder = try #require(store.folder)
        let log = try edited()
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        let file = await withCheckedContinuation { (done: CheckedContinuation<URL?, Never>) in
            MemoryStore.queue.async {
                store.save(log, as: "synthetic", generation: generation)
                done.resume(returning: SessionLogs.saved(in: folder).first?.url)
            }
        }
        let url = try #require(file)
        let saved = try #require(StoredFile<SessionLog>(url).read().value)
        #expect(saved.build == "test")
        #expect(saved.steps.first?.edits == [.insert("synthetic")])
    }

    @Test func revocationRejectsQueuedAndLateSavesAcrossReenable() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let app = SessionLogs.Store(library: library)
        let keyboard = SessionLogs.Store(library: library)
        let folder = try #require(app.folder)
        let log = try edited()
        #expect(keyboard.status().generation == nil)
        #expect(app.change(true))
        let old = try #require(keyboard.status().generation)
        #expect(keyboard.status().generation == old)
        keyboard.save(log, as: "before", generation: old)
        #expect(SessionLogs.saved(in: folder).count == 1)

        let queue = DispatchQueue(label: "synthetic.session-log")
        let release = DispatchSemaphore(value: 0)
        queue.async {
            release.wait()
            keyboard.save(log, as: "queued", generation: old)
        }
        #expect(app.change(false))
        release.signal()
        queue.sync {}
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(keyboard.status().generation == nil)
        #expect(app.change(true))
        queue.sync { keyboard.save(log, as: "late", generation: old) }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        let fresh = try #require(keyboard.status().generation)
        #expect(fresh != old)
        keyboard.save(log, as: "new", generation: fresh)
        #expect(SessionLogs.saved(in: folder).map { $0.url.lastPathComponent } == ["new.json"])
    }

    @Test func shareJoinsOnlyConsecutiveSegmentsAndKeepsTheTailAfterEviction() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        engine.log = SessionLog(clock: .init { ProcessInfo.processInfo.systemUptime })
        engine.log?.startedAt = "2026-12-27T00:00:00Z"
        engine.log?.segmenting(recording: "ניסוי") { store.save($0, as: "ניסוי", generation: generation) }
        let field = LineDocument()
        let text = String(repeating: "גינול ", count: 400)
        for letter in text {
            engine.perform(letter == " " ? .space : .character(String(letter)), in: field)
        }
        engine.log?.checkpoint()
        let files = Array(store.saved().reversed())
        try #require(files.count > 3)
        func sessions() async throws -> [SessionLog] {
            let file = try await store.makeShareFile()
            let root = try #require(
                JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? SessionArchive.Object)
            let list = try #require(root["sessions"] as? [SessionArchive.Object])
            return try list.map {
                try JSONDecoder().decode(SessionLog.self, from: JSONSerialization.data(withJSONObject: $0))
            }
        }
        let whole = try await sessions()
        #expect(whole.count == 1)
        #expect(whole.first?.steps.count == text.count)
        #expect(whole.first?.steps.flatMap { $0.edits ?? [] } == text.map { .insert(String($0)) })
        let times = try #require(whole.first).steps.compactMap(\.timeMS)
        #expect(times.count == text.count)
        #expect(times == times.sorted())
        try FileManager.default.removeItem(at: files[2].url)
        let gap = try await sessions()
        #expect(gap.compactMap { $0.segment?.number } == [0, 3])
        try FileManager.default.removeItem(at: files[0].url)
        let tail = try await sessions()
        #expect(tail.compactMap { $0.segment?.number } == [1, 3])
        #expect(tail.first?.segment?.setup != nil)
    }

    @Test func aRecordingStoppedForMemorySharesAloneAndBetweenOthers() async throws {
        for alone in [true, false] {
            let library = root
            defer { try? FileManager.default.removeItem(at: library) }
            let store = SessionLogs.Store(library: library)
            #expect(store.change(true))
            let generation = try #require(store.status().generation)
            for hour in alone ? 1...1 : 0...2 {
                var engine = TypingEngine()
                engine.log = SessionLog()
                engine.log?.startedAt = "2026-12-27T0\(hour):00:00Z"
                let name = "ניסוי \(hour)"
                engine.log?.segmenting(recording: name) {
                    store.save($0, as: name, generation: generation)
                } room: {
                    hour == 1 ? .none : .all
                }
                engine.perform(.character("ג"), in: LineDocument())
                engine.log?.checkpoint()
            }
            let file = try await store.makeShareFile()
            let root = try #require(
                JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? SessionArchive.Object)
            #expect(root["skipped"] as? Int == 0)
            let sessions = try #require(root["sessions"] as? [SessionArchive.Object])
            #expect(sessions.map { $0["cut"] as? String } == (alone ? ["memory"] : [nil, "memory", nil]))
            #expect(sessions.map { ($0["steps"] as? [Any])?.count } == (alone ? [0] : [1, 0, 1]))
        }
    }

    @Test func revokeImmediatelyAfterSwitchRejectsEveryQueuedSegment() throws {
        for disable in [true, false] {
            let library = root
            defer { try? FileManager.default.removeItem(at: library) }
            let store = SessionLogs.Store(library: library)
            #expect(store.change(true))
            let generation = try #require(store.status().generation)
            let release = DispatchSemaphore(value: 0)
            let queue = DispatchQueue(label: "ניסוי")
            queue.async { release.wait() }
            var engine = TypingEngine()
            engine.log = SessionLog()
            engine.log?.segmenting(recording: "ניסוי") { log in
                queue.async { store.save(log, as: "ניסוי", generation: generation) }
            }
            let field = LineDocument()
            engine.perform(.character("ג"), in: field)
            store.save(try #require(engine.log), as: "ניסוי", generation: generation)
            for _ in 0..<300 where engine.log?.segment?.number == 0 { engine.perform(.character("נ"), in: field) }
            #expect(engine.log?.segment?.number == 1)
            engine.log?.checkpoint()
            engine.log = nil
            #expect(disable ? store.change(false) : store.deleteAll())
            release.signal()
            queue.sync {}
            #expect(store.saved().isEmpty)
            #expect(store.status().generation != generation)
        }
    }

    @Test func manualDeletionRotatesWithoutRevoking() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        let folder = try #require(store.folder)
        let log = try edited()
        #expect(store.change(true))
        let old = try #require(store.status().generation)
        store.save(log, as: "first", generation: old)
        let saved = try #require(SessionLogs.saved(in: folder).first)
        try store.delete(saved)
        store.save(log, as: "first", generation: old)
        #expect(SessionLogs.saved(in: folder).isEmpty)
        let next = try #require(store.status().generation)
        store.save(log, as: "second", generation: next)
        #expect(SessionLogs.saved(in: folder).count == 1)
        #expect(store.deleteAll())
        store.save(log, as: "second", generation: next)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        let fresh = try #require(store.status().generation)
        store.save(log, as: "third", generation: fresh)
        #expect(SessionLogs.saved(in: folder).count == 1)
        #expect(store.change(false))
        #expect(store.deleteAll())
        #expect(store.status().generation == nil)
    }

    @Test func unavailableLibraryOrLockCannotPublishOrWrite() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let lock = library.appending(path: ".session-log.lock")
        try FileManager.default.createDirectory(at: lock, withIntermediateDirectories: true)
        let log = try edited()
        for store in [SessionLogs.Store(library: nil), SessionLogs.Store(library: library)] {
            #expect(store.status().generation == nil)
            var published = false
            let result = store.change(false) { published = true }
            #expect(!result && !published)
            #expect(!store.deleteAll())
            store.save(log, as: "blocked", generation: UUID())
        }
        #expect(!FileManager.default.fileExists(atPath: library.appending(path: "SessionLogs").path))
    }

    @Test func damagedConsentNeverRestartsRecording() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        let folder = try #require(store.folder)
        let log = try edited()
        #expect(store.change(true))
        let old = try #require(store.status().generation)
        store.save(log, as: "kept", generation: old)
        try Data("broken".utf8).write(to: library.appending(path: ".session-log-consent"))
        #expect(store.status().generation == nil)
        #expect(store.change(true))
        #expect(store.status().generation != old)
        store.save(log, as: "blocked", generation: old)
        #expect(SessionLogs.saved(in: folder).map { $0.url.lastPathComponent } == ["kept.json"])
        #expect(store.change(false))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func onlyTrustedMigrationCanBootstrapAndCannotOverrideRevocation() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.status() == .off)
        var published = 0
        let migrated = store.status(legacyOptIn: true) { published += 1 }
        #expect(migrated.generation != nil)
        #expect(store.status() == migrated)
        #expect(store.change(false))
        let stale = store.status(legacyOptIn: true) { published += 1 }
        #expect(stale == .off)
        #expect(published == 1)
    }

    @Test func interruptedPurgeHidesFilesAndOnlyRetryCanFinishIt() throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        let folder = try #require(store.folder)
        #expect(store.change(true))
        let old = try #require(store.status().generation)
        let log = try edited()
        store.save(log, as: "before", generation: old)
        #expect(store.saved().count == 1)
        try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        var revoked = false
        let removed = store.change(false) { revoked = true }
        #expect(!removed && revoked)
        #expect(store.status(legacyOptIn: true) == .pendingDeletion)
        #expect(store.saved().isEmpty)
        #expect(SessionLogs.saved(in: folder).count == 1)
        #expect(!store.change(true))
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        #expect(store.deleteAll())
        #expect(store.status() == .off)
        #expect(!manager.fileExists(atPath: folder.path))
        #expect(store.change(true))
        store.save(log, as: "old", generation: old)
        #expect(store.saved().isEmpty)
    }

    @Test func legacyFilesRequireKnownConsentBeforeFirstEnable() throws {
        for legacy in [false, true, nil] {
            let library = root
            defer { try? FileManager.default.removeItem(at: library) }
            let store = SessionLogs.Store(library: library)
            let folder = try #require(store.folder)
            let file = folder.appending(path: "legacy.json")
            let log = try edited()
            #expect(StoredFile<SessionLog>(file).save(log))
            #expect(store.saved().isEmpty)
            #expect(!store.change(true))
            let status = store.status(legacyOptIn: legacy)
            switch legacy {
            case true:
                #expect(status.generation != nil)
                #expect(store.saved().map { $0.url.lastPathComponent } == ["legacy.json"])
                continue
            case false:
                #expect(status == .off)
                #expect(FileManager.default.fileExists(atPath: file.path))
                #expect(store.change(true))
                #expect(store.saved().map { $0.url.lastPathComponent } == ["legacy.json"])
                #expect(store.change(false))
            case nil:
                #expect(status == .unavailable)
                #expect(FileManager.default.fileExists(atPath: file.path))
                #expect(!store.change(true))
                #expect(store.saved().isEmpty)
                #expect(store.deleteAll())
            }
            #expect(!FileManager.default.fileExists(atPath: file.path))
            #expect(store.change(true))
            #expect(store.saved().isEmpty)
            let fresh = try #require(store.status().generation)
            store.save(log, as: "new", generation: fresh)
            #expect(store.saved().map { $0.url.lastPathComponent } == ["new.json"])
        }
    }

    @Test func manualDeletionRechecksConsentAfterTemporaryFailure() throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let old = try #require(store.status().generation)
        store.save(try edited(), as: "before", generation: old)
        let lock = library.appending(path: ".session-log.lock")
        let parked = library.appending(path: "parked")
        try manager.moveItem(at: lock, to: parked)
        try manager.createDirectory(at: lock, withIntermediateDirectories: false)
        #expect(store.status() == .unavailable)
        #expect(!store.deleteAll())
        try manager.removeItem(at: lock)
        try manager.moveItem(at: parked, to: lock)
        #expect(store.deleteAll())
        let fresh = try #require(store.status().generation)
        #expect(fresh != old)
        #expect(store.saved().isEmpty)
    }

    @Test func manualDeleteResolvesLegacyAfterLockRecoveryAndRepairsOnlyInvalidEncoding() throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        let folder = try #require(store.folder)
        let file = folder.appending(path: "legacy.json")
        let log = try edited()
        #expect(StoredFile<SessionLog>(file).save(log))
        let lock = library.appending(path: ".session-log.lock")
        try manager.createDirectory(at: lock, withIntermediateDirectories: false)
        #expect(store.status() == .unavailable)
        #expect(!store.deleteAll(legacyOptIn: { true }))
        let state = library.appending(path: ".session-log-consent")
        #expect(!manager.fileExists(atPath: state.path))
        try manager.removeItem(at: lock)
        #expect(store.deleteAll(legacyOptIn: { true }))
        let fresh = try #require(store.status().generation)
        #expect(!manager.fileExists(atPath: file.path))
        store.save(log, as: "new", generation: fresh)
        try manager.removeItem(at: state)
        try manager.createDirectory(at: state, withIntermediateDirectories: false)
        #expect(!store.deleteAll(legacyOptIn: { true }))
        #expect(SessionLogs.saved(in: folder).count == 1)
        try manager.removeItem(at: state)
        try Data("broken".utf8).write(to: state)
        #expect(store.status(legacyOptIn: true) == .off)
        #expect(store.deleteAll(legacyOptIn: { true }))
        #expect(store.status(legacyOptIn: true) == .off)
        #expect(!manager.fileExists(atPath: folder.path))
    }

    private func learned() throws -> SessionLog {
        let grid = try JSONEncoder().encode(KeyGrid.standard)
        var memory = TypingMemory()
        let words = try ["מילה", "שנייה"].map { word in
            memory.record(word, after: nil)
            let snapshot = try JSONEncoder().encode(memory)
            let json = """
                {"names":{},"replacements":{},"grid":\(String(decoding: grid, as: UTF8.self)),
                 "memory":\(String(decoding: snapshot, as: UTF8.self))}
                """
            return try JSONDecoder().decode(SessionLog.Words.self, from: Data(json.utf8))
        }
        let steps = words.map { SessionLog.Step(.host, words: $0, edits: [.insert("א")]) }
        let data = try JSONEncoder().encode(steps)
        let json = #"{"build":"test","steps":\#(String(decoding: data, as: UTF8.self))}"#
        return try JSONDecoder().decode(SessionLog.self, from: Data(json.utf8))
    }

    @Test func sharesOldAndNewInTimeOrderAndPurgesTemporaryFiles() async throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        let folder = try #require(store.folder)
        #expect(store.archive() == nil)
        #expect(store.change(true))
        #expect(store.archive() == nil)
        let generation = try #require(store.status().generation)
        var log = try learned()
        log.startedAt = "2026-12-25T12:00:00Z"
        store.save(log, as: "first", generation: generation)
        let old = folder.appending(path: "legacy.json")
        log.startedAt = nil
        log.build = "legacy"
        #expect(StoredFile<SessionLog>(old).save(log))
        let date = try Date("2026-12-26T12:00:00Z", strategy: .iso8601)
        try manager.setAttributes([.modificationDate: date], ofItemAtPath: old.path)
        let info = try #require(store.archive())
        #expect(info.sessions == 2)
        #expect(info.size == store.saved().reduce(0) { $0 + $1.size })
        #expect(info.first < info.last)
        #expect(info.last == date)
        let url = try await store.makeShareFile()
        #expect(url.pathExtension == "json")
        for day in [info.first, info.last] {
            #expect(url.lastPathComponent.hasPrefix("Niv typing "))
            #expect(url.lastPathComponent.contains(SessionLogs.name(at: day).split(separator: " ")[2]))
        }
        #expect(
            try url.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
                == true)
        let file = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let entries = try #require(file["sessions"] as? [[String: Any]])
        #expect(entries.compactMap { $0["build"] as? String } == ["test", "legacy"])
        #expect(StoredFile<SessionLog>(old).read().value?.build == "legacy")
        let snapshots = entries.flatMap { $0["steps"] as? [[String: Any]] ?? [] }.compactMap {
            $0["words"] as? [String: Any]
        }
        #expect(snapshots.filter { $0["memory"] != nil }.count == 1)
        #expect(snapshots.filter { $0["memoryDelta"] != nil }.count == 3)
        #expect(store.saved().count == 2)
        try store.delete(try #require(store.saved().last))
        #expect(!manager.fileExists(atPath: url.path))
        let remaining = try await store.makeShareFile()
        #expect(store.change(false))
        #expect(store.archive() == nil)
        #expect(!manager.fileExists(atPath: remaining.path))
    }

    @Test func shareCannotSurviveDeletionOrRevocationDuringMerge() async throws {
        for disable in [true, false] {
            let library = root
            defer { try? FileManager.default.removeItem(at: library) }
            let app = SessionLogs.Store(library: library)
            let other = SessionLogs.Store(library: library)
            let folder = try #require(app.folder)
            #expect(app.change(true))
            let generation = try #require(app.status().generation)
            app.save(try edited(), as: "one", generation: generation)
            do {
                _ = try await app.makeShareFile {
                    if disable {
                        #expect(other.change(false))
                        #expect(other.change(true))
                    } else {
                        #expect(other.deleteAll())
                    }
                }
                Issue.record("Published after deletion")
            } catch is CancellationError {}
            #expect(app.status().generation != generation)
            #expect(!FileManager.default.fileExists(atPath: folder.path))
        }
    }

    @Test func evictionLeavesAnIndependentCheckpoint() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        var log = try learned()
        log.startedAt = "2026-12-21T00:00:00Z"
        store.save(log, as: "old", generation: generation)
        let file = try #require(store.saved().first)
        let output = try FileHandle(forWritingTo: file.url)
        try output.truncate(atOffset: UInt64(SessionLogs.mostBytes))
        try output.close()
        try FileManager.default.setAttributes([.modificationDate: file.date], ofItemAtPath: file.url.path)
        log.startedAt = "2026-12-22T00:00:00Z"
        store.save(log, as: "new", generation: generation)
        #expect(store.saved().map { $0.url.lastPathComponent } == ["new.json"])
        let url = try await store.makeShareFile()
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(store.deleteAll())
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func aClockRollbackCannotEvictTheCheckpointJustWritten() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        var log = try edited()
        log.startedAt = "2026-12-27T10:00:00Z"
        store.save(log, as: "before", generation: generation)
        let existing = try #require(store.saved().first)
        let handle = try FileHandle(forWritingTo: existing.url)
        try handle.truncate(atOffset: UInt64(SessionLogs.mostBytes))
        try handle.close()
        try FileManager.default.setAttributes([.modificationDate: existing.date], ofItemAtPath: existing.url.path)
        log.startedAt = "2026-12-26T10:00:00Z"
        store.save(log, as: "after", generation: generation)
        #expect(store.saved().map(\.url.lastPathComponent) == ["after.json"])
        #expect(try #require(store.archive()).size <= SessionLogs.mostBytes)
    }

    @Test func interruptedWriteAndCorruptInputDoNotReplaceGoodSessions() async throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        let folder = try #require(store.folder)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        var log = try edited()
        store.save(log, as: "original", generation: generation)
        let original = try #require(store.saved().first)
        let part = folder.appending(path: ".pending")
        try manager.createDirectory(at: part, withIntermediateDirectories: false)
        log.build = "lost"
        store.save(log, as: "original", generation: generation)
        #expect(StoredFile<SessionLog>(original.url).read().value?.build == "test")
        try manager.removeItem(at: part)
        try Data("{".utf8).write(to: part)
        store.save(log, as: "second", generation: generation)
        #expect(store.archive()?.sessions == 2)
        let broken = folder.appending(path: "broken.json")
        try Data("{".utf8).write(to: broken)
        let url = try await store.makeShareFile()
        let data = try Data(contentsOf: url)
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(result["skipped"] as? Int == 1)
        #expect((result["sessions"] as? [[String: Any]])?.count == 2)
        #expect(!String(decoding: data, as: UTF8.self).contains(broken.lastPathComponent))
        #expect(store.saved().count == 3)
        #expect(StoredFile<SessionLog>(original.url).read().value?.build == "test")
    }

    @Test func skipsInvalidSessionsWithoutChangingTheMemoryBase() async throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        let folder = try #require(store.folder)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        var log = try learned()
        log.startedAt = "2026-12-21T12:00:00Z"
        store.save(log, as: "first", generation: generation)
        let broken = folder.appending(path: "broken.json")
        let invalid = """
            {"build":"bad","steps":[{"input":{"host":{}},"words":{"memory":{"bad":1}}},
            {"input":{"host":{}},"words":{}}]}
            """
        try Data(invalid.utf8).write(to: broken)
        let date = try Date("2026-12-22T12:00:00Z", strategy: .iso8601)
        try manager.setAttributes([.modificationDate: date], ofItemAtPath: broken.path)
        log.startedAt = "2026-12-23T12:00:00Z"
        store.save(log, as: "last", generation: generation)
        let url = try await store.makeShareFile()
        let data = try Data(contentsOf: url)
        let file = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(file["skipped"] as? Int == 1)
        #expect((file["sessions"] as? [[String: Any]])?.count == 2)
        #expect(!String(decoding: data, as: UTF8.self).contains("bad"))
        for item in store.saved() where item.url.lastPathComponent != "broken.json" { try store.delete(item) }
        do {
            _ = try await store.makeShareFile()
            Issue.record("Published an empty archive")
        } catch {
            #expect(try manager.contentsOfDirectory(atPath: folder.appending(path: "Share").path).isEmpty)
        }
        #expect(store.saved().count == 1)
    }

    @Test func twoWritersRetainBothSessionsDuringSharing() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let app = SessionLogs.Store(library: library)
        let keyboard = SessionLogs.Store(library: library)
        #expect(app.change(true))
        let generation = try #require(app.status().generation)
        let log = try edited()
        app.save(log, as: "one", generation: generation)
        let url = try await app.makeShareFile {
            keyboard.save(log, as: "two", generation: generation)
        }
        #expect(app.saved().count == 2)
        let file = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect((file["sessions"] as? [[String: Any]])?.count == 1)
        let next = try await app.makeShareFile()
        let refreshed = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: next)) as? [String: Any])
        #expect((refreshed["sessions"] as? [[String: Any]])?.count == 2)
    }

    @Test func aTruncatedConsentPreservesDataUntilExplicitDeletion() async throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        let log = try edited()
        store.save(log, as: "one", generation: generation)
        let share = try await store.makeShareFile()
        let consent = library.appending(path: ".session-log-consent")
        let handle = try FileHandle(forWritingTo: consent)
        try handle.truncate(atOffset: 0)
        try handle.close()
        let restarted = SessionLogs.Store(library: library)
        #expect(restarted.status(legacyOptIn: true) == .off)
        #expect(manager.fileExists(atPath: share.path))
        store.save(log, as: "late", generation: generation)
        #expect(SessionLogs.saved(in: store.folder!).map(\.url.lastPathComponent) == ["one.json"])
        #expect(restarted.deleteAll())
        #expect(!manager.fileExists(atPath: store.folder!.path))
    }

    @Test func disablingAndDeletingNeedNoNewConsentFileBeforeRemovingLogs() async throws {
        for disable in [true, false] {
            let library = root
            let manager = FileManager.default
            defer { try? manager.removeItem(at: library) }
            let store = SessionLogs.Store(library: library)
            #expect(store.change(true))
            let generation = try #require(store.status().generation)
            store.save(try edited(), as: "one", generation: generation)
            let share = try await store.makeShareFile()
            try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: library.path)
            defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: library.path) }
            if disable { _ = store.change(false) } else { _ = store.deleteAll() }
            #expect(!manager.fileExists(atPath: share.path))
            #expect(store.status().generation == nil)
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: library.path)
            store.maintain()
            #expect(store.status(legacyOptIn: true) == .off)
            #expect(!manager.fileExists(atPath: store.folder!.path))
        }
    }

    @Test func equalDatesNeverReuseAShareURL() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        var log = try edited()
        log.startedAt = "2026-12-21T12:00:00Z"
        store.save(log, as: "one", generation: try #require(store.status().generation))
        let old = try await store.makeShareFile()
        #expect(store.deleteAll())
        log.build = "next"
        store.save(log, as: "two", generation: try #require(store.status().generation))
        let new = try await store.makeShareFile()
        #expect(old.lastPathComponent == new.lastPathComponent)
        #expect(old != new)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: new.path))
    }

    @Test func cancellationBeforeDuringAndAfterSharingLeavesNoExport() async throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        store.save(try edited(), as: "one", generation: try #require(store.status().generation))
        let directory = try #require(store.folder).appending(path: "Share")
        for point in 0...2 {
            let task = Task {
                if point == 0 { withUnsafeCurrentTask { $0?.cancel() } }
                return try await store.makeShareFile(
                    afterSession: { if point == 1 { withUnsafeCurrentTask { $0?.cancel() } } },
                    afterPublish: { if point == 2 { withUnsafeCurrentTask { $0?.cancel() } } })
            }
            do {
                _ = try await task.value
                Issue.record("Cancelled share published")
            } catch is CancellationError {}
            if manager.fileExists(atPath: directory.path) {
                #expect(try manager.contentsOfDirectory(atPath: directory.path).isEmpty)
            }
            #expect(store.saved().count == 1)
        }
    }

    @Test func revocationBetweenEncodingAndRenameRejectsStagedLog() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let keyboard = SessionLogs.Store(library: library)
        let app = SessionLogs.Store(library: library)
        #expect(app.change(true))
        let generation = try #require(app.status().generation)
        keyboard.save(try edited(), as: "late", generation: generation) {
            #expect(app.status().generation == generation)
            #expect(app.saved().isEmpty)
            #expect(app.deleteAll())
        }
        #expect(app.status().generation != generation)
        #expect(app.saved().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: app.folder!.path))
    }

    @Test func oversizedLegacySessionRollsBackOnlyTheBrokenBatches() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let folder = try #require(store.folder)
        let generation = try #require(store.status().generation)
        store.save(try learned(), as: "checkpoint", generation: generation)
        let large = String(repeating: "a", count: 300_000)
        let step = #"{"input":{"host":{}},"edits":[{"insert":{"_0":"\#(large)"}}],"words":{"memory":{"a":1}}}"#
        for invalid in [true, false] {
            let tail = invalid ? #"{"input":{},"words":{}}"# : #"{"input":{},"words":{"memoryDelta":{"a":2}}}"#
            let json = #"{"build":"legacy","steps":[\#(step),\#(tail)]}"#
            let file = folder.appending(path: "legacy-\(invalid).json")
            try Data(json.utf8).write(to: file)
        }
        let url = try await store.makeShareFile()
        let result = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(result["skipped"] as? Int == 1)
        let sessions = try #require(result["sessions"] as? [[String: Any]])
        #expect(sessions.count == 2)
        let old = try #require(sessions.first { $0["build"] as? String == "legacy" })
        #expect((old["steps"] as? [[String: Any]])?.count == 2)
    }

    @Test func concurrentReplacementReadsOneCompleteVersionOfEachSession() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let app = SessionLogs.Store(library: library)
        let keyboard = SessionLogs.Store(library: library)
        #expect(app.change(true))
        let generation = try #require(app.status().generation)
        var a = try edited()
        a.startedAt = "2026-12-21T12:00:00Z"
        a.build = "A1"
        var b = try learned()
        b.startedAt = "2026-12-22T12:00:00Z"
        b.build = "B1"
        keyboard.save(a, as: "a", generation: generation)
        keyboard.save(b, as: "b", generation: generation)
        var nextA = try learned()
        nextA.startedAt = a.startedAt
        nextA.build = "A2"
        var nextB = try edited()
        nextB.startedAt = b.startedAt
        nextB.build = "B2"
        let url = try await app.makeShareFile { [nextA, nextB] in
            keyboard.save(nextA, as: "a", generation: generation)
            keyboard.save(nextB, as: "b", generation: generation)
        }
        let result = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let sessions = try #require(result["sessions"] as? [[String: Any]])
        #expect(sessions.compactMap { $0["build"] as? String } == ["A1", "B2"])
        #expect(sessions.compactMap { ($0["steps"] as? [[String: Any]])?.count } == [1, 1])
    }

    @Test func stoppedSegmentCannotExceedTheLimitThroughItsHeaderAlone() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        var words = try #require(learned().steps.first?.words)
        words.replacements = ["example": String(repeating: "\u{1}", count: 700_000)]
        let header = try JSONEncoder().encode(words)
        #expect(header.count > 4 << 20)
        let json = """
            {"build":"test","cut":"memory","steps":[],
             "segment":{"recording":"example","number":1,"offset":1,"words":\(String(decoding: header, as: UTF8.self))}}
            """
        let log = try JSONDecoder().decode(SessionLog.self, from: Data(json.utf8))
        store.save(log, as: "example", generation: generation)
        #expect(store.saved().isEmpty)
    }

    @Test func oversizedHeaderCanStillPublishACutAfterDroppingRankings() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        var words = try #require(learned().steps.first?.words)
        let limit = 4 << 20
        let overhead = try JSONEncoder().encode(words).count
        words.replacements = ["example": String(repeating: "\u{1}", count: (limit - overhead - 512) / 6)]
        let header = try JSONEncoder().encode(words)
        let rankings = (0..<64).map { #"{"step":\#($0),"used":true}"# }.joined(separator: ",")
        let steps = try JSONEncoder().encode(Array(repeating: SessionLog.Step(.host), count: 64))
        let json = """
            {"build":"test","rankings":[\(rankings)],"steps":\(String(decoding: steps, as: UTF8.self)),
             "segment":{"recording":"example","number":1,"offset":1,"words":\(String(decoding: header, as: UTF8.self))}}
            """
        let log = try JSONDecoder().decode(SessionLog.self, from: Data(json.utf8))
        #expect(try JSONEncoder().encode(log.checkpointHeader()).count > limit)
        store.save(log, as: "example", generation: generation)
        let saved = try #require(store.saved().first)
        #expect(saved.size <= limit)
        let checkpoint = try #require(StoredFile<SessionLog>(saved.url).read().value)
        #expect(checkpoint.cut == .encodedBytes)
        #expect(checkpoint.steps.isEmpty)
        #expect(checkpoint.rankings?.isEmpty == true)
    }

    @Test func escapedTextOverTheEncodedLimitKeepsThePreviousCheckpoint() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        store.save(try edited(), as: "one", generation: generation)
        let saved = try #require(store.saved().first)
        let previous = try Data(contentsOf: saved.url)
        let step = SessionLog.Step(.host, edits: [.insert(String(repeating: "\u{1}", count: 720_000))])
        let steps = try JSONEncoder().encode([step])
        let data = Data(#"{"build":"large","steps":"#.utf8) + steps + Data("}".utf8)
        #expect(data.count > 4 << 20)
        let large = try JSONDecoder().decode(SessionLog.self, from: data)
        #expect(large.checkpointHeader() != nil)
        store.save(large, as: "one", generation: generation)
        #expect(try Data(contentsOf: saved.url) == previous)
    }

    @Test func oversizedMemoryKeepsEditsAndTimingThroughExport() async throws {
        for key in [String(repeating: "x", count: 6_000_000), String(repeating: "\u{1}", count: 720_000)] {
            let library = root
            defer { try? FileManager.default.removeItem(at: library) }
            let store = SessionLogs.Store(library: library)
            #expect(store.change(true))
            let generation = try #require(store.status().generation)
            let empty = try JSONEncoder().encode(TypingMemory())
            var object = try #require(JSONSerialization.jsonObject(with: empty) as? [String: Any])
            object["counts"] = [key: 1]
            let snapshot = try JSONSerialization.data(withJSONObject: object)
            #expect(snapshot.count > 4 << 20)
            let grid = try JSONEncoder().encode(KeyGrid.standard)
            let json = """
                {"build":"test","steps":[{"input":{"host":{}},"timeMS":5,"words":{
                "memory":\(String(decoding: snapshot, as: UTF8.self)),"grid":\(String(decoding: grid, as: UTF8.self)),
                "names":{"name":"Name"},"replacements":{}}},{"input":{"host":{}},"timeMS":10,
                "edits":[{"insert":{"_0":"a"}}]}]}
                """
            let log = try JSONDecoder().decode(SessionLog.self, from: Data(json.utf8))
            store.save(log, as: "one", generation: generation)
            let saved = try #require(store.saved().first)
            #expect(saved.size < 100_000)
            let checkpoint = try #require(StoredFile<SessionLog>(saved.url).read().value)
            #expect(checkpoint.omittedMemorySteps == [0])
            #expect(checkpoint.steps.first?.words?.names["name"] == "Name")
            #expect(checkpoint.steps.last?.edits == [.insert("a")])
            #expect(checkpoint.steps.last?.timeMS == 10)
            #expect(checkpoint.cut == nil)
            let file = try await store.makeShareFile()
            let result = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            let sessions = try #require(result["sessions"] as? [[String: Any]])
            #expect(sessions.first?["omittedMemorySteps"] as? [Int] == [0])
            #expect((sessions.first?["steps"] as? [[String: Any]])?.count == 2)
        }
    }

    @Test func encodedLimitPublishesOnlyWholeStepsAndTheReason() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let generation = try #require(store.status().generation)
        let tail = SessionLog.Step(.host, edits: [.insert(String(repeating: "\u{1}", count: 720_000))])
        let steps = try JSONEncoder().encode([SessionLog.Step(.host, edits: [.insert("a")]), tail])
        let data = Data(#"{"build":"cut","rankings":[{"step":0},{"step":1}],"steps":"#.utf8) + steps + Data("}".utf8)
        let log = try JSONDecoder().decode(SessionLog.self, from: data)
        store.save(log, as: "cut", generation: generation)
        let saved = try #require(store.saved().first)
        let checkpoint = try #require(StoredFile<SessionLog>(saved.url).read().value)
        #expect(checkpoint.steps.count == 1)
        #expect(checkpoint.steps.first?.edits == [.insert("a")])
        #expect(checkpoint.cut == .encodedBytes)
        #expect(checkpoint.rankings?.compactMap(\.step) == [0])
        let file = try await store.makeShareFile()
        let result = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let sessions = try #require(result["sessions"] as? [[String: Any]])
        #expect(sessions.first?["cut"] as? String == "encodedBytes")
    }

    @Test func corruptConsentStopsRecordingWithoutErasingAnything() throws {
        for contents in ["", "bad", "unreadable"] {
            let library = root
            let manager = FileManager.default
            defer { try? manager.removeItem(at: library) }
            let store = SessionLogs.Store(library: library)
            #expect(store.change(true))
            let id = try #require(store.status().generation)
            let log = try edited()
            store.save(log, as: "kept", generation: id)
            let consent = library.appending(path: ".session-log-consent")
            if contents == "unreadable" {
                try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: consent.path)
            } else {
                try Data(contents.utf8).write(to: consent)
            }
            #expect(store.status(legacyOptIn: true) == .off)
            store.save(log, as: "late", generation: id)
            #expect(SessionLogs.saved(in: store.folder!).map(\.url.lastPathComponent) == ["kept.json"])
            #expect(store.change(true))
            let renewed = store.status().generation
            #expect(renewed != nil && renewed != id)
            #expect(store.saved().map(\.url.lastPathComponent) == ["kept.json"])
            #expect(store.change(false))
            #expect(!manager.fileExists(atPath: store.folder!.path))
        }
    }

    @Test func readOnlyConsentCanBeRevokedOrRotated() throws {
        for disable in [true, false] {
            let library = root
            let manager = FileManager.default
            defer { try? manager.removeItem(at: library) }
            let store = SessionLogs.Store(library: library)
            #expect(store.change(true))
            let old = try #require(store.status().generation)
            let log = try edited()
            store.save(log, as: "one", generation: old)
            let consent = library.appending(path: ".session-log-consent")
            try manager.setAttributes([.posixPermissions: 0o400], ofItemAtPath: consent.path)
            let success = disable ? store.change(false) : store.deleteAll()
            #expect(success)
            #expect(store.status().generation != old)
            #expect((store.status().generation == nil) == disable)
            store.save(log, as: "late", generation: old)
            #expect(!manager.fileExists(atPath: store.folder!.path))
        }
    }

    @Test func clearLegacyConsentBeforeRevokingTheGeneration() throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let consent = library.appending(path: ".session-log-consent")
        let enabled = try Data(contentsOf: consent)
        var legacy = true
        let success = store.change(false) {
            #expect((try? Data(contentsOf: consent)) == enabled)
            legacy = false
        }
        #expect(success && !legacy)
        try FileManager.default.removeItem(at: consent)
        #expect(store.status(legacyOptIn: legacy) == .off)
        #expect(store.change(true))
        let previous = try Data(contentsOf: consent)
        var changes: [Bool] = []
        let erased = store.deleteAll(publish: { on in
            if !on { #expect((try? Data(contentsOf: consent)) == previous) }
            changes.append(on)
        })
        #expect(erased)
        #expect(changes == [false, true])
    }

    @Test func aLegacyStagingFileCannotReplaceTheWritersOwnBytes() throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let id = try #require(store.status().generation)
        let folder = try #require(store.folder)
        let log = try edited()
        store.save(log, as: "one", generation: id)
        let legacy = folder.appending(path: ".pending")
        var next = log
        next.build = "new"
        store.save(next, as: "one", generation: id) {
            try? Data("killed writer".utf8).write(to: legacy, options: .atomic)
        }
        let saved = try #require(store.saved().first)
        #expect(StoredFile<SessionLog>(saved.url).read().value?.build == "new")
        let abandoned = folder.appending(path: ".pending-\(UUID().uuidString)")
        try Data("abandoned".utf8).write(to: abandoned)
        store.save(log, as: "two", generation: id)
        #expect(!manager.fileExists(atPath: abandoned.path))
        #expect(!manager.fileExists(atPath: legacy.path))
    }

    @Test func onlyAppMaintenanceFinishesAnExplicitPurge() throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let app = SessionLogs.Store(library: library)
        #expect(app.change(true))
        let id = try #require(app.status().generation)
        app.save(try edited(), as: "one", generation: id)
        let consent = library.appending(path: ".session-log-consent")
        try Data(#"{"purging":{"resume":false}}"#.utf8).write(to: consent)
        let keyboard = SessionLogs.Store(library: library)
        #expect(keyboard.status() == .pendingDeletion)
        #expect(SessionLogs.saved(in: app.folder!).count == 1)
        #expect(app.archive() == nil)
        #expect(!manager.fileExists(atPath: app.folder!.path))
        #expect(app.status() == .off)
    }

    @Test func archiveCleansAbandonedSharesButKeepsLiveSheets() async throws {
        let library = root
        let manager = FileManager.default
        defer { try? manager.removeItem(at: library) }
        let app = SessionLogs.Store(library: library)
        #expect(app.change(true))
        let id = try #require(app.status().generation)
        app.save(try edited(), as: "one", generation: id)
        let live = try await app.makeShareFile()
        let stale = live.deletingLastPathComponent().deletingLastPathComponent().appending(path: UUID().uuidString)
        try manager.createDirectory(at: stale, withIntermediateDirectories: false)
        for name in [".pending", "abandoned.json"] { try Data().write(to: stale.appending(path: name)) }
        #expect(app.status().generation == id)
        #expect(manager.fileExists(atPath: stale.path))
        #expect(app.archive()?.sessions == 1)
        #expect(!manager.fileExists(atPath: stale.path))
        try manager.createDirectory(at: stale, withIntermediateDirectories: true)
        try Data().write(to: stale.appending(path: ".pending"))
        let next = try await app.makeShareFile()
        #expect(!manager.fileExists(atPath: stale.path))
        #expect(manager.fileExists(atPath: live.path))
        app.finishSharing(live)
        #expect(!manager.fileExists(atPath: live.path))
        #expect(manager.fileExists(atPath: next.path))
    }

    @Test func escapedStepsKeyIsReadable() async throws {
        let library = root
        defer { try? FileManager.default.removeItem(at: library) }
        let app = SessionLogs.Store(library: library)
        #expect(app.change(true))
        let id = try #require(app.status().generation)
        app.save(try edited(), as: "one", generation: id)
        let escaped = #"{"build":"escaped","st\u0065ps":[{"input":{"host":{}}}]}"#
        try Data(escaped.utf8).write(to: app.folder!.appending(path: "escaped.json"))
        let url = try await app.makeShareFile()
        let result = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(result["skipped"] as? Int == 0)
        #expect((result["sessions"] as? [[String: Any]])?.count == 2)
    }

    @Test func cannotReportOffWhenBothFileAndDirectoryAreReadOnly() throws {
        let manager = FileManager.default
        let library = root
        defer { try? manager.removeItem(at: library) }
        let store = SessionLogs.Store(library: library)
        #expect(store.change(true))
        let id = try #require(store.status().generation)
        store.save(try edited(), as: "one", generation: id)
        let saved = try #require(store.saved().first)
        let consent = library.appending(path: ".session-log-consent")
        try manager.setAttributes([.posixPermissions: 0o400], ofItemAtPath: consent.path)
        try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: library.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: library.path) }
        #expect(throws: (any Error).self) { try store.delete(saved) }
        #expect(manager.fileExists(atPath: saved.url.path))
        #expect(throws: (any Error).self) { try store.setEnabled(false) }
        #expect(throws: (any Error).self) { try store.erase(legacyOptIn: { nil }, publish: { _ in }) }
        #expect(!store.change(false))
        #expect(!store.deleteAll())
        #expect(store.status().generation == id)
    }
}
