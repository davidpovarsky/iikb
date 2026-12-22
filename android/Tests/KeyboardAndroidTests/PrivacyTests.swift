import KeyboardCore
import Testing

@testable import KeyboardAndroid

struct PrivacyTests {
    @Test(arguments: [false, true])
    func learningFollowsTheEditorAcrossSettingsChanges(isPrivate: Bool) {
        var engine = TypingEngine()
        let corrector = Corrector(source: Lexicon(counts: [(word: "hello", count: 100.0)]))
        engine.corrector = corrector
        let before = corrector.memory
        let field = LineDocument()
        engine.update(
            InputTraits(
                android: "text other default sentences", smartPunctuation: true, requiresText: false,
                autocorrection: true, isPrivate: isPrivate))
        engine.enterField(field)
        engine.settings = KeyboardSettings(parsing: "predictiveText=false")
        for character in "hello" { engine.perform(.character(String(character)), in: field) }
        engine.perform(.space, in: field)
        engine.handle(.emoji("🍕", base: nil), in: field)
        engine.endSession()
        #expect(field.text == "hello 🍕")
        #expect((corrector.memory == before) == isPrivate)
        #expect((engine.emojiHistory == EmojiHistory()) == isPrivate)
    }
}
