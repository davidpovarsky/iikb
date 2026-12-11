import Testing

@testable import KeyboardCore

struct HanlinHebrewPunctuationTests {
    @Test func visibleHebrewBracketsProduceLogicalUnicode() {
        for language in [Language.hebrew, .english] {
            var engine = TypingEngine()
            engine.settings.languages = [language]
            engine.settings.autoCapitalization = false
            let doc = TestDocument(language == .hebrew ? "שלום " : "hello ")
            engine.documentChanged(doc)
            let pairs = [(")", "("), ("]", "["), ("}", "{")]
            for (right, left) in pairs {
                let opening = language == .hebrew ? right : left
                let closing = language == .hebrew ? left : right
                for symbol in [opening, closing] {
                    let key = Key.character(symbol)
                    engine.handle(.type(key, Tap(x: 0, y: 0, key: symbol)), in: doc)
                }
            }
            let expected = (language == .hebrew ? "שלום " : "hello ") + "()[]{}"
            #expect(doc.text == expected)
            #expect(!doc.text.unicodeScalars.contains { [0x200E, 0x200F, 0x202E].contains($0.value) })
        }
    }

    @Test func flickAndSlideShareTheSameMapping() {
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        let doc = TestDocument("שלום ")
        engine.documentChanged(doc)
        let context = LayoutContext(
            device: .pad, layer: .letters, screen: Size(width: 834, height: 1194), settings: engine.settings)
        let keys = Layouts.layout(for: context).keys
        let open = keys.first { $0.secondary == ")" }!
        let close = keys.first { $0.secondary == "(" }!
        engine.handle(.type(open, Tap(x: 0, y: 0, key: open.text(shifted: false, flicked: true)!)), in: doc)
        engine.type("בדיקה", in: doc)
        engine.handle(.type(close, Tap(x: 0, y: 0, key: close.text(shifted: false, flicked: true)!)), in: doc)
        #expect(doc.text == "שלום (בדיקה)")
        engine.handle(.slide("]"), in: doc)
        engine.handle(.slide("["), in: doc)
        #expect(doc.text == "שלום (בדיקה)[]")
    }

    @Test func logicalTextAndPasteAreNeverReversed() {
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        let doc = TestDocument("עברית ")
        engine.documentChanged(doc)
        engine.perform(.character("("), in: doc)
        engine.perform(.character(")"), in: doc)
        engine.handle(.paste("[טקסט]{English}"), in: doc)
        #expect(doc.text == "עברית ()[טקסט]{English}")
        engine.perform(.space, in: doc)
        for glyph in ["<", ">"] {
            engine.handle(.type(.character(glyph), Tap(x: 0, y: 0, key: glyph)), in: doc)
        }
        #expect(doc.text.hasSuffix(" <>"))
    }
}
