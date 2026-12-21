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
