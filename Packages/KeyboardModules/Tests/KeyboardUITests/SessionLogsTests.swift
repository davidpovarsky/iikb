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
        store.delete(saved)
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
        #expect(!store.change(true))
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
        #expect(store.status(legacyOptIn: true) == .unavailable)
        #expect(store.deleteAll(legacyOptIn: { true }))
        #expect(store.status(legacyOptIn: true) == .off)
        #expect(!manager.fileExists(atPath: folder.path))
    }
}
