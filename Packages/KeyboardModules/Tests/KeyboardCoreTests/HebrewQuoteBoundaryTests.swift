import Testing

@testable import KeyboardCore

struct HebrewQuoteBoundaryTests {
    private let quotes = ["\"", "“", "”", "״"]

    private func corrector(_ mode: HebrewPredictionMode) throws -> Corrector {
        let lexicon = Lexicon(counts: [
            (word: "דוא״ל", count: 50.0), (word: "דוא״לים", count: 40.0),
            (word: "דוא״לית", count: 20.0), (word: "המשך", count: 10.0),
            (word: "שגרה", count: 1000.0), (word: "לפני", count: 50.0),
        ])
        let records = ["modern", "torah", "aramaic"].flatMap { domain in
            [
                "@\(domain)\t10000\t1",
                "\(domain)|דוא״ל\t1000\t1\tהמשך\t1000",
            ]
        }.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
        var offsets = [0]
        var bytes: [UInt8] = []
        for row in records {
            bytes += row.utf8
            offsets.append(bytes.count)
        }
        func u32(_ value: Int) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(records.count) + offsets.flatMap(u32) + bytes)))
        return Corrector(
            source: lexicon, corpusContext: corpus, hebrewPredictionMode: mode, hebrewDomainLexicon: lexicon)
    }

    private func engine(_ mode: HebrewPredictionMode) throws -> TypingEngine {
        var engine = TypingEngine(traits: InputTraits(autocapitalization: .none))
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = mode
        engine.settings.smartPunctuation = false
        engine.corrector = try corrector(mode)
        return engine
    }

    @Test func nextWordKeysRequireHebrewLettersAlongsideQuotes() throws {
        let model = try corrector(.modern)
        func keys(_ text: String) -> [String] {
            let context = Words.context(before: text[text.endIndex...], in: text)
            return model.hebrewKeys(previous: context.previous, earlier: context.earlier, context: text)
        }
        for punctuation in ["׳", "״", "׳״"] {
            #expect(keys("שלום \(punctuation) ").isEmpty)
            #expect(keys("\(punctuation) שלום ") == ["שלום"])
        }
        #expect(keys("ג׳אז רמב״ם ") == ["רמב״ם", "ג׳אז רמב״ם", "<s> ג׳אז רמב״ם"])
        #expect(keys("ג׳ ") == ["ג׳", "<s> ג׳"])
    }

    @Test func internalHebrewQuoteSpellingsStayInTheCurrentWord() {
        for quote in quotes {
            for stem in ["דוא", "דּוּא"] {
                let word = stem + quote + "ל"
                #expect(Words.current(in: word) == word)
                #expect(Words.current(in: "לפני " + word) == word)
            }
        }
    }

    @Test func outerQuotesLatinDigitsAndNonHebrewJoinsKeepTheirBoundaries() {
        let cases: [(String, String)] = [
            ("\"שלום", "שלום"), ("“שלום", "שלום"), ("שלום\"", ""),
            ("שלום”", ""), ("\"שלום\"", ""), ("hello\"world", "world"),
            ("אב\"cd", "cd"), ("ab\"גד", "גד"), ("12\"אב", "אב"), ("אב\"12", "12"),
            ("don't", "don't"), ("O’Connor", "O’Connor"),
        ]
        for (text, expected) in cases {
            #expect(Words.current(in: text) == expected)
        }
    }

    @Test func wordRangesTreatInternalQuotesAsPartOfAHebrewWordOnly() {
        for quote in quotes {
            let word = "דוא" + quote + "ל"
            let text = Array("לפני \"" + word + "\" אחרי hello\"world")
            let found = Words.ranges(in: text).map { String(text[$0]) }
            #expect(found == ["לפני", word, "אחרי", "hello", "world"])
        }
    }

    @Test func followingContextUsesTheWholeAcronymInEveryMode() throws {
        for mode in HebrewPredictionMode.allCases {
            let corrector = try corrector(mode)
            for quote in quotes {
                let word = "דוא" + quote + "ל"
                let text = "לפני " + word + " "
                let context = Words.context(before: Words.current(in: text), in: text)
                #expect(context.previous == word)
                #expect(context.earlier == "לפני")
                let keys = corrector.hebrewKeys(
                    previous: context.previous, earlier: context.earlier, context: text)
                #expect(keys.first == "דוא״ל")
                #expect(keys.contains("לפני דוא״ל"))
                var engine = try engine(mode)
                let document = TestDocument(text)
                engine.documentChanged(document)
                #expect(engine.suggestions.first?.text == "המשך")
                #expect(document.text == text)
            }
        }
    }

    @Test func theBarKeepsTheWholeLiteralAndOffersItsCompletions() throws {
        for mode in HebrewPredictionMode.allCases {
            for quote in quotes {
                let word = "דוא" + quote + "ל"
                var engine = try engine(mode)
                let document = TestDocument("לפני " + word)
                engine.documentChanged(document)
                #expect(engine.suggestions.first == Suggestion(word, .literal))
                #expect(engine.suggestions.dropFirst().contains { $0.text == "דוא״לים" })
                #expect(engine.suggestions.allSatisfy { $0.kind != .correction })
                #expect(document.text == "לפני " + word)
            }
        }
    }

    @Test func typedAcronymsRemainWholeBeforeAndAfterSpace() throws {
        for mode in HebrewPredictionMode.allCases {
            for quote in quotes {
                let word = "דוא" + quote + "ל"
                var engine = try engine(mode)
                let document = TestDocument()
                engine.type(word, in: document)
                #expect(document.text == word)
                #expect(engine.suggestions.first == Suggestion(word, .literal))
                engine.type(" ", in: document)
                #expect(document.text == word + " ")
                #expect(engine.suggestions.first?.text == "המשך")
            }
        }
    }
}
