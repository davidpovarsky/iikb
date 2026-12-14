import Testing

@testable import KeyboardCore

struct HebrewMorphologyContextTests {
    private func index(_ header: String, _ records: [String]) throws -> CorpusContextIndex {
        let rows = records.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        var offsets = [0]
        var payload: [UInt8] = []
        for row in rows {
            payload += row.utf8
            offsets.append(payload.count)
        }
        func u32(_ value: Int) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        return try #require(
            CorpusContextIndex(
                bytes: Bytes(
                    Array(header.utf8) + u32(rows.count) + offsets.flatMap(u32) + payload)))
    }

    private func morphology() throws -> HebrewMorphologyContext {
        try #require(
            HebrewMorphologyContext(
                forms: index("HXC1", ["בדקתי\tv1", "בדקנו\tv1", "בודק\tv2"]),
                contexts: index(
                    "HXC2",
                    [
                        "@modern\t1000\t1",
                        "modern|אני v1\t20\t1\tתוצאה\t20",
                        "modern|אתמול v1\t20\t1\tנתון\t20",
                        "modern|v1\t12\t1\tפרט\t12",
                    ])))
    }

    private func corrector(
        mode: HebrewPredictionMode = .modern, enabled: Bool = true,
        policy: HebrewFusionPolicy = .calibrated
    ) throws -> Corrector {
        let counts: [(word: String, count: Double)] = [
            ("בדקתי", 20.0), ("בדקנו", 20), ("תוצאה", 10), ("נתון", 12),
            ("פרט", 14), ("שלום", 100), ("כאן", 90), ("היום", 80),
        ]
        let source = Lexicon(counts: counts)
        return Corrector(
            source: source, corpusContext: try index("HXC2", ["@modern\t1000\t1"]),
            hebrewMorphologyContext: enabled ? try morphology() : nil,
            hebrewPredictionMode: mode, hebrewDomainLexicon: mode == .mixed ? nil : source,
            hebrewFusionPolicy: policy)
    }

    @Test func onlyLastMappedVerbSharesEvidenceAndEarlierSurfaceRemainsExact() throws {
        let m = try morphology()
        let first = m.distribution(keys: ["בדקתי", "אני בדקתי"])
        let inflection = m.distribution(keys: ["בדקנו", "אני בדקנו"])
        #expect(first == inflection)
        #expect(first["תוצאה", default: 0] > first["פרט", default: 0])
        let other = m.distribution(keys: ["בדקתי", "אתמול בדקתי"])
        #expect(other["תוצאה"] == nil)
        #expect(other["נתון", default: 0] > other["פרט", default: 0])
        #expect(m.distribution(keys: ["לאמופה"]).isEmpty)
        #expect(m.distribution(keys: ["בודק"]).isEmpty)
    }

    @Test func malformedOrAmbiguousClassesAndUnboundedContextsAbstain() throws {
        let contexts = try index("HXC2", ["@modern\t10\t1", "modern|v1\t3\t1\tשלום\t3"])
        let forms = try index("HXC1", ["בדקתי\tv1\tv2", "בדקנו\tv-1"])
        let m = try #require(HebrewMorphologyContext(forms: forms, contexts: contexts))
        #expect(m.distribution(keys: ["בדקתי"]).isEmpty)
        #expect(m.distribution(keys: ["בדקנו"]).isEmpty)
        #expect(m.distribution(keys: Array(repeating: "בדקתי", count: 5)).isEmpty)
        #expect(m.distribution(keys: [String(repeating: "א", count: 300)]).isEmpty)
        #expect(HebrewMorphologyContext(forms: contexts, contexts: forms) == nil)
    }

    @Test func coldModernNextWordUsesBackoffAndSnapshotPreservesIt() throws {
        let c = try corrector()
        let copy = c.snapshot()
        for engine in [c, copy] {
            let evidence = engine.hebrewPrefixEvidence(
                prefix: "", previous: "בדקתי", earlier: "אני", context: "אני בדקתי ",
                includeSingleObservations: true)
            #expect(evidence.contains { $0.word == "תוצאה" && $0.sources[.morphology] != nil })
            #expect(
                engine.predictions(after: "בדקתי", earlier: "אני", context: "אני בדקתי ")
                    .contains { $0.text == "תוצאה" })
        }
    }

    @Test func otherModesAndPoliciesAndUnconfiguredDefaultStayUnchanged() throws {
        for mode in HebrewPredictionMode.allCases {
            for policy in [HebrewFusionPolicy.legacy, .unified, .calibrated] {
                if mode == .modern && policy == .calibrated { continue }
                let a = try corrector(mode: mode, enabled: false, policy: policy)
                let b = try corrector(mode: mode, policy: policy)
                #expect(
                    a.predictions(after: "בדקתי", earlier: "אני", context: "אני בדקתי ")
                        == b.predictions(after: "בדקתי", earlier: "אני", context: "אני בדקתי "))
            }
        }
        let source = Lexicon(counts: [("שלום", 1.0)])
        #expect(Corrector(source: source).hebrewMorphologyContext == nil)
    }

    @Test func learnedContinuationTakesPrecedenceAndPrefixOrAutomaticEditsDoNotChange() throws {
        let a = try corrector(enabled: false)
        let b = try corrector()
        let typed = TypedWord("תו", previous: "בדקתי")
        #expect(
            a.suggestions(for: typed, context: "אני בדקתי ", correcting: true, guessing: true)
                == b.suggestions(for: typed, context: "אני בדקתי ", correcting: true, guessing: true))
        #expect(
            a.correction(for: typed, context: "אני בדקתי ")
                == b.correction(for: typed, context: "אני בדקתי "))
        for c in [a, b] { c.record("שלום", after: "בדקתי", earlier: "אני") }
        #expect(
            a.predictions(after: "בדקתי", earlier: "אני", context: "אני בדקתי ")
                == b.predictions(after: "בדקתי", earlier: "אני", context: "אני בדקתי "))
        let evidence = b.hebrewPrefixEvidence(
            prefix: "", previous: "בדקתי", earlier: "אני", context: "אני בדקתי ",
            includeSingleObservations: true)
        #expect(evidence.allSatisfy { $0.sources[.morphology] == nil })
    }

    @Test func backoffCannotIntroduceWordOutsideActiveLexicon() throws {
        let source = Lexicon(counts: [("שלום", 1.0)])
        let c = Corrector(
            source: source, corpusContext: try index("HXC2", ["@modern\t1000\t1"]),
            hebrewMorphologyContext: try morphology(), hebrewPredictionMode: .modern,
            hebrewDomainLexicon: source)
        let evidence = c.hebrewPrefixEvidence(
            prefix: "", previous: "בדקתי", earlier: "אני", context: "אני בדקתי ",
            includeSingleObservations: true)
        #expect(evidence.allSatisfy { $0.word == "שלום" })
    }
}
