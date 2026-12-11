import Testing

@testable import KeyboardCore

struct HanlinCorpusTests {
    private func packed(_ rows: [String]) -> Bytes {
        var offsets = [0]
        var data: [UInt8] = []
        for row in rows {
            data += Array(row.utf8)
            offsets.append(data.count)
        }
        func u32(_ value: Int) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        return Bytes(Array("HXC1".utf8) + u32(rows.count) + offsets.flatMap(u32) + data)
    }

    @Test func lookupAndNormalization() throws {
        let index = try #require(CorpusContextIndex(bytes: packed(["אמר ליה\tרב\tרבא", "שלום\tרב"])))
        #expect(index.count == 2)
        #expect(index.predictions(for: "אָמַר לֵיהּ") == ["רב", "רבא"])
        #expect(index.predictions(for: "שלום") == ["רב"])
        #expect(index.predictions(for: "חסר").isEmpty)
        #expect(CorpusContextIndex.normalized("רמב\"ם") == "רמב״ם")
        #expect(CorpusContextIndex.normalized("don't") == "don't")
        #expect(CorpusContextIndex(bytes: Bytes([1, 2, 3])) == nil)
    }

    @Test func corpusLeadsWithoutDiscardingCuratedAlternative() throws {
        let index = try #require(CorpusContextIndex(bytes: packed(["אני רוצה\tלהיות\tלראות\tלעשות"])))
        let counts: [(word: String, count: Double)] = [
            ("אני", 100), ("רוצה", 50), ("להיות", 30), ("לראות", 20), ("לעשות", 20), ("לדעת", 5),
        ]
        let corrector = Corrector(
            source: Lexicon(counts: counts),
            contextCandidates: ["אני רוצה": ["לדעת"]], corpusContext: index)
        let suggestions = corrector.predictions(after: "רוצה", earlier: "אני", context: "אני רוצה ").map(\.text)
        #expect(suggestions.first == "להיות")
        #expect(suggestions.contains("לדעת"))
    }

    @Test func corpusAndPersonalLearning() throws {
        let index = try #require(CorpusContextIndex(bytes: packed(["אמר ליה\tרב\tרבא"])))
        let counts: [(word: String, count: Double)] = [
            ("אמר", 20), ("ליה", 20), ("רב", 40), ("רבא", 30), ("אביי", 10), ("רמב״ם", 4),
        ]
        let lex = Lexicon(counts: counts)
        let corrector = Corrector(source: lex, corpusContext: index)
        #expect(lex.isWord("רמב״ם"))
        #expect(corrector.predictions(after: "ליה", earlier: "אמר", context: "אמר ליה ").first?.text == "רב")
        corrector.record("אביי", after: "ליה", earlier: "אמר")
        corrector.record("אביי", after: "ליה", earlier: "אמר")
        #expect(corrector.predictions(after: "ליה", earlier: "אמר", context: "אמר ליה ").first?.text == "אביי")
        #expect(
            corrector.snapshot().predictions(after: "ליה", earlier: "אמר", context: "אמר ליה ").first?.text == "אביי")
    }
}
