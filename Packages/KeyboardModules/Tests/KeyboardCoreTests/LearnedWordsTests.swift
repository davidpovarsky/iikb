import Foundation
import Testing

@testable import KeyboardCore

struct LearnedWordsTests {
    @Test func aRevertSurvivesForgettingCountsUntilExplicitlyRemoved() throws {
        var engine = TypingEngine.correcting()
        let document = TestDocument("so ")
        engine.documentChanged(document)
        engine.type("helo ", in: document)
        engine.perform(.delete, in: document)
        let revert = try #require(engine.suggestions.first { $0.kind == .revert })
        engine.accept(revert, in: document)
        let corrector = try #require(engine.corrector)
        let word = try #require(corrector.memory.learnedWords.first { $0.key == "helo" })
        #expect(word.kept)
        #expect(word.spellings == ["helo": 1])
        corrector.changeMemory { $0.forgetUsage(of: "Helo") }
        let data = try JSONEncoder().encode(corrector.memory)
        let reloaded = try JSONDecoder().decode(TypingMemory.self, from: data)
        #expect(reloaded.learnedWords.first { $0.key == "helo" }?.kept == true)
        corrector.changeMemory { $0 = reloaded }
        engine.type("helo ", in: document)
        #expect(document.text == "so helo helo ")
        corrector.changeMemory { $0.stopKeeping("HELO") }
        engine.type("helo ", in: document)
        #expect(document.text == "so helo helo hello ")
    }

    @Test func forgetsEachSpellingAndEveryContextInEveryApp() throws {
        let corrector = Corrector(source: testLexicon)
        for app in ["mail", "chat"] {
            corrector.app = app
            corrector.record("O’Neil", after: "to", earlier: "speak")
            corrector.record("o'neil", after: "")
            corrector.record("wrote", after: "o'neil", earlier: "")
            corrector.record("back", after: "wrote", earlier: "o’neil")
            corrector.record("often", after: "wrote", earlier: "he")
        }
        let entry = try #require(corrector.memory.learnedWords.first { $0.key == "o'neil" })
        #expect(!entry.kept)
        #expect(entry.spellings == ["O'Neil": 2, "o'neil": 2])
        #expect(entry.apps == ["mail": 2, "chat": 2])
        corrector.changeMemory { $0.forgetUsage(of: "O’NEIL") }
        let memory = corrector.memory
        #expect(memory.total == 6)
        #expect(memory.counts == ["wrote": 2, "back": 2, "often": 2])
        #expect(memory.following == ["wrote": ["back": 2, "often": 2], "he wrote": ["often": 2]])
        for app in ["mail", "chat"] {
            let words = try #require(memory.apps?[app])
            #expect(words.total == 3)
            #expect(words.counts == ["wrote": 1, "back": 1, "often": 1])
            #expect(words.following == ["wrote": ["back": 1, "often": 1]])
        }
    }

    @Test func forgetUpdatesDictionaryWithoutClearingUnrelatedLearning() {
        let corrector = Corrector(source: testLexicon)
        for _ in 0..<5 { corrector.record("iikb", after: "use") }
        corrector.changeMemory {
            $0.recordAfterSpace(isSpace: true)
            $0.keep("other")
            $0.touches.learn([TapSample(tap: Tap(x: 7.6, y: 2.5, key: "m"), intended: "m")], on: .standard)
        }
        let touches = corrector.memory.touches
        #expect(corrector.typedWords.often == ["iikb"])
        corrector.changeMemory { $0.forgetUsage(of: "IIKB") }
        #expect(corrector.typedWords == Vocabulary.Typed())
        #expect(corrector.memory.learnedWords.map(\.key) == ["other"])
        #expect(corrector.memory.touches == touches)
        #expect(corrector.memory.spacesAfterSpace == 1)
    }

