import Testing

@testable import KeyboardCore

struct OnceTypedPredictionTests {
    @Test func singleObservationsAreOptInAndStable() {
        var memory = TypingMemory()
        memory.record("zorp", after: "want")
        memory.record("blip", after: "want")
        memory.record("again", after: "want")
        memory.record("again", after: "want")
        #expect(memory.predictions(after: "want") == ["again"])
        #expect(memory.predictions(after: "want", minimumCount: 1) == ["again", "blip", "zorp"])
        memory.forget("blip", after: "want")
        #expect(memory.predictions(after: "want", minimumCount: 1) == ["again", "zorp"])
        #expect(memory.predictions(after: "other", minimumCount: 1).isEmpty)
    }

    @Test func hebrewSingleObservationsOnlyInfluenceExplicitNextWordRanking() throws {
        let row = Array("@modern\t1000\t1".utf8)
        func u32(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(1) + u32(0) + u32(row.count) + row)))
        let lex = Lexicon(counts: [
            (word: "שלום", count: 100.0), (word: "שלח", count: 50.0), (word: "הודעה", count: 20.0),
            (word: "מחר", count: 10.0),
        ])
        let c = Corrector(source: lex, corpusContext: corpus, hebrewFusionPolicy: .calibrated)
        c.record("זינגר", after: "שלח")
        let normal = c.hebrewScoring(previous: "שלח", earlier: nil, context: "שלח ")
        let next = c.hebrewScoring(previous: "שלח", earlier: nil, context: "שלח ", includeSingleObservations: true)
        #expect(!normal.candidates.contains("זינגר"))
        #expect(next.candidates.contains("זינגר"))
        #expect(next.score("זינגר") > normal.score("זינגר"))
        #expect(c.hebrewNextRanked(previous: "שלח", earlier: nil, context: "שלח ").contains("זינגר"))
        #expect(
            !c.hebrewRanked(
                prefix: "זי", previous: "שלח", earlier: nil, context: "שלח ",
                includeSingleObservations: true
            ).contains("זינגר"))
        c.forget("זינגר", after: "שלח")
        #expect(!c.hebrewNextRanked(previous: "שלח", earlier: nil, context: "שלח ").contains("זינגר"))
    }

    @Test func aSingleObservationCannotLeakIntoAnotherHebrewRegister() throws {
        let row = Array("@modern\t1000\t1".utf8)
        func u32(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(1) + u32(0) + u32(row.count) + row)))
        let modern = Lexicon(counts: [(word: "שלום", count: 50.0), (word: "הודעה", count: 20.0)])
        let sacred = Lexicon(counts: [(word: "תורה", count: 50.0), (word: "גמרא", count: 20.0)])
        let full = Lexicon(counts: [
            (word: "שלום", count: 50.0), (word: "הודעה", count: 20.0), (word: "תורה", count: 50.0),
            (word: "גמרא", count: 20.0),
        ])
        let a = Corrector(
            source: full, corpusContext: corpus, hebrewPredictionMode: .modern, hebrewDomainLexicon: modern)
        let b = Corrector(
            source: full, corpusContext: corpus, hebrewPredictionMode: .sacred, hebrewDomainLexicon: sacred)
        a.record("הודעה", after: "אמר")
        b.changeMemory { $0 = a.memory }
        let rank = b.hebrewNextRanked(previous: "אמר", earlier: nil, context: "אמר ")
        #expect(!rank.contains("הודעה"))
        #expect(
            !b.hebrewScoring(
                previous: "אמר", earlier: nil, context: "אמר ",
                includeSingleObservations: true
            ).candidates.contains("הודעה"))
    }
}
