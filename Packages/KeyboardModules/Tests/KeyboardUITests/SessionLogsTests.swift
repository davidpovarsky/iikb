import Foundation
import KeyboardCore
import Testing

@testable import KeyboardStore

@MainActor
struct SessionLogsTests {
    @Test func emptyLogCanBeSavedFromTheMemoryQueue() async {
        // This is the production call made by keepLog during keyboard startup and dismissal.
        let log = SessionLog(build: "19")
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            MemoryStore.queue.async {
                SessionLogs.save(log, as: "synthetic-empty-regression")
                done.resume()
            }
        }
    }

    @Test func editedLogRoundTripsFromTheMemoryQueue() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let steps = [SessionLog.Step(.host, edits: [.insert("synthetic")])]
        let payload = try JSONEncoder().encode(steps)
        let json = "{\"build\":\"test\",\"steps\":" + String(decoding: payload, as: UTF8.self) + "}"
        let log = try JSONDecoder().decode(SessionLog.self, from: Data(json.utf8))
        let file = await withCheckedContinuation { (done: CheckedContinuation<URL?, Never>) in
            MemoryStore.queue.async {
                SessionLogs.save(log, as: "synthetic", in: folder)
                done.resume(returning: SessionLogs.saved(in: folder).first?.url)
            }
        }
        let url = try #require(file)
        let saved = try #require(StoredFile<SessionLog>(url).read().value)
        #expect(saved.build == "test")
        #expect(saved.steps.first?.edits == [.insert("synthetic")])
    }
}
