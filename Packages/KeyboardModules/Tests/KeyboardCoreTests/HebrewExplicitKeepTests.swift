import Testing

@testable import KeyboardCore

struct HebrewExplicitKeepTests {
    private let learnedWord = "מזנקר"

    private func engine(_ mode: HebrewPredictionMode) throws -> TypingEngine {
        let rows = ["@aramaic\t1000\t1", "@modern\t1000\t1", "@torah\t1000\t1"]
        var offsets = [0]
        var bytes: [UInt8] = []
        for row in rows {
            bytes += row.utf8
            offsets.append(bytes.count)
        }
        func u32(_ value: Int) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(rows.count) + offsets.flatMap(u32) + bytes)))
        let words = Lexicon(counts: [(word: "מכתב", count: 100.0), (word: "מסמך", count: 100.0)])
        var engine = TypingEngine()
        engine.settings = .initial
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = mode
        engine.corrector = Corrector(
            source: words, corpusContext: corpus, hebrewPredictionMode: mode,
            hebrewDomainLexicon: mode == .mixed ? nil : words)
        return engine
    }

    private func openField(_ text: String, in engine: inout TypingEngine) -> TestDocument {
        engine.leaveField()
        let document = TestDocument(text)
        let report = engine.documentChanged(document)
        #expect(report == .changed)
        #expect(engine.text.before == text)
        #expect(engine.text.owned == 0)
        return document
    }

    private func type(_ word: String, in engine: inout TypingEngine, document: TestDocument) {
        for character in word {
            let glyph = String(character)
            engine.handle(.type(.character(glyph), Tap(x: 0, y: 0, key: glyph)), in: document)
        }
    }

    private func bar(in engine: inout TypingEngine, prefix: String = "") -> [String] {
        _ = openField("אמר " + prefix, in: &engine)
        return engine.suggestions.map(\.text)
    }

    @Test(arguments: HebrewPredictionMode.allCases)
    func explicitLiteralPickMakesUnknownWordAvailableAfterOneObservation(_ mode: HebrewPredictionMode) throws {
        var keyboard = try engine(mode)
        let corrector = try #require(keyboard.corrector)
        #expect(keyboard.app == nil)
        #expect(!corrector.source.isWord(learnedWord))
        #expect(!bar(in: &keyboard).contains(learnedWord))
        #expect(!bar(in: &keyboard, prefix: "מז").contains(learnedWord))

        let first = openField("אמר ", in: &keyboard)
        type(learnedWord, in: &keyboard, document: first)
        let literal = try #require(keyboard.suggestions.first { $0.kind == .literal && $0.text == learnedWord })
        keyboard.accept(literal, in: first)
        #expect(first.text == "אמר \(learnedWord) ")
        #expect(corrector.memory.isKept(learnedWord))
        #expect(corrector.memory.count(of: learnedWord) == 1)
        #expect(corrector.memory.hebrewHistory(mode).count(of: learnedWord) == 1)
        #expect(bar(in: &keyboard).contains(learnedWord))
        #expect(bar(in: &keyboard, prefix: "מז").contains(learnedWord))

        let second = openField("אמר ", in: &keyboard)
        type(learnedWord, in: &keyboard, document: second)
        keyboard.handle(.type(Key(.space), Tap(x: 0, y: 0, key: " ")), in: second)
        #expect(second.text == "אמר \(learnedWord) ")
        #expect(corrector.memory.count(of: learnedWord) == 2)
        #expect(corrector.memory.hebrewHistory(mode).count(of: learnedWord) == 2)
        #expect(bar(in: &keyboard).contains(learnedWord))
        #expect(bar(in: &keyboard, prefix: "מז").contains(learnedWord))
    }
}
