import Foundation
import Synchronization
import Testing

@testable import KeyboardCore

struct SessionArchiveTests {
    private typealias Object = SessionArchive.Object

    private final class Recording: Sendable {
        let saved = Mutex<[SessionLog]>([])

        let available = Mutex(0)

        func start(_ engine: inout TypingEngine) {
            engine.log = SessionLog(clock: .init { ProcessInfo.processInfo.systemUptime })
            engine.log?.segmenting(recording: "ניסוי") { [self] log in
                saved.withLock { $0.append(log) }
            } room: { [self] in
                SessionLog.Room(available: available.withLock { $0 })
            }
        }

        func finish(_ engine: TypingEngine) -> [SessionLog] {
            engine.log?.checkpoint()
            return saved.withLock { logs in
                defer { logs = [] }
                return logs
            }
        }
    }

    private func joined(_ logs: [SessionLog]) throws -> SessionLog {
        var run: SessionArchive.Run?
        var steps: [Object] = []
        var writer = SessionArchive()
        for log in logs {
            var part = try writer.append(object(log.compacted()), null: NSNull()) {
                ($0 as? NSObject)?.isEqual($1) == true
            }
            let batch = try #require(part.removeValue(forKey: "steps") as? [Object])
            if run == nil {
                run = SessionArchive.Run(part)
            } else {
                let joined = run?.extend(part)
                #expect(joined == true)
            }
            steps += batch
            run?.count = steps.count
        }
        var header = try #require(run?.header)
        header["steps"] = steps
        return try SessionReplay.read(JSONSerialization.data(withJSONObject: header))
    }

    @Test func continuousHebrewTypingKeepsEveryStep() throws {
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        engine.settings.autoCorrection = false
        let recording = Recording()
        recording.start(&engine)
        let host = ClippedDocument(window: 64)
        let text = String(repeating: "גינול ", count: 3000)
        for letter in text {
            let key = Key(letter == " " ? .space : .character(String(letter)))
            engine.handle(.down(key, tapCount: 1), in: host)
            engine.handle(.type(key, Tap(x: 12, y: 25, key: String(letter))), in: host)
            engine.handle(.up(key), in: host)
        }
        #expect(host.text == text)
        let log = try joined(recording.finish(engine))
        #expect(log.steps.count == 3 * text.count)
        let replayed = try SessionReplay.replay(log)
        let inserts = replayed.steps.flatMap { $0.edits ?? [] }.compactMap { edit -> String? in
            if case .insert(let value) = edit { return value }
            return nil
        }
        #expect(inserts.joined() == text)
    }

    @Test func midWordSwitchRetiresTouchesAndRankingsWithoutResettingReplay() throws {
        let recording = Recording()
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        engine.settings.autoCorrection = false
        engine.defersSuggestions = true
        engine.corrector = Corrector(source: SessionReplay.lexicon)
        engine.corrector?.changeMemory { $0.record("גנול", after: nil) }
        recording.start(&engine)
        let field = LineDocument()
        let old = try #require(engine.log?.nextStep)
        engine.handle(.type(Key(.character("ג")), Tap(x: 2, y: 3, key: "ג")), in: field)
        var job = try #require(engine.suggestionJob())
        engine.log?.budget?.events = 1
        let current = try #require(engine.log?.nextStep)
        engine.handle(.type(Key(.character("נ")), Tap(x: 2, y: 3, key: "נ")), in: field)
        engine.recordTouch(.init(downMS: 4, downLateMS: 1), at: old)
        job.run()
        engine.finish(job)
        #expect(engine.log?.steps.first?.touch == nil)
        #expect(engine.log?.rankings == nil)
        engine.recordTouch(.init(downMS: 5, downLateMS: 2), at: current)
        engine.type("ול ", in: field)
        let logs = recording.finish(engine)
        try #require(logs.count == 2)
        #expect(logs[0].clock === logs[1].clock)
        #expect(logs[1].steps.first?.touch?.downMS == 5)
        #expect(logs[1].segment?.words?.memory == TypingMemory())
        let restored = try joined(logs)
        #expect(restored.steps.compactMap(\.words).count == 1)
        try SessionReplay.replay(restored)
        let tail = try SessionReplay.read(SessionReplay.write(logs[1]))
        #expect(tail.segment?.number == 1)
        #expect(tail.steps.first?.setup != nil)
        #expect(tail.steps.first?.words?.memory == TypingMemory())
        try SessionReplay.replay(tail)
    }

