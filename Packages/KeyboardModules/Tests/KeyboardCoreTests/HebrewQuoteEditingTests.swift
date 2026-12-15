import Testing

@testable import KeyboardCore

struct HebrewQuoteEditingTests {
    private let quotes = ["\"", "“", "”", "״"]

    private func engine(_ mode: HebrewPredictionMode) -> TypingEngine {
        let lexicon = Lexicon(counts: [
            (word: "דוא״ל", count: 50.0), (word: "דוא״לים", count: 40.0),
            (word: "דוא״לית", count: 20.0),
        ])
        var engine = TypingEngine(traits: InputTraits(autocapitalization: .none))
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = mode
        engine.settings.smartPunctuation = false
        engine.corrector = Corrector(
            source: lexicon, hebrewPredictionMode: mode, hebrewDomainLexicon: lexicon)
        return engine
    }

    @Test func aPickAtEveryInteriorCaretReplacesTheWholeAcronym() throws {
        for mode in HebrewPredictionMode.allCases {
            for quote in quotes {
                let word = "דוא" + quote + "ל"
                for offset in 1..<word.count {
                    var engine = engine(mode)
                    let document = TestDocument("שלח " + word + " עכשיו")
                    document.cursor = "שלח ".count + offset
                    engine.documentChanged(document)
                    let span = engine.suggested
                    #expect(String(span.word) + span.tail == word)
                    #expect(engine.suggestions.first == Suggestion(String(word.prefix(offset)), .literal))
                    let completion = try #require(engine.suggestions.first { $0.text == "דוא״לים" })
                    engine.accept(completion, in: document)
                    #expect(document.text == "שלח דוא״לים עכשיו")
                    #expect(document.cursor == "שלח דוא״לים ".count)
                }
            }
        }
    }

    @Test func aSelectedAcronymKeepsItsLiteralAndCanBeCompleted() throws {
        for mode in HebrewPredictionMode.allCases {
            for quote in quotes {
                let word = "דוא" + quote + "ל"
                var engine = engine(mode)
                let document = TestDocument("שלח " + word + " עכשיו")
                document.select(word)
                engine.documentChanged(document)
                #expect(engine.suggestions.first == Suggestion(word, .literal))
                let completion = try #require(engine.suggestions.first { $0.text == "דוא״לים" })
                engine.accept(completion, in: document)
                #expect(document.text == "שלח דוא״לים עכשיו")
                #expect(document.cursor == "שלח דוא״לים ".count)
                #expect(document.selection == 0)
            }
        }
    }

    @Test func aSelectedInternalQuoteUsesObservedNeighborLetters() throws {
        for mode in HebrewPredictionMode.allCases {
            for quote in quotes {
                let word = "דוא" + quote + "ל"
                var engine = engine(mode)
                let document = TestDocument("שלח " + word + " עכשיו")
                document.cursor = "שלח דוא".count
                document.selection = 1
                engine.documentChanged(document)
                #expect(engine.suggestions.first == Suggestion(word, .literal))
                let completion = try #require(engine.suggestions.first { $0.text == "דוא״לים" })
                engine.accept(completion, in: document)
                #expect(document.text == "שלח דוא״לים עכשיו")
                #expect(document.cursor == "שלח דוא״לים ".count)
                #expect(document.selection == 0)
            }
        }
    }

    @Test func outerQuotesAndNonHebrewBoundariesStayOutsideTheReplacementRange() {
        let cases: [(String, String, String)] = [
            ("שלח שלו", "ם\" עכשיו", "שלום"), ("שלח שלו", "ם” עכשיו", "שלום"),
            ("say hel", "lo\"world", "hello"), ("שלח אב", "\"12", "אב"),
            ("say ab", "\"גד", "ab"), ("שלח אב\"", "cd", ""),
            ("שלח \"", "שלום", ""), ("שלח דוא\"", "", ""), ("שלח דוא”", "", ""),
        ]
        for (before, after, expected) in cases {
            var engine = engine(.modern)
            let document = TestDocument(before + after)
            document.cursor = before.count
            engine.documentChanged(document)
            let span = engine.suggested
            #expect(String(span.word) + span.tail == expected)
            #expect(document.text == before + after)
        }
    }

    @Test func newTypingInFrontOfExistingTextDoesNotConsumeItsTail() throws {
        var engine = engine(.modern)
        let document = TestDocument("מים")
        document.cursor = 0
        engine.documentChanged(document)
        engine.type("דוא", in: document)
        #expect(engine.isTyping)
        #expect(engine.suggested.tail.isEmpty)
        let completion = try #require(engine.suggestions.first { $0.text == "דוא״לים" })
        engine.accept(completion, in: document)
        #expect(document.text == "דוא״לים מים")
    }

    @Test func selectionsWithExternalPunctuationStillHideTheBar() {
        for selected in ["\"שלום\"", "hello\"world", "דוא\"ל\nחדש", "אב\"12", "ab\"גד", " "] {
            var engine = engine(.modern)
            let document = TestDocument(selected)
            document.select(selected)
            engine.documentChanged(document)
            #expect(engine.suggestions.isEmpty)
            #expect(document.text == selected)
        }
    }
}
