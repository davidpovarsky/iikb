import Testing

@testable import KeyboardCore

struct ModernPrefixObservationTests {
    private func make(_ common: String, _ rare: String) throws -> Corrector {
        let row = Array("@modern\t1000\t1".utf8)
        func u32(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(1) + u32(0) + u32(row.count) + row)))
        let lexicon = Lexicon(counts: [(common, 10_000.0), (rare, 1.0)])
        return Corrector(
            source: lexicon, corpusContext: corpus, hebrewPredictionMode: .modern, hebrewDomainLexicon: lexicon)
    }

    @Test func aSingleContextDoesNotDisplaceStrongLexicalEvidenceButRepetitionStillCounts() throws {
        let corrector = try make("מכתב", "מסמך")
        func bar(applying: Bool = false) -> [String] {
            corrector.suggestions(
                for: TypedWord("מ", previous: "אמר"), context: "אמר ", correcting: false, applying: applying,
                guessing: false
            ).map(\.text)
        }
        func score(after previous: String?) throws -> Double {
            let evidence = corrector.hebrewFusedSuggestions(
                for: TypedWord("מ", previous: previous), context: previous.map { $0 + " " } ?? "",
                correcting: false, applying: false, guessing: false
            ).ranked
            return try #require(evidence.first { $0.word == "מסמך" }).score
        }
        #expect(bar() == ["מ", "מכתב", "מסמך"])
        corrector.record("מסמך", after: "אמר")
        #expect(bar() == ["מ", "מכתב", "מסמך"])
        #expect(bar(applying: true) == ["מ", "מסמך", "מכתב"])
        let once = try score(after: "אמר")
        let withoutContext = try score(after: nil)
        #expect(once == withoutContext)
        corrector.record("מסמך", after: "אמר")
        let repeated = try score(after: "אמר")
        let repeatedWithoutContext = try score(after: nil)
        #expect(repeated > repeatedWithoutContext)
        #expect(bar() == ["מ", "מסמך", "מכתב"])
    }

    @Test func aSpellingCandidateThatAlsoCompletesThePrefixKeepsItsCorrectionScore() throws {
        let corrector = try make("מכתב", "מכתש")
        corrector.record("מכתש", after: "אמר")
        corrector.hebrewSystemCandidates = HebrewSystemCandidates(
            prefix: "מכת", completions: ["מכתש"], guesses: ["מכתש"])
        func ranked(applying: Bool) -> [HebrewFusionEvidence] {
            corrector.hebrewFusedSuggestions(
                for: TypedWord("מכת", previous: "אמר"), context: "אמר ",
                correcting: true, applying: applying, guessing: true
            ).ranked
        }
        let manual = ranked(applying: false)
        let automatic = ranked(applying: true)
        let overlap = try #require(manual.first { $0.word == "מכתש" })
        #expect(overlap.sources[.appleCompletion] != nil)
        #expect(overlap.sources[.appleSpelling] != nil)
        #expect(manual.map(\.word) == automatic.map(\.word))
        #expect(manual.map(\.score) == automatic.map(\.score))
    }
}