    @Test func segmentOpeningsNeverDuplicateOrInventLearnedMemory() throws {
        for bytes in [12, 1_200_000, 1_700_000] {
            var object = try #require(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(TypingMemory())) as? Object)
            object["counts"] = [String(repeating: "ג", count: bytes / 2): 1]
            let memory = try JSONDecoder().decode(
                TypingMemory.self, from: JSONSerialization.data(withJSONObject: object))
            let recording = Recording()
            var engine = TypingEngine()
            engine.settings.languages = [.hebrew]
            engine.settings.autoCorrection = false
            engine.defersSuggestions = true
            engine.corrector = Corrector(source: SessionReplay.lexicon)
            engine.corrector?.changeMemory { $0 = memory }
            recording.start(&engine)
            let field = LineDocument()
            engine.type("גי", in: field)
            engine.log?.budget?.events = 1
            engine.type("נול ", in: field)
            let logs = recording.finish(engine)
            try #require(logs.count == 2)
            let tail = try SessionReplay.write(logs[1].compacted())
            #expect(tail.count < 50_000)
            let log = try joined(logs)
            let missing = bytes > 1_350_000
            #expect(log.omittedMemorySteps == (missing ? [0] : nil))
            #expect(log.steps.first?.words?.memory == (missing ? TypingMemory() : memory))
            try SessionReplay.replay(log)
        }
    }

    @Test func crossingStepFitsAnEmptySegmentAndPreservesIndices() throws {
        var engine = TypingEngine()
        let recording = Recording()
        recording.start(&engine)
        engine.changeApp("ניסוי")
        engine.log?.budget?.events = 900_000
        let text = String(repeating: "גב ", count: 185_000)
        engine.documentChanged(LineDocument(text))
        engine.type("ג", in: LineDocument())
        let logs = recording.finish(engine)
        try #require(logs.count == 3)
        #expect(logs.allSatisfy { $0.cut == nil && $0.checkpointHeader() != nil })
        #expect(logs[1].steps.first?.reads?.first?.before == text)
        #expect(logs.compactMap { $0.segment?.offset } == [0, 1, 2])
        var run = try SessionArchive.Run(object(logs[0]))
        run.count = 1
        var second = try self.object(logs[1])
        second["rankings"] = [["step": 0]]
        second["omittedMemorySteps"] = [0]
        let extended = run.extend(second)
        #expect(extended)
        #expect((run.header["rankings"] as? [Object])?.first?["step"] as? Int == 1)
        #expect(run.header["omittedMemorySteps"] as? [Int] == [1])
    }

    @Test func aKeyboardOpenedWithoutTypingSavesNothing() throws {
        var engine = TypingEngine()
        let recording = Recording()
        recording.start(&engine)
        engine.changeApp("ניסוי")
        engine.documentChanged(LineDocument("גב"))
        #expect(recording.finish(engine).isEmpty)
        for _ in 0..<300 { engine.documentChanged(LineDocument("גב")) }
        #expect(recording.finish(engine).first?.segment?.number == 0)
        engine.type("ג", in: LineDocument())
        #expect(recording.finish(engine).count == 1)
    }

    @Test func lowMemoryLimitsWhatALogHolds() {
        let megabyte = 1 << 20
        for (left, room) in [
            (0, SessionLog.Room.all), (1, .none), (15, .none), (16, .typing), (39, .typing), (40, .all), (100, .all),
        ] {
            #expect(SessionLog.Room(available: left * megabyte) == room)
        }
    }

    @Test func lowMemoryLeavesOutTheLearnedWordsAndKeepsTheTyping() throws {
        for lowFromTheStart in [true, false] {
            var engine = TypingEngine()
            engine.corrector = Corrector(source: SessionReplay.lexicon)
            engine.corrector?.changeMemory { $0.record("sample", after: nil) }
            let recording = Recording()
            recording.available.withLock { $0 = lowFromTheStart ? 20 << 20 : 0 }
            recording.start(&engine)
            engine.type("ab", in: LineDocument())
            recording.available.withLock { $0 = 20 << 20 }
            let saved = try #require(recording.finish(engine).last)
            #expect(saved.omittedMemorySteps == [0])
            #expect(saved.steps[0].words?.memory.counts == [:])
            #expect(saved.steps.contains { $0.edits != nil } && saved.cut == nil)
            #expect(engine.log?.isFull == false)
        }
    }

