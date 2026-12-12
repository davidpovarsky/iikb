import Testing

@testable import KeyboardCore

/// Regressions from upstream 0e7caaa2 and 6447ce98, plus Niv's cloud and personal-memory boundaries.
struct PredictionRecoveryTests {
    private func deferred() -> TypingEngine {
        var engine = TypingEngine()
        engine.settings.autoCapitalization = false
        engine.settings.autoCorrection = false
        engine.corrector = Corrector(source: testLexicon)
        engine.defersSuggestions = true
        return engine
    }

    private func rank(_ engine: inout TypingEngine) throws {
        var job = try #require(engine.suggestionJob())
        job.run()
        engine.finish(job)
        #expect(!engine.suggestionsAreStale)
    }

    @Test func aCompletionCannotReplaceLettersTypedAfterItWasRanked() throws {
        var engine = deferred()
        let document = TestDocument("so ")
        engine.type("hel", in: document)
        try rank(&engine)
        let old = try #require(engine.suggestions.first { $0.text == "hello" })
        engine.type("p", in: document)
        #expect(engine.suggestionsAreStale)
        let tally = engine.tally
        let memory = engine.corrector?.memory
        engine.accept(old, in: document)
        #expect(document.text == "so help")
        #expect(engine.tally == tally)
        #expect(engine.corrector?.memory == memory)
        try rank(&engine)
        let literal = try #require(engine.suggestions.first { $0.kind == .literal })
        engine.accept(literal, in: document)
        #expect(document.text == "so help ")
    }

    @Test func aPreviousBarCannotReplaceTheFreshlyRankedWord() throws {
        var engine = deferred()
        let document = TestDocument("so ")
        engine.type("hel", in: document)
        try rank(&engine)
        let old = try #require(engine.suggestions.first { $0.text == "hello" })
        for _ in 0..<3 { engine.perform(.delete, in: document) }
        engine.type("wor", in: document)
        try rank(&engine)
        #expect(!engine.suggestions.contains(old))
        engine.accept(old, in: document)
        #expect(document.text == "so wor")
        let current = try #require(engine.suggestions.first { $0.kind != .literal })
        engine.accept(current, in: document)
        #expect(document.text == "so " + current.text + " ")
    }

    @Test func aLiteralPickKeepsTheCurrentWordWhileRankingIsLate() throws {
        var engine = deferred()
        let document = TestDocument("so ")
        engine.type("hel", in: document)
        try rank(&engine)
        let oldLiteral = try #require(engine.suggestions.first { $0.kind == .literal })
        engine.type("px", in: document)
        #expect(engine.suggestionsAreStale)
        engine.accept(oldLiteral, in: document)
        #expect(document.text == "so helpx ")
        #expect(engine.corrector?.memory.isKept("helpx") == true)
    }

    @Test func anOutdatedEmojiDoesNotReplaceTheCurrentWordOrTrainHistory() throws {
        var engine = deferred()
        engine.emojiCatalog = EmojiCatalog(text: "pizza\t🍕")
        let document = TestDocument("so ")
        engine.type("pizza", in: document)
        try rank(&engine)
        #expect(engine.emojiSuggestions == ["🍕"])
        engine.type("x", in: document)
        let history = engine.emojiHistory
        engine.accept(emoji: "🍕", in: document)
        #expect(document.text == "so pizzax")
        #expect(engine.emojiHistory == history)
        try rank(&engine)
        #expect(engine.emojiSuggestions.isEmpty)
        engine.accept(emoji: "🍕", in: document)
        #expect(document.text == "so pizzax")
    }

    @Test(arguments: [
        ("For your eyes only", "only"),
        ("טקסט פרטי בלבד", "בלבד"),
    ])
    func aNewFieldWithTheSameEndingCannotInheritTextOrUndo(_ original: String, _ suffix: String) {
        var engine = TypingEngine()
        let panel = LineDocument()
        engine.documentChanged(panel)
        engine.write(.text(original), in: panel)
        #expect(engine.canUndo)
        engine.leaveField()
        let host = LineDocument(suffix)
        engine.documentChanged(host)
        #expect(engine.text.before == suffix)
        #expect(engine.text.owned == 0)
        #expect(!engine.canUndo)
        #expect(!engine.canRedo)
        engine.perform(.undo, in: host)
        #expect(host.text == suffix)
        #expect(panel.text == original)
    }

    @Test func aRankingFromTheOldFieldIsRejectedEvenWhenTheNewTextMatches() throws {
        var engine = deferred()
        let oldField = TestDocument("so ")
        engine.type("hel", in: oldField)
        var oldJob = try #require(engine.suggestionJob())
        engine.leaveField()
        let newField = TestDocument("so hel")
        engine.documentChanged(newField)
        oldJob.run()
        engine.finish(oldJob)
        #expect(engine.suggestionsAreStale)
        #expect(engine.suggestions.isEmpty)
        try rank(&engine)
        #expect(engine.suggestions.contains { $0.text == "hello" })
    }

    @Test func leavingAFieldInvalidatesCloudResultsBeforeAndAfterIdenticalReentry() throws {
        var engine = try NivCloudPredictionTests().engine()
        let document = TestDocument()
        engine.type("שלח ה", in: document)
        let plan = try #require(engine.makeCloudPlan())
        #expect(engine.canApplyCloud(plan))
        engine.leaveField()
        #expect(!engine.canApplyCloud(plan))
        let appliedWhileAway = engine.applyCloud(["המסמך"], to: plan)
        #expect(!appliedWhileAway)
        let newField = TestDocument(document.text)
        engine.documentChanged(newField)
        #expect(!engine.canApplyCloud(plan))
        let appliedAfterReentry = engine.applyCloud(["המסמך"], to: plan)
        #expect(!appliedAfterReentry)
        #expect(newField.text == document.text)
    }

    @Test func keepingAOnceTypedWordRefreshesThePersonalCandidateCache() {
        let corrector = Corrector(source: testLexicon)
        corrector.record("helpo", after: "so")
        let typed = TypedWord("helpi", previous: "so")
        #expect(!corrector.ranked(typed).contains { $0.word == "helpo" })
        let counts = corrector.memory.counts
        corrector.changeMemory { $0.keep("helpo") }
        #expect(corrector.memory.counts == counts)
        let rebuilt = Corrector(source: testLexicon)
        rebuilt.changeMemory { $0 = corrector.memory }
        #expect(rebuilt.ranked(typed).contains { $0.word == "helpo" })
        #expect(corrector.ranked(typed).map(\.word).sorted() == rebuilt.ranked(typed).map(\.word).sorted())
    }
}
