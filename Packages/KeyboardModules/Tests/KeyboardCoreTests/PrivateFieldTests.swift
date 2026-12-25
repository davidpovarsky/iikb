import Testing

@testable import KeyboardCore

struct PrivateFieldTests {
    private let plain = InputTraits(autocapitalization: .none, autocorrection: false)
    private let restricted = InputTraits(autocapitalization: .none, autocorrection: false, isPrivate: true)

    @Test func newTraitsCannotSettleAPrivateWordAsPublic() {
        var engine = TypingEngine(traits: restricted)
        let corrector = Corrector(source: testLexicon)
        engine.corrector = corrector
        engine.type("secret", in: LineDocument())
        engine.update(plain)
        let next = LineDocument()
        engine.documentChanged(next)
        #expect(!engine.canUndo)
        engine.type("public ", in: next)
        #expect(corrector.memory.counts == ["public": 1])
    }

    @Test func onlyPublicFieldsTeachTheKeyboard() {
        var engine = TypingEngine(traits: plain)
        let corrector = Corrector(source: testLexicon)
        engine.corrector = corrector
        engine.changeApp("example.chat")
        engine.log = SessionLog()
        engine.type("first ", in: LineDocument())
        engine.leaveField()
        let learned = corrector.memory
        #expect(learned.counts["first"] == 1)
        #expect(engine.log?.steps.isEmpty == false)

        let field = LineDocument("borrowed")
        engine.update(restricted)
        engine.documentChanged(field)
        for character in " alpha  bravo" {
            let label = String(character)
            let frame = KeyGrid.standard.frame(of: label)!
            let tap = Tap(x: frame.midX, y: frame.midY, key: label)
            engine.handle(.type(Key(character == " " ? .space : .character(label)), tap), in: field)
        }
        engine.accept(Suggestion("bravo", .literal), in: field)
        let typed = field.text
        #expect(typed.hasSuffix("bravo "))
        #expect(corrector.memory == learned)
        engine.perform(.undo, in: field)
        #expect(field.text != typed)
        #expect(corrector.memory == learned)
        engine.perform(.redo, in: field)
        #expect(field.text == typed)
        #expect(corrector.memory == learned)
        engine.type("tail", in: field)
        field.clear()
        engine.documentChanged(field)
        engine.type("last", in: field)
        engine.endSession()
        engine.leaveField()
        #expect(corrector.memory == learned)
        #expect(engine.log == nil)

        engine.update(plain)
        engine.type("after ", in: LineDocument())
        #expect(corrector.memory.counts == ["first": 1, "after": 1])
    }

    @Test func privatePicksStillWriteWithoutKeepingEmojiOrRecordingTheField() throws {
        var engine = TypingEngine(traits: restricted)
        engine.log = SessionLog()
        engine.corrector = Corrector(source: testLexicon)
        engine.emojiCatalog = EmojiCatalog(text: "pizza\t🍕")
        engine.defersSuggestions = true
        let field = LineDocument()
        engine.handle(.emoji("👍🏽", base: "👍"), in: field)
        engine.type(" pizza", in: field)
        var job = try #require(engine.suggestionJob())
        job.run()
        engine.finish(job)
        #expect(engine.emojiSuggestions == ["🍕"])
        engine.accept(emoji: "🍕", in: field)
        #expect(field.text == "👍🏽 🍕 ")
        #expect(engine.emojiHistory == EmojiHistory())
        #expect(engine.log?.steps.isEmpty == true)
    }

    @Test func aNewCorrectorCanUseSavedWordsWithoutLearningInThisField() {
        var engine = TypingEngine(traits: InputTraits(autocapitalization: .none, isPrivate: true))
        engine.corrector = Corrector(source: testLexicon)
        let field = LineDocument()
        engine.type("h", in: field)
        let replacement = Corrector(source: testLexicon)
        replacement.replacements = ["hx": "hello"]
        replacement.record("saved", after: nil)
        let learned = replacement.memory
        engine.corrector = replacement
        engine.settings.predictiveText = false
        engine.type("x ", in: field)
        engine.endSession()
        #expect(field.text == "hello ")
        #expect(replacement.memory == learned)
    }

    @Test func becomingPrivateDropsLiveAndResumedDrafts() throws {
        var engine = TypingEngine(traits: plain)
        let field = LineDocument()
        engine.write(.dictated("hello", plain: "hello", id: "live"), in: field)
        let live = engine.takeDraft()
        let draft = try #require(live)
        engine.resume(draft)
        engine.update(restricted)
        #expect(engine.takeDraft() == nil)
        engine.resume(draft)
        engine.documentChanged(field)
        engine.type(" more", in: field)
        engine.leaveField()
        #expect(engine.takeDictations().isEmpty)
    }

    @Test func privacyDoesNotDiscardAnEarlierFieldsOutcome() {
        var engine = TypingEngine(traits: plain)
        engine.write(.dictated("hello", plain: "hello", id: "previous"), in: LineDocument())
        engine.leaveField()
        engine.update(restricted)
        #expect(engine.takeDictations().map(\.id) == ["previous"])
    }
}
