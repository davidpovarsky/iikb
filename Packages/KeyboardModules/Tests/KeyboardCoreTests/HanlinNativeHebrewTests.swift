import Testing

@testable import KeyboardCore

struct HanlinNativeHebrewTests {
    private let native = [
        HebrewNativeCandidate(text: "מקלדת", score: 100, flags: 1),
        HebrewNativeCandidate(text: "מקלדתת", score: 90, flags: 1),
        HebrewNativeCandidate(text: "מקלדת טובה", score: 80, flags: 1),
    ]

    @Test func oneEditIncludesAdjacentTranspositionAndFinalForms() {
        #expect(HebrewNativeFusion.singleEdit("מקלדתת", "מקלדת"))
        #expect(HebrewNativeFusion.singleEdit("מקלד", "מקלדת"))
        #expect(HebrewNativeFusion.singleEdit("מלקדת", "מקלדת"))
        #expect(HebrewNativeFusion.singleEdit("שלומ", "שלום"))
        #expect(!HebrewNativeFusion.singleEdit("שלום", "שלום"))
        #expect(!HebrewNativeFusion.singleEdit("שלום", "שלום לך"))
        #expect(!HebrewNativeFusion.singleEdit("אבא", "אמאא"))
    }

    @Test func preservesLiteralAndPrimaryAndAddsOnlyManualCandidate() {
        let prior = [Suggestion("מקלדתת", .literal), Suggestion("מקלקלת", .correction), Suggestion("משחק", .candidate)]
        let result = HebrewNativeFusion.merge(prior, word: "מקלדתת", native: native, isValid: { $0 == "מקלדת" })
        #expect(result == [prior[0], prior[1], Suggestion("מקלדת", .candidate)])
    }

    @Test func existingUsefulCandidateAndExplicitCorrectionAreNeverDisplaced() {
        let prior = [Suggestion("מקלדתת", .literal), Suggestion("מקלדת", .candidate), Suggestion("מקלדתה", .candidate)]
        #expect(!HebrewNativeFusion.needsSupplement(prior, for: "מקלדתת"))
        #expect(HebrewNativeFusion.merge(prior, word: "מקלדתת", native: native, isValid: { _ in true }) == prior)
        let explicit = [prior[0], prior[1], Suggestion("משפט אחר", .correction)]
        #expect(HebrewNativeFusion.merge(explicit, word: "מקלדתת", native: native, isValid: { _ in true }) == explicit)
    }

    @Test func fallbackOnMissingOrRejectedNativeResults() {
        let prior = [Suggestion("מקלדתת", .literal), Suggestion("מקלקלת", .candidate)]
        #expect(HebrewNativeFusion.merge(prior, word: "מקלדתת", native: [], isValid: { _ in true }) == prior)
        #expect(HebrewNativeFusion.merge(prior, word: "מקלדתת", native: native, isValid: { _ in false }) == prior)
    }

    private struct Provider: HebrewNativeSupplement {
        let values: [HebrewNativeCandidate]
        func candidates(for word: TypedWord, grid: KeyGrid) -> [HebrewNativeCandidate] { values }
    }

    @Test func providerSurvivesSnapshotAndDoesNotChangeKnownWordsOrPredictions() throws {
        let counts: [(word: String, count: Double)] = [("מקלדת", 10.0), ("מקלדות", 9.0), ("שלום", 15.0)]
        let lexicon = Lexicon(counts: counts)
        func u32(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        let row = Array("@modern\t10000\t1".utf8)
        let index = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(1) + u32(0) + u32(row.count) + row)))
        let base = Corrector(source: lexicon, corpusContext: index)
        let c = Corrector(source: lexicon, corpusContext: index, hebrewNativeSupplement: Provider(values: native))
        #expect(c.snapshot().hebrewNativeSupplement != nil)
        let typed = TypedWord("מקלדת")
        #expect(
            c.suggestions(for: typed, correcting: true, guessing: true)
                == base.suggestions(for: typed, correcting: true, guessing: true))
        #expect(c.correction(for: typed) == nil)
        #expect(
            c.predictions(after: "שלום", earlier: nil, context: "שלום ")
                == base.predictions(after: "שלום", earlier: nil, context: "שלום "))
    }
}
