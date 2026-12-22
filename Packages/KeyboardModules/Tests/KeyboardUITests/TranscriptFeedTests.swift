import Foundation
import Testing

@testable import KeyboardStore

struct TranscriptFeedTests {
    private func waiting(_ text: String?) -> Dictation.Made {
        Dictation.Made(
            id: UUID(), date: Date(timeIntervalSince1970: 1), seconds: 1, typed: true,
            written: text.map { .init(text: $0, heard: $0, model: "test") }, app: nil, mic: nil)
    }

    @Test func aTransferBetweenReadsKeepsTheTranscript() {
        let item = waiting("pending")
        var pending = [item]
        var shared: [TranscriptFeed.Entry] = []
        func pendingSnapshot() -> [Dictation.Made] {
            let snapshot = pending
            shared = [.init(id: item.id.uuidString, date: 1, text: "published")]
            pending = []
            return snapshot
        }

        let entries = TranscriptFeed.read(pending: pendingSnapshot(), shared: shared)
        #expect(entries.count == 1)
        #expect(entries.first?.id == item.id.uuidString)
        #expect(entries.first?.text == "published")
    }

    @Test func pendingTextRemainsVisibleOnceUntilPublication() {
        let item = waiting("pending")
        let entries = TranscriptFeed.read(pending: [item, item, waiting(""), waiting(nil)], shared: [])
        #expect(entries == [.init(id: item.id.uuidString, date: 1, text: "pending")])
    }

    @Test func deletionRequiresReadableStorageAndRetainsOtherEntries() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = StoredFile<[TranscriptFeed.Entry]>(folder.appending(path: "feed.json"))
        let first = TranscriptFeed.Entry(id: "first", date: 1, text: "first")
        let second = TranscriptFeed.Entry(id: "second", date: 2, text: "second")
        #expect(TranscriptFeed.remove(["first"], from: file))
        try #require(file.save([first, second]))
        #expect(!TranscriptFeed.remove(["first"], from: nil))
        #expect(file.read().value == [first, second])
        let saved = folder.appending(path: "saved.json")
        try FileManager.default.moveItem(at: file.url, to: saved)
        try FileManager.default.createDirectory(at: file.url, withIntermediateDirectories: false)
        #expect(!TranscriptFeed.remove(["first"], from: file))
        try FileManager.default.removeItem(at: file.url)
        try FileManager.default.moveItem(at: saved, to: file.url)
        #expect(TranscriptFeed.remove(["first"], from: file))
        #expect(file.read().value == [second])
    }
}