    @Test func learnedWordsStayScopedWithoutDoubleCountingHebrewDomains() throws {
        var memory = TypingMemory()
        for mode in [HebrewPredictionMode.modern, .modern, .sacred] {
            memory.record("מקלדת", after: "על")
            memory.recordHebrew("מקלדת", after: "על", earlier: nil, mode: mode)
        }
        memory.record("מחשבון", after: "על")
        memory.recordHebrew("מחשבון", after: "על", earlier: nil, mode: .modern)
        memory.keep("אחר")
        let learned = memory.learnedWords
        #expect(learned.map(\.key) == ["אחר", "מחשבון", "מקלדת"])
        #expect(learned.first { $0.key == "מקלדת" }?.spellings == ["מקלדת": 3])
        #expect(learned.first { $0.key == "אחר" }?.kept == true)
        #expect(learned.first { $0.key == "אחר" }?.spellings.isEmpty == true)
        let modern = memory.hebrewHistory(.modern).learnedWords
        let sacred = memory.hebrewHistory(.sacred).learnedWords
        #expect(modern.first { $0.key == "מקלדת" }?.spellings == ["מקלדת": 2])
        #expect(sacred.first { $0.key == "מקלדת" }?.spellings == ["מקלדת": 1])
        #expect(!sacred.contains { $0.key == "מחשבון" || $0.key == "אחר" })
    }

    @Test func forgetUsageClearsEveryStoredHebrewDomainAndItsApps() throws {
        let otherWords = ["modern": "מחשבון", "sacred": "גמרא", "legacy": "ארכיון"]
        let domains = otherWords.mapValues { history(keeping: $0) }
        let original = try storing(domains, in: history(keeping: "כללי"))
        var memory = original
        memory.forgetUsage(of: "צ‘יפס")
        memory = try JSONDecoder().decode(TypingMemory.self, from: JSONEncoder().encode(memory))
        let stored = try storedDomains(in: memory)
        #expect(Set(stored.keys) == Set(domains.keys))
        for (name, other) in otherWords.merging(["global": "כללי"], uniquingKeysWith: { $1 }) {
            let result = try #require(name == "global" ? memory : stored[name])
            let before = try #require(name == "global" ? original : domains[name])
            #expect(result.counts == ["כתב": 1, "על": 1, other: 1])
            #expect(result.total == 3)
            #expect(result.following == ["אמר": [other: 1], "הוא אמר": [other: 1], "כתב": ["על": 1]])
            let app = try #require(result.apps?["mail"])
            #expect(app.counts == result.counts)
            #expect(app.total == 3)
            #expect(app.following == ["אמר": [other: 1], "כתב": ["על": 1]])
            #expect(result.kept == before.kept)
            #expect(result.touches == before.touches)
            #expect(result.keysAfterSpace == before.keysAfterSpace)
            #expect(result.spacesAfterSpace == before.spacesAfterSpace)
            let kept = try #require(result.learnedWords.first { $0.key == "צ'יפס" })
            #expect(kept.kept && kept.spellings.isEmpty && kept.apps.isEmpty)
        }
        let forgotten = memory
        memory.forgetUsage(of: "צ’יפס")
        #expect(memory == forgotten)
    }

    @Test func stopKeepingClearsStoredDomainKeepsWithoutChangingUsage() throws {
        let otherWords = ["modern": "מחשבון", "sacred": "גמרא", "legacy": "ארכיון"]
        let domains = otherWords.mapValues { history(keeping: $0) }
        let original = try storing(domains, in: history(keeping: "כללי"))
        var memory = original
        memory.stopKeeping("צ‘יפס")
        memory = try JSONDecoder().decode(TypingMemory.self, from: JSONEncoder().encode(memory))
        let stored = try storedDomains(in: memory)
        #expect(Set(stored.keys) == Set(domains.keys))
        for (name, other) in otherWords.merging(["global": "כללי"], uniquingKeysWith: { $1 }) {
            let result = try #require(name == "global" ? memory : stored[name])
            let before = try #require(name == "global" ? original : domains[name])
            #expect(result.kept == [other])
            #expect(!result.isKept("צ’יפס"))
            #expect(result.counts == before.counts)
            #expect(result.following == before.following)
            #expect(result.total == before.total)
            #expect(result.apps == before.apps)
            #expect(result.touches == before.touches)
            #expect(result.keysAfterSpace == before.keysAfterSpace)
            #expect(result.spacesAfterSpace == before.spacesAfterSpace)
            let learned = try #require(result.learnedWords.first { $0.key == "צ'יפס" })
            #expect(!learned.kept && learned.spellings == ["צ'יפס": 1] && learned.apps == ["mail": 1])
        }
        let stopped = memory
        memory.stopKeeping("צ’יפס")
        #expect(memory == stopped)
    }

