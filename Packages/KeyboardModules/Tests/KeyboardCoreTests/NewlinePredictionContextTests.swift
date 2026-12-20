import Testing

@testable import KeyboardCore

struct NewlinePredictionContextTests {
    private let breaks = ["\n", "\r", "\r\n", "\u{0085}", "\u{2028}", "\u{2029}"]

    private func corrector(_ mode: HebrewPredictionMode) throws -> Corrector {
        let counts: [(word: String, count: Double)] = [
            ("פתיחה", 10), ("פורמט", 500), ("שגרה", 1000), ("המשך", 30),
            ("קודם", 5), ("לפני", 10),
        ]
        let lexicon = Lexicon(counts: counts)
        let records = ["modern", "torah", "aramaic"].flatMap { domain in
            [
                "@\(domain)\t10000\t1",
                "\(domain)|<s>\t1000\t2\tפתיחה\t990\tפורמט\t10",
                "\(domain)|לפני\t1000\t1\tהמשך\t1000",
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

    private func keys(_ text: String, corrector: Corrector) -> [String] {
        let context = Words.context(before: Words.current(in: text), in: text)
        return corrector.hebrewKeys(previous: context.previous, earlier: context.earlier, context: text)
    }

    private func bar(_ text: String, mode: HebrewPredictionMode) throws -> [Suggestion] {
        var engine = TypingEngine(traits: InputTraits(autocapitalization: .none))
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = mode
        engine.settings.autoCorrection = false
        engine.corrector = try corrector(mode)
        let document = TestDocument(text)
        engine.documentChanged(document)
        #expect(document.text == text)
        return engine.suggestions
    }

    @Test func newlineStartsAContextWithOrWithoutIndentation() {
        for lineBreak in breaks {
            for indentation in ["", " ", "  "] {
                for prefix in ["", "אב"] {
                    let text = "קודם לפני" + lineBreak + indentation + prefix
                    let context = Words.context(before: Words.current(in: text), in: text)
                    #expect(context.previous == "")
                    #expect(context.earlier == nil)
                }
            }
        }
    }

    @Test func firstWordOnANewLineKeepsSentenceStartBackoff() throws {
        let corrector = try corrector(.modern)
        for lineBreak in breaks {
            let text = "קודם לפני" + lineBreak + "ראשון "
            let context = Words.context(before: Words.current(in: text), in: text)
            #expect(context.previous == "ראשון")
            #expect(context.earlier == "")
            #expect(keys(text, corrector: corrector) == ["ראשון", "<s> ראשון"])
        }
    }

    @Test func longerContextNeverIncludesThePreviousLine() throws {
        let corrector = try corrector(.modern)
        for lineBreak in breaks {
            for line in ["אחד שני ", "אחד שני שלישי ", "אחד שני שלישי רביעי "] {
                let text = "קודם לפני" + lineBreak + line
                let actual = keys(text, corrector: corrector)
                #expect(actual == keys(line, corrector: corrector))
                #expect(!actual.contains { $0.contains("קודם") || $0.contains("לפני") })
            }
        }
    }

    @Test func ordinarySpacesAndOtherBoundariesKeepTheirPolicy() {
        let ordinary = "קודם לפני "
        let context = Words.context(before: Words.current(in: ordinary), in: ordinary)
        #expect(context.previous == "לפני")
        #expect(context.earlier == "קודם")
        for text in ["", " ", "לפני. ", "לפני! ", "לפני? "] {
            let context = Words.context(before: Words.current(in: text), in: text)
            #expect(context.previous == "")
            #expect(context.earlier == nil)
        }
        for boundary in ["\t", "\u{00A0}", ".", ",", ":", "/"] {
            for prefix in ["", "אב"] {
                let text = "לפני" + boundary + prefix
                let context = Words.context(before: Words.current(in: text), in: text)
                #expect(context.previous == nil)
                #expect(context.earlier == nil)
            }
        }
    }

    @Test func sentenceEndersInsideClosersRestartPredictionsAfterASpace() throws {
        for mode in HebrewPredictionMode.allCases {
            for prefix in ["", "פ"] {
                let start = try bar("קודם לפני! " + prefix, mode: mode)
                for sentence in ["(קודם לפני!)", "[קודם לפני?]", "“קודם לפני.”", "\"קודם לפני!\"", "(‘קודם לפני!’)"] {
                    let text = sentence + " " + prefix
                    let context = Words.context(before: Words.current(in: text), in: text)
                    #expect(context.previous == "")
                    #expect(context.earlier == nil)
                    #expect(try bar(text, mode: mode) == start)
                }
            }
        }
        let next = "(קודם לפני!) ראשון "
        let context = Words.context(before: Words.current(in: next), in: next)
        #expect(context.previous == "ראשון")
        #expect(context.earlier == "")
        for text in ["(7 p.m.) מחר", "“e.g.” ", "(A.M.) "] {
            #expect(Words.previous(before: Words.current(in: text), in: text) == nil)
        }
        for text in ["7 p.m. מחר", "(stop.m.) מחר"] {
            #expect(Words.previous(before: Words.current(in: text), in: text) == "")
        }
        for text in ["(לפני!)", "(לפני!)פ", "(לפני) ", "(לפני,) ", "לפני! ) ", "לפני\n) "] {
            #expect(Words.previous(before: Words.current(in: text), in: text) == nil)
        }
        for word in ["צה״ל", "צה\"ל", "ג׳ירפה", "ג'ירפה", "ג'"] {
            let text = word + " "
            #expect(Words.previous(before: Words.current(in: text), in: text) == word)
        }
    }

    @Test func coldPredictionsRestartAfterNewlinesInEveryMode() throws {
        for mode in HebrewPredictionMode.allCases {
            let start = try bar("", mode: mode)
            #expect(start.first?.text == "פתיחה")
            #expect(try bar("קודם לפני ", mode: mode).first?.text == "המשך")
            for lineBreak in breaks {
                #expect(try bar("קודם לפני" + lineBreak, mode: mode) == start)
                #expect(try bar("קודם לפני" + lineBreak + " ", mode: mode) == start)
            }
        }
    }

    @Test func prefixCompletionsRestartAfterNewlinesWithoutChangingTheLiteral() throws {
        for mode in HebrewPredictionMode.allCases {
            let start = try bar("פ", mode: mode)
            #expect(start.first == Suggestion("פ", .literal))
            #expect(start.dropFirst().first?.text == "פתיחה")
            for lineBreak in breaks {
                let actual = try bar("קודם לפני" + lineBreak + "פ", mode: mode)
                #expect(actual == start)
                #expect(actual.first == Suggestion("פ", .literal))
                #expect(actual.dropFirst().allSatisfy { $0.text.hasPrefix("פ") })
                #expect(!actual.contains { $0.kind == .correction })
            }
        }
    }
}