    @Test func lowMemoryStopsTheLogAndNeverTheTyping() throws {
        for warned in [true, false] {
            var engine = TypingEngine()
            engine.settings.languages = [.hebrew]
            engine.settings.autoCorrection = false
            let recording = Recording()
            recording.start(&engine)
            let host = ClippedDocument(window: 64)
            engine.type("גינול ", in: host)
            if warned {
                engine.log?.stopForMemory()
            } else {
                recording.available.withLock { $0 = 1 << 20 }
            }
            let text = String(repeating: "גינול ", count: 200)
            engine.type(text, in: host)
            #expect(host.text == "גינול " + text)
            #expect(engine.log?.isFull == true)
            #expect(engine.log?.steps.isEmpty == true)
            engine.log?.stopForMemory()
            let logs = recording.finish(engine)
            #expect(logs.count == 1)
            #expect(logs.last?.cut == .memory)
            #expect(logs.last?.steps.contains { $0.edits != nil } == true)
        }
    }

    @Test func stoppingInsideAStepLeavesThatStepOut() throws {
        var engine = TypingEngine()
        let recording = Recording()
        recording.start(&engine)
        let field = LineDocument()
        engine.type("גב", in: field)
        let whole = try #require(engine.log?.steps.count)
        let index = try #require(engine.log?.nextStep)
        let logged = engine.begins(.host)
        #expect(logged)
        engine.log?.stopForMemory()
        engine.ends()
        engine.recordTouch(.init(downMS: 1, downLateMS: 1), at: index)
        engine.type("ג", in: field)
        #expect(field.text == "גבג")
        #expect(engine.log?.steps.isEmpty == true && engine.log?.cut == .memory)
        let last = try #require(recording.finish(engine).last)
        #expect(last.steps.count == whole && last.cut == .memory)
        try SessionReplay.replay(joined([last]))
    }

    @Test func lowMemoryAtTheStartRecordsOnlyWhyNothingWas() throws {
        var engine = TypingEngine()
        let recording = Recording()
        recording.available.withLock { $0 = 1 << 20 }
        recording.start(&engine)
        engine.type("גב", in: LineDocument())
        let logs = recording.finish(engine)
        #expect(logs.count == 1)
        #expect(logs[0].cut == .memory && logs[0].steps.isEmpty)
    }

    @Test func oversizedStepMarksAGapAndContinues() throws {
        let recording = Recording()
        var engine = TypingEngine()
        recording.start(&engine)
        let field = ClippedDocument()
        engine.type("גנ", in: field)
        engine.handle(.paste(String(repeating: "ב", count: 300_000)), in: field)
        let next = try #require(engine.log?.nextStep)
        engine.type("ול", in: field)
        let logs = recording.finish(engine)
        try #require(logs.count == 2)
        #expect(logs[0].cut == .eventBudget)
        #expect(logs[1].segment?.offset == next)
        #expect(logs[1].steps.count == 2)
        #expect(logs[1].steps.last?.edits == [.insert("ל")])
        var run = try SessionArchive.Run(object(logs[0]))
        run.count = logs[0].steps.count
        let joined = try run.extend(object(logs[1]))
        #expect(!joined)
    }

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

