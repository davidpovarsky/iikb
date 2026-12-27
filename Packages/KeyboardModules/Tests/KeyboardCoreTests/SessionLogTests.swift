import Foundation
import Testing

@testable import KeyboardCore

struct SessionLogTests {
    static let sessions = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Sessions")
    private static let environment = ProcessInfo.processInfo.environment

    struct Typist {
        var engine = TypingEngine()
        let host = ClippedDocument(window: 40)
        let grid = phoneGrid(.english, .qwerty)
        private var aim = 0

        init() {
            engine.log = SessionLog(build: "made up")
            engine.corrector = Corrector(source: SessionReplay.lexicon, network: SessionReplay.network)
            engine.emojiCatalog = SessionReplay.catalog
            engine.swipeModel = swipe
            engine.defersSuggestions = true
            engine.changeApp("com.example.chat")
            engine.update(InputTraits(returnKind: .send))
            report()
            engine.use(grid)
        }

        mutating func report() {
            engine.documentChanged(host)
            if var job = engine.suggestionJob() {
                job.run()
                engine.finish(job)
            }
        }

        mutating func type(_ text: String) {
            for character in text {
                let label = character == " " ? "space" : String(character)
                let key = grid.rows.joined().first {
                    character == " " ? $0.key.action == .space : $0.key.action == .character(label)
                }!
                let offsets = [(-3.0, 2.0), (2.5, -4.0), (4.0, 3.0), (-1.5, -2.5), (0.5, 5.0)]
                let (dx, dy) = offsets[aim % offsets.count]
                aim += 1
                let tap = Tap(x: key.frame.midX + dx, y: key.frame.midY + dy, key: character == " " ? " " : label)
                engine.handle(.type(key.key, tap), in: host)
                report()
            }
        }

        mutating func delete(_ count: Int = 1) {
            for _ in 0..<count {
                engine.handle(.down(Key(.delete), tapCount: 1), in: host)
                engine.handle(.up(Key(.delete)), in: host)
                report()
            }
        }

        mutating func pick(_ text: String) {
            engine.accept(engine.suggestions.first { $0.text == text }!, in: host)
            report()
        }
    }

    static func session() -> (log: SessionLog, typed: String) {
        var typist = Typist()
        typist.type("helo thsre ")
        typist.type("how was yuor dsy")
        typist.pick(typist.engine.suggestions.first { $0.kind != .literal }!.text)
        typist.type("  i")
        typist.delete(2)
        typist.type("good ")
        typist.host.cursor = 0
        typist.report()
        typist.type("so ")
        typist.engine.endSession()
        return (typist.engine.log!, typist.host.text)
    }