    @Test func forgettingAnEmptyKeyLeavesAllLearningUntouched() throws {
        var memory = try storing(["modern": history(keeping: "מחשבון")], in: history(keeping: "כללי"))
        let original = memory
        memory.forgetUsage(of: "")
        #expect(memory == original)
    }

    private func history(keeping other: String) -> TypingMemory {
        var memory = TypingMemory()
        var app = AppWords()
        let records = [
            ("צ’יפס", "אמר", "הוא"), ("כתב", "צ'יפס", "על"),
            ("על", "כתב", "צ‘יפס"), (other, "אמר", "הוא"),
        ]
        for (word, previous, earlier) in records {
            memory.record(word, after: previous, earlier: earlier)
            app.record(Words.plain(word), after: Words.plain(previous))
        }
        memory.apps = ["mail": app]
        memory.keep("צ’יפס")
        memory.keep(other)
        memory.recordAfterSpace(isSpace: true)
        memory.recordAfterSpace(isSpace: false)
        memory.touches.learn([TapSample(tap: Tap(x: 7.6, y: 2.5, key: "m"), intended: "m")], on: .standard)
        return memory
    }

    private func storing(_ domains: [String: TypingMemory], in memory: TypingMemory) throws -> TypingMemory {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(memory)) as? [String: Any])
        json["hebrewDomains"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(domains))
        return try JSONDecoder().decode(TypingMemory.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func storedDomains(in memory: TypingMemory) throws -> [String: TypingMemory] {
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(memory)) as? [String: Any])
        let domains = try #require(json["hebrewDomains"])
        return try JSONDecoder().decode(
            [String: TypingMemory].self, from: JSONSerialization.data(withJSONObject: domains))
    }

    @Test func explicitChoicesAreVisibleAndClearSeparatelyFromUsage() throws {
        var typist = SessionLogTests.Typist()
        typist.type("i know its")
        typist.pick(try #require(typist.engine.suggestions.first { $0.kind == .literal }).text)
        typist.type("i know its")
        typist.pick(try #require(typist.engine.suggestions.first { $0.text == "it’s" }).text)
        let corrector = try #require(typist.engine.corrector)
        var memory = try JSONDecoder().decode(TypingMemory.self, from: JSONEncoder().encode(corrector.memory))
        for key in ["its", "it's"] {
            let entry = try #require(memory.learnedWords.first { $0.key == key })
            #expect(!entry.kept)
            #expect(entry.apostropheChoices == 1)
            #expect(entry.apps == ["com.example.chat": 1])
        }
        memory.forgetUsage(of: "Its")
        let pick = try #require(memory.learnedWords.first { $0.key == "its" })
        #expect(pick.apostropheChoices == 1)
        #expect(pick.spellings.isEmpty && pick.apps.isEmpty)
        memory.stopKeeping("ITS")
        #expect(!memory.learnedWords.contains { $0.key == "its" })
        #expect(memory.apostropheLogOdds(for: "its") > 0)
        memory.stopKeeping("It’s")
        #expect(memory.apostropheLogOdds(for: "its") == 0)
        #expect(memory.learnedWords.first { $0.key == "it's" }?.apostropheChoices == 0)
        #expect(memory.count(of: "it's") == 1)
    }
}