    @Test func distinctSpellingsAndDeletionSurviveLiteralJSONAndReplay() throws {
        func snapshot(_ key: String) throws -> TypingMemory {
            var object = try #require(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(TypingMemory())) as? Object)
            object["following"] = ["root": [key: 1]]
            object["kept"] = [key]
            return try JSONDecoder().decode(TypingMemory.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let nfc = "caf\u{e9}"
        let nfd = "cafe\u{301}"
        let first = try snapshot(nfc)
        let second = try snapshot(nfd)
        let empty = TypingMemory()
        let single = try JSONEncoder().encode(log([first, second, empty]).compacted())
        let merged = try archive([log([first]), log([second, empty]).compacted()])
        for (file, index) in [(single, 1), (merged, 2)] {
            let restored = try SessionReplay.read(file, session: index).steps.compactMap { $0.words?.memory }
            let changed = restored[restored.count - 2]
            #expect(changed.following["root"]?.keys.first?.utf8.elementsEqual(nfd.utf8) == true)
            #expect(changed.kept.first?.utf8.elementsEqual(nfd.utf8) == true)
            #expect(restored.last == empty)
            let root = try #require(JSONSerialization.jsonObject(with: file) as? Object)
            let session = (root["sessions"] as? [Object])?.last ?? root
            let words = try #require(session["steps"] as? [Object]).compactMap { $0["words"] as? Object }
            #expect(words[words.count - 2]["memory"] is Object)
        }
    }

    @Test func loggingStopsAtAWholeStepAndOldLongLogsStillReplay() throws {
        var engine = TypingEngine()
        engine.log = SessionLog()
        let field = LineDocument()
        engine.perform(.character("a"), in: field)
        let count = engine.log?.steps.count
        engine.handle(.paste(String(repeating: "x", count: 600_000)), in: field)
        #expect(engine.log?.isFull == true)
        #expect(engine.log?.cut == .eventBudget)
        engine.perform(.character("b"), in: field)
        #expect(engine.log?.steps.count == count)
        try SessionReplay.replay(try #require(engine.log))
        var long = TypingEngine()
        long.log = SessionLog()
        long.log?.budget = nil
        for _ in 0..<1100 { long.finishWord(in: LineDocument()) }
        #expect(long.log!.steps.count == 1100)
        #expect(long.log!.checkpointHeader() == nil)
        try SessionReplay.replay(long.log!)
    }

    @Test func combinedHebrewReplaysWithAndWithoutTheBundledNetwork() throws {
        for network in [nil, SessionReplay.ModernHebrew.network] {
            var engine = TypingEngine()
            engine.settings.languages = [.hebrew]
            engine.settings.hebrewPredictionMode = .mixed
            engine.corrector = SessionReplay.ModernHebrew.corrector(mode: .mixed, network: network)
            engine.log = SessionLog()
            let field = LineDocument()
            for letter in "גינה" { engine.perform(.character(String(letter)), in: field) }
            let log = try #require(engine.log)
            #expect(log.steps.first?.words?.lexicon?.size == 10_244_904)
            try SessionReplay.replay(SessionReplay.read(archive([log.compacted()])))
        }
    }

    @Test func combinedLexiconAloneDoesNotAcquireCorpusSuggestions() throws {
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = .mixed
        engine.corrector = Corrector(
            source: SessionReplay.ModernHebrew.mixed, network: SessionReplay.ModernHebrew.network)
        engine.log = SessionLog()
        engine.perform(.character("א"), in: LineDocument())
        var log = try #require(engine.log)
        #expect(log.steps.first?.words?.lexicon?.corpus == false)
        try SessionReplay.replay(SessionReplay.read(archive([log.compacted()])))
        log.steps[0].words?.lexicon?.corpus = nil
        try SessionReplay.replay(SessionReplay.read(archive([log])))
    }

    @Test func batchesOnlySplitBetweenCompleteSteps() throws {
        let source = #"""
            {"build":"steps","meta":{"steps":[1,2]},"steps" : [
               {"input":{"host":{}},"edits":[{"insert":{"_0":"\"]},[\\"}}]},
               {"input":{"app":{"_0":"[a,b]"}}}
            ], "rankings":[]}
            """#
        let data = Data(source.utf8)
        let ranges = try data.withUnsafeBytes { try SessionArchive.stepRanges($0, batchBytes: 1) }
        #expect(ranges.count == 2)
        for range in ranges {
            let object = try #require(JSONSerialization.jsonObject(with: data[range]) as? Object)
            #expect(object["input"] is Object)
        }
        #expect(throws: SessionArchive.Failure.self) {
            try data[..<ranges.last!.upperBound].withUnsafeBytes { try SessionArchive.stepRanges($0) }
        }
    }

    @Test func memorySnapshotsUseOnlyTheirOwnBudget() throws {
        var memory = TypingMemory()
        for i in 0..<1800 { memory.record("sample\(i)", after: "previous") }
        let step = try #require(log([memory]).steps.first)
        var budget = SessionLog.Budget()
        var accepted = 0
        while budget.keeps(memory) {
            let kept = budget.accepts(step)
            #expect(kept)
            accepted += 1
        }
        #expect(accepted > 1)
        #expect(budget.snapshots < MemoryDelta.estimate(memory))
        #expect(budget.events > 0)
        #expect(!budget.full)
        let next = budget.accepts(step)
        #expect(next)
    }

    @Test func omittedMemoryKeepsEventsTimingAndTheLastAvailableBase() throws {
        for keepFirst in [true, false] {
            var engine = TypingEngine()
            engine.corrector = Corrector(source: SessionReplay.lexicon)
            engine.corrector?.changeMemory { $0.record("sample", after: nil) }
            engine.log = SessionLog(clock: .init { 1 })
            if !keepFirst { engine.log?.budget?.snapshots = 0 }
            let field = LineDocument()
            engine.perform(.character("a"), in: field)
            engine.log?.budget?.snapshots = 0
            engine.corrector?.changeMemory { $0.record("other", after: nil) }
            engine.perform(.character("b"), in: field)
            engine.perform(.character("c"), in: field)
            let recorded = try #require(engine.log)
            #expect(!recorded.isFull)
            #expect(recorded.cut == nil)
            #expect(recorded.steps.count == 3)
            #expect(recorded.steps.allSatisfy { $0.timeMS != nil && $0.edits != nil })
            #expect(recorded.omittedMemorySteps == (keepFirst ? [1] : [0, 1]))
            let earlier = log([engine.corrector!.memory])
            let merged = try archive([earlier, recorded.compacted()])
            for restored in [
                try SessionReplay.read(merged, session: 2),
                try SessionReplay.read(SessionReplay.write(recorded.compacted())),
            ] {
                #expect(restored.omittedMemorySteps == recorded.omittedMemorySteps)
                #expect(restored.steps[1].words?.memory.counts == (keepFirst ? ["sample": 1] : [:]))
                #expect(restored.steps.last?.edits == recorded.steps.last?.edits)
                try SessionReplay.replay(restored)
            }
        }
    }

    @Test func aSingleOversizedMemoryDoesNotEndRecording() throws {
        var engine = TypingEngine()
        engine.corrector = Corrector(source: SessionReplay.lexicon)
        let key = String(repeating: "x", count: 6_000_000)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TypingMemory())) as? Object)
        object["counts"] = [key: 1]
        let memory = try JSONDecoder().decode(TypingMemory.self, from: JSONSerialization.data(withJSONObject: object))
        engine.corrector?.changeMemory { $0 = memory }
        engine.log = SessionLog()
        engine.changeApp("test")
        engine.corrector = nil
        let field = LineDocument()
        engine.perform(.character("a"), in: field)
        let recorded = try #require(engine.log)
        #expect(recorded.omittedMemorySteps?.first == 0)
        #expect(recorded.steps.first?.words?.memory == TypingMemory())
        #expect(recorded.steps.last?.edits != nil)
        #expect(recorded.checkpointHeader() != nil)
        #expect(try SessionReplay.write(recorded.compacted()).count < 100_000)
    }

    @Test func aLargeSnapshotIsMarkedAndEveryTypedStepSurvives() throws {
        for bytes in [1_700_000, 4_000_000] {
            var engine = TypingEngine()
            engine.corrector = Corrector(source: SessionReplay.lexicon)
            var object = try #require(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(TypingMemory())) as? Object)
            object["counts"] = [String(repeating: "x", count: bytes): 1]
            let memory = try JSONDecoder().decode(
                TypingMemory.self, from: JSONSerialization.data(withJSONObject: object))
            engine.corrector?.changeMemory { $0 = memory }
            engine.log = SessionLog(clock: .init { 1 })
            engine.changeApp("test")
            engine.corrector = nil
            let field = LineDocument()
            for letter in "invented" { engine.perform(.character(String(letter)), in: field) }
            let log = try #require(engine.log)
            let restored = try SessionReplay.read(archive([log.compacted()]))
            #expect(restored.omittedMemorySteps == [0])
            #expect(restored.steps.count == 9)
            #expect(restored.steps.dropFirst().allSatisfy { $0.edits != nil && $0.timeMS != nil })
            #expect(restored.steps.map(\.edits) == log.steps.map(\.edits))
            #expect(restored.cut == nil)
        }
    }
}
