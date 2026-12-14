import Testing

@testable import KeyboardCore

struct HebrewDomainCandidateBudgetTests {
    private let target = "מקלדת"

    private func make(_ mode: HebrewPredictionMode, includeDomain: Bool = true) throws -> Corrector {
        let letters = Array("אבגדהוזחטיכלמנסעפצקרשת")
        var counts: [(word: String, count: Double)] = (0..<40).map {
            (word: "מ" + String(letters[$0 / letters.count]) + String(letters[$0 % letters.count]), count: 100.0)
        }
        counts.append((target, 1))
        let lexicon = Lexicon(counts: counts)
        let domainCounts: [(word: String, count: Double)] = [(target, 1)]
        let domain = Lexicon(counts: domainCounts)
        let rows = ["@aramaic\t1000\t1", "@modern\t1000\t1", "@torah\t1000\t1"]
        var offsets = [0]
        var data: [UInt8] = []
        for row in rows {
            data += row.utf8
            offsets.append(data.count)
        }
        func u32(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(rows.count) + offsets.flatMap(u32) + data)))
        #expect(!lexicon.mostFrequent(count: 40, startingWith: "מ").contains(target))
        return Corrector(
            source: lexicon, corpusContext: corpus, hebrewPredictionMode: mode,
            hebrewDomainLexicon: includeDomain && mode != .mixed ? domain : nil)
    }

    @Test(arguments: [HebrewPredictionMode.modern, .sacred])
    func selectedDomainCandidatesAreNotCrowdedOutBeforeRanking(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let prefix = c.suggestions(
            for: TypedWord("מ", previous: "שלח"), context: "שלח ",
            correcting: false, applying: false, guessing: true)
        #expect(prefix.first == Suggestion("מ", .literal))
        #expect(prefix.dropFirst().contains { $0.text == target })
        #expect(prefix.count <= 3)
        #expect(c.predictions(after: "שלח", earlier: nil, context: "שלח ").contains { $0.text == target })
    }

    @Test func mixedModeKeepsItsExistingBoundedLexicalPool() throws {
        let c = try make(.mixed)
        let evidence = c.hebrewPrefixEvidence(prefix: "מ", previous: nil, earlier: nil, context: "")
        #expect(evidence.count == 40)
        #expect(!evidence.contains { $0.word == target })
    }

    @Test(arguments: [HebrewPredictionMode.modern, .sacred])
    func missingDomainLexiconStillFailsClosed(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode, includeDomain: false)
        #expect(c.hebrewPrefixEvidence(prefix: "מ", previous: nil, earlier: nil, context: "").isEmpty)
    }
}
