import Testing

@testable import KeyboardCore

struct HebrewSingleObservationNextTests {
    private let newWord = "קוזמוטרון"

    private func make(_ mode: HebrewPredictionMode, memory: TypingMemory? = nil) throws -> Corrector {
        let rows = ["@aramaic\t1000\t1", "@modern\t1000\t1", "@torah\t1000\t1"]
        var offsets = [0]
        var data: [UInt8] = []
        for row in rows {
            data += row.utf8
            offsets.append(data.count)
        }
        func u32(_ value: Int) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(rows.count) + offsets.flatMap(u32) + data)))
        let counts: [(word: String, count: Double)] = [
            ("שלום", 100), ("מכתב", 80), ("מסמך", 60), ("פגישה", 40),
        ]
        let words = Lexicon(counts: counts)
        let result = Corrector(
            source: words, corpusContext: corpus, hebrewPredictionMode: mode,
            hebrewDomainLexicon: mode == .mixed ? nil : words)
        if let memory { result.changeMemory { $0 = memory } }
        return result
    }

    @Test(arguments: HebrewPredictionMode.allCases)
    func nextWordLearnsOneActualObservationWithoutExplicitKeep(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let context = "בדקנו את "
        #expect(!c.predictions(after: "את", earlier: "בדקנו", context: context).contains { $0.text == newWord })
        c.record(newWord, after: "את", earlier: "בדקנו")
        #expect(c.memory.hebrewHistory(mode).count(of: newWord) == 1)
        #expect(!c.memory.isKept(newWord))
        #expect(c.predictions(after: "את", earlier: "בדקנו", context: context).contains { $0.text == newWord })
        #expect(
            c.snapshot().predictions(after: "את", earlier: "בדקנו", context: context).contains { $0.text == newWord })
        let restored = try make(mode, memory: c.memory)
        #expect(restored.predictions(after: "את", earlier: "בדקנו", context: context).contains { $0.text == newWord })
        c.forget(newWord, after: "את", earlier: "בדקנו")
        #expect(!c.predictions(after: "את", earlier: "בדקנו", context: context).contains { $0.text == newWord })
    }

    @Test(arguments: [HebrewPredictionMode.modern, .sacred])
    func weakNextWordEvidenceDoesNotBecomePrefixOrOtherDomainEvidence(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        c.record(newWord, after: "את", earlier: "בדקנו")
        #expect(
            !c.hebrewRanked(prefix: "קוז", previous: "את", earlier: "בדקנו", context: "בדקנו את ").contains(newWord))
        #expect(!c.hebrewRanked(previous: "את", earlier: "בדקנו", context: "בדקנו את ").contains(newWord))
        #expect(!c.predictions(after: "של", earlier: "זה", context: "זה של ").contains { $0.text == newWord })
        let other = try make(mode == .modern ? .sacred : .modern, memory: c.memory)
        #expect(!other.predictions(after: "את", earlier: "בדקנו", context: "בדקנו את ").contains { $0.text == newWord })
        #expect(c.correction(for: TypedWord("קוזמוטרן"), context: "בדקנו את ") == nil)
    }
}
