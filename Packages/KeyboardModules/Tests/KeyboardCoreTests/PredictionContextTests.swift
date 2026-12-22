import Testing

@testable import KeyboardCore

struct PredictionContextTests {
    private func keyboard(in document: TestDocument) -> TypingEngine {
        var engine = TypingEngine()
        engine.settings = .initial
        engine.corrector = Corrector(source: SessionReplay.lexicon, network: SessionReplay.network)
        engine.emojiCatalog = SessionReplay.catalog
        engine.defersSuggestions = true
        engine.documentChanged(document)
        return engine
    }

    private func rank(_ engine: inout TypingEngine) throws -> [Suggestion] {
        var job = try #require(engine.suggestionJob())
        job.run()
        engine.finish(job)
        try #require(!engine.suggestionsAreStale)
        return Array(engine.suggestions.prefix(engine.emojiSuggestions.isEmpty ? 3 : 2))
    }

    @Test func oldLanguageCannotSupplyTheNextRanking() throws {
        let document = TestDocument("hel")
        var engine = TypingEngine()
        engine.defersSuggestions = true
        engine.corrector = Corrector(
            source: Lexicon(counts: [
                (word: "hello", count: 900.0), (word: "help", count: 90.0), (word: "held", count: 10.0),
            ]))
        engine.documentChanged(document)
        var old = try #require(engine.suggestionJob())
        engine.corrector = Corrector(
            source: Lexicon(counts: [
                (word: "helmet", count: 810.0), (word: "helicopter", count: 90.0), (word: "health", count: 10.0),
            ]))
        engine.suggestionsChanged()
        old.run()
        engine.finish(old)
        #expect(engine.suggestionsAreStale)
        let current = try rank(&engine)
        #expect(current.map(\.text) == ["hel", "helmet", "helicopter"])
    }

    @Test func jobCannotFollowTheSamePrefixToAnotherKeyboard() throws {
        let document = TestDocument("hel")
        var first = keyboard(in: document)
        var second = keyboard(in: TestDocument("hel"))
        var old = try #require(first.suggestionJob())
        old.run()
        second.finish(old)
        #expect(second.suggestionsAreStale)
        first.finish(old)
        #expect(!first.suggestionsAreStale)
        #expect(try rank(&second) == first.suggestions)
    }

    @Test func pendingRankCannotOutliveSessionOrMemory() throws {
        for end in [true, false] {
            var engine = keyboard(in: TestDocument("hel"))
            var old = try #require(engine.suggestionJob())
            if end {
                engine.endSession()
            } else {
                engine.corrector?.changeMemory { $0.keep("hello") }
            }
            old.run()
            engine.finish(old)
            #expect(engine.suggestionsAreStale)
            #expect(engine.suggestions.isEmpty)
        }
    }

    @Test(arguments: [
        ("the train was delayed so i will be ", " for the meeting"),
        ("my phone is about to run out of ", " again"),
        ("can you review the pull request before ", " tomorrow?"),
        ("call me when you get ", " 🏡"),
        ("sorry, I can’t make it at 6. can you do ", " instead?"),
        ("thanks for the patch!\nlet me know if you ", " any help"),
    ])
    func pickingInTheMiddlePreservesBothSides(before: String, after: String) throws {
        let document = TestDocument(before + after)
        document.cursor = before.count
        var engine = keyboard(in: document)
        let offered = try rank(&engine)
        let pick = try #require(offered.first { $0.kind == .candidate })
        engine.accept(pick, in: document)
        #expect(document.text == before + pick.text + after)
        #expect(document.textBeforeInput == before + pick.text + " ")
        #expect(document.textAfterInput == String(after.dropFirst()))
    }

    @Test func replacingTheBeginningWhileRankingKeepsTheNewContext() throws {
        let document = TestDocument("i'm trying to cook dinner can you send me the ")
        var engine = keyboard(in: document)
        let dinner = try rank(&engine)
        let recipe = try #require(dinner.first { $0.text == "recipe" })
        engine.suggestionsChanged()
        var old = try #require(engine.suggestionJob())
        let changed = "i'm trying to find the bug can you send me the "
        document.text = changed
        document.cursor = document.text.count
        engine.documentChanged(document)
        engine.accept(recipe, in: document)
        #expect(document.text == changed)
        let current = try rank(&engine)
        #expect(current.first?.text == "code")
        old.run()
        engine.finish(old)
        #expect(engine.suggestions.prefix(current.count).elementsEqual(current))
        engine.type("c", in: document)
        let completions = try rank(&engine)
        let other = TestDocument(changed)
        var fresh = keyboard(in: other)
        fresh.type("c", in: other)
        let expected = try rank(&fresh)
        #expect(completions == expected)
        let code = try #require(completions.first { $0.text == "code" })
        engine.accept(code, in: document)
        #expect(document.text == changed + "code ")
    }
}