    @Test func timingIsOptionalAndReplayIgnoresIt() throws {
        let old = #"{"build":"old","steps":[{"input":{"app":{"_0":"test"}},"bar":{"words":[],"emoji":[]}}]}"#
        let legacy = try SessionReplay.read(Data(old.utf8))
        #expect(legacy.steps.first?.timeMS == nil)
        #expect(legacy.startedAt == nil)
        try SessionReplay.replay(legacy)

        var engine = TypingEngine()
        let clock = SessionLog.Clock { ProcessInfo.processInfo.systemUptime }
        engine.log = SessionLog(clock: clock)
        engine.log?.startedAt = "2026-12-26T12:00:00Z"
        engine.log?.layout = .floating
        engine.log?.model = "iPad16,4"
        engine.log?.iOS = "26.0"
        let field = LineDocument()
        let tap = Tap(x: 25, y: 60, key: "a")
        engine.handle(.down(Key(.character("s")), tapCount: 1), in: field)
        engine.handle(.type(Key(.character("a")), tap), in: field)
        engine.handle(.up(Key(.character("a"))), in: field)
        var sample = SessionLog.Touch(downMS: 1, downLateMS: 2)
        sample.upMS = 50
        sample.upLateMS = 3
        sample.mainMS = 4
        engine.recordTouch(sample, at: 1)
        let read = try SessionReplay.read(SessionReplay.write(try #require(engine.log)))
        let times = read.steps.compactMap(\.timeMS)
        #expect(times.count == 3)
        #expect(times == times.sorted())
        #expect(times.first ?? -1 >= 0)
        #expect(read.steps[1].touch?.mainMS == 4)
        #expect(read.steps[1].touch?.upMS == 50)
        #expect(read.layout == .floating)
        #expect(read.startedAt == "2026-12-26T12:00:00Z")
        #expect(read.model == "iPad16,4")
        #expect(read.iOS == "26.0")
        #expect(read.clock == nil)
        try SessionReplay.replay(read)
    }

    @Test func staleAndMissingTapsAndDiscardedJobsAreDistinct() throws {
        var engine = TypingEngine()
        engine.log = SessionLog(clock: .init { ProcessInfo.processInfo.systemUptime })
        engine.corrector = Corrector(source: SessionReplay.lexicon)
        engine.defersSuggestions = true
        let field = LineDocument()
        engine.documentChanged(field)
        var old = try #require(engine.suggestionJob())
        old.run()
        engine.perform(.character("a"), in: field)
        engine.finish(old)
        let absent = Suggestion("never offered", .candidate)
        engine.accept(absent, in: field)
        engine.accept(emoji: "🐳", in: field)
        var current = try #require(engine.suggestionJob())
        current.run()
        engine.finish(current)
        engine.accept(absent, in: field)
        engine.accept(emoji: "🐳", in: field)
        let read = try SessionReplay.read(SessionReplay.write(try #require(engine.log)))
        #expect(read.steps.compactMap(\.ignored) == [.stale, .stale, .missing, .missing])
        let jobs = try #require(read.rankings)
        #expect(jobs.compactMap(\.used) == [false, true])
        for job in jobs {
            let times = [job.requestedMS, job.startedMS, job.finishedMS, job.receivedMS].compactMap { $0 }
            #expect(times.count == 4)
            #expect(times == times.sorted())
        }
        try SessionReplay.replay(read)
    }

    @Test func delayedJobKeepsTheStepThatRequestedIt() throws {
        var engine = TypingEngine()
        let field = LineDocument()
        engine.log = SessionLog(clock: .init { ProcessInfo.processInfo.systemUptime })
        engine.corrector = Corrector(source: SessionReplay.lexicon)
        engine.defersSuggestions = true
        engine.documentChanged(field)
        var old = try #require(engine.suggestionJob())
        let key = Key(.character("a"))
        engine.handle(.down(key, tapCount: 1), in: field)
        engine.handle(.type(key, Tap(x: 2, y: 3, key: "a")), in: field)
        engine.handle(.up(key), in: field)
        old.run()
        engine.finish(old)
        var current = try #require(engine.suggestionJob())
        current.run()
        engine.finish(current)
        #expect(engine.log?.rankings?.compactMap(\.step) == [0, 2])
    }

    @Test func replacingTheLogRetiresItsJobsEvenWithTheSameClock() throws {
        var engine = TypingEngine()
        let field = LineDocument()
        let clock = SessionLog.Clock { ProcessInfo.processInfo.systemUptime }
        engine.log = SessionLog(clock: clock)
        engine.corrector = Corrector(source: SessionReplay.lexicon)
        engine.defersSuggestions = true
        engine.documentChanged(field)
        for _ in 0..<10 { engine.perform(.character("a"), in: field) }
        var old = try #require(engine.suggestionJob())
        engine.log = SessionLog(clock: clock)
        engine.perform(.character("b"), in: field)
        old.run()
        engine.finish(old)
        #expect(engine.log?.rankings == nil)
        engine.log = nil
        #expect(engine.suggestionJob()?.timing == nil)
    }

    @Test func languageSwitchTimesTheReturnToLetters() throws {
        var engine = TypingEngine()
        let field = LineDocument()
        engine.log = SessionLog(clock: .init { 10 })
        engine.perform(.layer(.letters), in: field)
        engine.perform(.space, in: field)
        for index in 0...1 { engine.recordTouch(.init(downMS: 1, downLateMS: 2), at: index) }
        #expect(engine.log?.steps[0].touch?.downMS == 1)
        #expect(engine.log?.steps[1].touch == nil)
        try SessionReplay.replay(try #require(engine.log))
    }

    @Test func aHebrewCloudBarAndPickReplayOffline() throws {
        var engine = TypingEngine()
        let field = LineDocument()
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = .modern
        engine.settings.cloudHebrewPrediction = true
        engine.settings.autoCorrection = false
        engine.defersSuggestions = true
        engine.corrector = SessionReplay.ModernHebrew.corrector()
        engine.log = SessionLog(clock: .init { ProcessInfo.processInfo.systemUptime })
        engine.documentChanged(field)
        for letter in "שלח ה" {
            engine.perform(letter == " " ? .space : .character(String(letter)), in: field)
        }
        var job = try #require(engine.suggestionJob())
        job.run()
        engine.finish(job)
        let plan = try #require(job.cloudPlan)
        let applied = engine.applyCloud(["המסמך", "הקובץ"], to: plan)
        try #require(applied)
        let choice = try #require(engine.suggestions.first { $0.kind == .candidate })
        engine.accept(choice, in: field)
        var log = try SessionReplay.read(SessionReplay.write(try #require(engine.log)))
        #expect(log.steps.contains { $0.barSource == .cloud })
        #expect(log.steps.last?.edits?.isEmpty == false)
        log.rankings = nil
        for i in log.steps.indices { log.steps[i].timeMS = nil }
        let played = try SessionReplay.replay(log)
        #expect(played.steps.last?.edits == log.steps.last?.edits)
    }

    @Test func aSourceLabelCannotTurnAPendingLocalJobIntoACloudReply() throws {
        var log = Self.session().log
        let index = try #require(
            log.steps.firstIndex { step in
                if case .ranked = step.input { return step.bar != nil }
                return false
            })
        log.steps[index].barSource = .cloud
        try SessionReplay.replay(log)
        log.steps[index].bar?.words = [Suggestion("invented", .candidate)]
        #expect(throws: SessionReplay.Differs.self) { try SessionReplay.replay(log) }
    }

    @Test func privateTouchesAndIgnoredPicksLeaveNoTiming() throws {
        for content in [InputContent.other, .oneTimeCode, .creditCardNumber] {
            var engine = TypingEngine(traits: InputTraits(content: content, isPrivate: true))
            engine.log = SessionLog(clock: .init { 10 })
            engine.defersSuggestions = true
            engine.corrector = Corrector(source: testLexicon)
            let field = LineDocument()
            engine.handle(.type(Key(.character("x")), Tap(x: 5, y: 4, key: "x")), in: field)
            engine.recordTouch(.init(downMS: 1, downLateMS: 2), at: 0)
            engine.accept(Suggestion("absent", .candidate), in: field)
            engine.accept(emoji: "🐳", in: field)
            var job = try #require(engine.suggestionJob())
            job.run()
            engine.finish(job)
            #expect(engine.log?.steps.isEmpty == true)
            #expect(engine.log?.rankings == nil)
        }
    }

    @Test func aRecordedSessionReplaysAsItWasTyped() throws {
        let (log, typed) = Self.session()
        #expect(typed.hasPrefix("So "))
        #expect(log.steps.contains { if case .ranked = $0.input { true } else { false } })
        #expect(log.steps.contains { $0.bar != nil })
        #expect(log.steps.contains { $0.words != nil })
        #expect(!log.steps.contains { if case .action = $0.input { true } else { false } })
        let read = try SessionReplay.read(SessionReplay.write(log))
        let played = try SessionReplay.replay(read)
        #expect(played.steps.count == log.steps.count)
        #expect(played.steps.map(\.edits) == log.steps.map(\.edits))
    }

    @Test func aDoctoredLogFailsAtTheStepItChanged() throws {
        var log = Self.session().log
        let doctored = try #require(
            log.steps.indices.first { index in
                log.steps[index].edits?.contains { if case .insert("o") = $0 { true } else { false } } == true
            })
        log.steps[doctored].edits = [.insert("0")]
        #expect {
            try SessionReplay.replay(log)
        } throws: { error in
            let differs = error as? SessionReplay.Differs
            return differs?.step == doctored
                && differs?.description.contains("wrote insert \"o\", the log says insert \"0\"") == true
                && differs?.description.contains("the steps before it:") == true
        }
    }

    @Test func aCutOfASessionReplaysOnItsOwn() throws {
        let log = Self.session().log
        let start = try #require(
            log.steps.indices.first { log.steps[$0].reads?.last?.before?.hasSuffix("there ") == true })
        let cut = try SessionReplay.regression(log, from: start, to: start + 40)
        #expect(cut.steps.first?.words?.memory == TypingMemory())
        try SessionReplay.replay(SessionReplay.read(SessionReplay.write(cut)))
    }

    @Test func everyCaseReplays() throws {
        let cases = try FileManager.default.contentsOfDirectory(at: Self.sessions, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        #expect(!cases.isEmpty)
        for file in cases {
            do {
                try SessionReplay.replay(SessionReplay.read(Data(contentsOf: file)))
            } catch let differs as SessionReplay.Differs {
                Issue.record("\(file.lastPathComponent) \(differs)")
            }
        }
    }

    @Test(.enabled(if: environment["REPLAY"] != nil)) func replaysAnExportedSession() throws {
        let session = Int(Self.environment["REPLAY_SESSION"] ?? "1") ?? 0
        print("REPLAY session \(session)")
        let log = try SessionReplay.read(
            Data(contentsOf: URL(fileURLWithPath: Self.environment["REPLAY"]!)), session: session)
        let personal = Self.environment["REPLAY_NETWORK"].map {
            Network(bytes: [UInt8](FileManager.default.contents(atPath: $0)!), personal: true)!
        }
        if let part = log.segment, part.number > 0 {
            print(
                "REPLAY gap before segment \(part.number). Earlier field, shift, undo and learned memory are unknown.")
        }
        if let first = log.omittedMemorySteps?.min() {
            print(
                "REPLAY learned memory was not recorded at step \(first). Do not assume it was empty. Replay is approximate."
            )
        }
        if let cut = log.cut { print("REPLAY recording cut after \(log.steps.count) steps (\(cut.rawValue))") }
        if let name = Self.environment["REPLAY_CASE"] {
            let start = Int(Self.environment["REPLAY_FROM"] ?? "") ?? 0
            let end = Int(Self.environment["REPLAY_TO"] ?? "") ?? log.steps.count - 1
            try #require(log.steps.indices.contains(start) && end >= start)
            let cut = try SessionReplay.regression(log, from: start, to: end)
            let file = Self.sessions.appending(path: "\(name).json")
            try SessionReplay.write(cut, pretty: true).write(to: file)
            return print(
                "REPLAY wrote steps \(start) to \(min(end, log.steps.count - 1)) as \(file.resolvingSymlinksInPath().path)"
            )
        }
        print("REPLAY build \(log.build), \(log.steps.count) steps")
        do {
            try SessionReplay.replay(log, personal: personal)
            print("REPLAY matches all \(log.steps.count) steps")
        } catch let differs as SessionReplay.Differs {
            print(differs.description.split(separator: "\n").map { "REPLAY \($0)" }.joined(separator: "\n"))
            Issue.record("the replay differs at step \(differs.step)")
        }
    }
}
