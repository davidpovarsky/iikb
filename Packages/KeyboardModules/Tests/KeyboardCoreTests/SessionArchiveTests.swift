import Foundation
import Testing

@testable import KeyboardCore

struct SessionArchiveTests {
    private typealias Object = SessionArchive.Object

    private func log(_ memories: [TypingMemory]) -> SessionLog {
        var log = SessionLog(build: "invented")
        for memory in memories {
            let words = SessionLog.Words(
                memory: memory, names: ["example": "Example"], replacements: [:], grid: .standard)
            log.steps.append(.init(.app("test"), words: words))
            log.steps.append(.init(.host, edits: [.insert("א")]))
        }
        return log
    }

    private func object(_ log: SessionLog) throws -> Object {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(log)) as? Object)
    }

    private func archive(_ logs: [SessionLog]) throws -> Data {
        var writer = SessionArchive()
        let sessions = try logs.map { log in
            try writer.append(object(log), null: NSNull()) { ($0 as? NSObject)?.isEqual($1) == true }
        }
        return try JSONSerialization.data(withJSONObject: ["version": SessionArchive.version, "sessions": sessions])
    }

    @Test func changesAcrossOldAndNewSessionsAreLossless() throws {
        var first = TypingMemory()
        for i in 0..<500 { first.record("מילה\(i)", after: "אב", earlier: "גד") }
        first.keep("garden")
        first.keep("don't")
        first.recordHebrew("בדיקה", after: "עוד", earlier: nil, mode: .sacred, app: "test")
        var next = first
        next.forget("מילה1", after: "אב", earlier: "גד")
        next.stopKeeping("garden")
        next.stopKeeping("don't")
        next.recordHebrew("שוב", after: "עוד", earlier: nil, mode: .sacred, app: "test")
        next.recordAfterSpace(isSpace: true)
        next.apps = ["app": AppWords()]
        next.apps?["app"]?.record("word", after: "other")
        var last = next
        last.apps?["app"]?.forget("word", after: "other")
        last.touches.learn([TapSample(tap: Tap(x: 20, y: 30, key: "a"), intended: "a")], on: .standard)
        let sessions = [[first, next], [next, last, last], [], [TypingMemory(), first]]
        let logs = sessions.map(log)
        let file = try archive([logs[0]] + logs.dropFirst().map { $0.compacted() })
        for (index, snapshots) in sessions.enumerated() {
            let restored = try SessionReplay.read(file, session: index + 1)
            #expect(restored.steps.compactMap { $0.words?.memory } == snapshots)
            #expect(restored.steps.compactMap { $0.words?.names["example"] }.count == snapshots.count)
        }
        let single = try JSONEncoder().encode(logs[1].compacted())
        #expect(try SessionReplay.read(single).steps.compactMap { $0.words?.memory } == sessions[1])
        let repeated = try archive(Array(repeating: logs[0].compacted(), count: 3))
        let text = String(decoding: repeated, as: UTF8.self)
        #expect(text.components(separatedBy: "\"memory\"").count == 2)
        #expect(text.components(separatedBy: "\"memoryDelta\"").count == 6)
        #expect(text.components(separatedBy: "\"מילה400\"").count == 4)
    }

    @Test func interruptedSessionReplaysAloneAndAfterEviction() throws {
        var cut = SessionLogTests.session().log
        cut.steps.removeLast(3)
        cut.steps[0].timeMS = 999
        let old = SessionLog(build: "old")
        for (file, number) in [
            (try archive([old, cut.compacted()]), 2), (try archive([cut.compacted()]), 1),
            (try JSONEncoder().encode(cut.compacted()), 1),
        ] {
            let restored = try SessionReplay.read(file, session: number)
            #expect(restored.steps.count == cut.steps.count)
            #expect(restored.steps[0].timeMS == 999)
            try SessionReplay.replay(restored)
        }
    }

    @Test func missingBaseAndInvalidSelectionsAreRejected() throws {
        let file = try archive([SessionLog()])
        for index in [-1, 0, 2] {
            #expect(throws: SessionArchive.Failure.self) { try SessionReplay.read(file, session: index) }
        }
        let broken = #"{"build":"test","steps":[{"words":{"memoryDelta":{}}}]}"#
        #expect(throws: SessionArchive.Failure.self) { try SessionReplay.read(Data(broken.utf8)) }
        #expect(throws: (any Error).self) { try SessionReplay.read(file.dropLast()) }
    }
}
