import Testing

@testable import KeyboardCore

struct HebrewUnifiedFusionTests {
    private struct Spelling: HebrewSpellingSupplement {
        let words: [String]
        func candidates(for word: String) -> [HebrewNativeCandidate] {
            words.enumerated().map { HebrewNativeCandidate(text: $0.element, score: 1000 - $0.offset, flags: 0) }
        }
    }
    private struct Native: HebrewNativeSupplement {
        let words: [String]
        func candidates(for word: TypedWord, grid: KeyGrid) -> [HebrewNativeCandidate] {
            words.enumerated().map { HebrewNativeCandidate(text: $0.element, score: 100000 - $0.offset, flags: 0) }
        }
    }
    private struct Context: HebrewContextSupplement {
        func lift(context: String, word: String) -> Double { word == "הודעה" ? 6 : 0 }
        func continuations(context: String, limit: Int) -> [String] {
            context == "שלח" ? Array(["הודעה", "תורה", "notHebrew"].prefix(limit)) : []
        }
    }

    private func make(
        _ mode: HebrewPredictionMode = .mixed, policy: HebrewFusionPolicy = .unified,
        validity: HebrewValidityIndex? = nil
    ) throws -> Corrector {
        let counts: [(word: String, count: Double)] = [
            ("מקלדת", 100), ("מקלדתו", 80), ("מקלדות", 70), ("מקלדטת", 1), ("מקלדטים", 1),
            ("מקלד", 5), ("מקלדה", 10), ("הודעה", 20), ("תורה", 20), ("שלח", 30), ("שלום", 60),
        ]
        let lex = Lexicon(counts: counts)
        let domain = Lexicon(counts: counts.filter { $0.word != "תורה" })
        let row = Array("@modern\t1000\t1".utf8)
        func u32(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(1) + u32(0) + u32(row.count) + row)))
        return Corrector(
            source: lex, corpusContext: corpus, hebrewValidity: validity,
            hebrewNativeSupplement: Native(words: ["מקלדה", "מקלדת", "תורה", "מקלדת טובה"]),
            hebrewContextSupplement: Context(), hebrewSpellingSupplement: Spelling(words: ["מקלדת", "מקלד"]),
            hebrewPredictionMode: mode, hebrewDomainLexicon: mode == .mixed ? nil : domain,
            hebrewFusionPolicy: policy)
    }

    @Test func bothNativeProvidersContributeEvenWhenPrefixSlotsAlreadyExist() throws {
        let c = try make()
        let result = c.hebrewFusedSuggestions(
            for: TypedWord("מקלדט", previous: "שלח"), context: "שלח ",
            correcting: true, applying: false, guessing: true)
        let common = try #require(result.ranked.first { $0.word == "מקלדת" })
        #expect(common.sources[.symSpell] != nil)
        #expect(common.sources[.latinIME] != nil)
        #expect(result.ranked.contains { $0.word == "מקלדה" && $0.sources[.latinIME] != nil })
        #expect(result.ranked.contains { $0.word == "מקלדטת" && $0.sources[.lexicon] != nil })
        #expect(result.ranked.filter { $0.word == "מקלדת" }.count == 1)
        #expect(result.suggestions.first == Suggestion("מקלדט", .literal))
        #expect(result.suggestions.count <= 3)
        #expect(!result.ranked.contains { $0.word == "מקלדת טובה" || $0.word == "תורה" })
    }

    @Test func dictionaryValidityProtectsCommitButDoesNotSilenceManualAlternatives() throws {
        let validity = try #require(HebrewValidityIndex(bytes: HanlinVendorLexiconTests().packed(["מקלדט"])))
        let c = try make(validity: validity)
        let typed = TypedWord("מקלדט")
        #expect(c.correction(for: typed, context: "שלח ") == nil)
        let r = c.hebrewFusedSuggestions(for: typed, context: "שלח ", correcting: true, applying: true, guessing: true)
        #expect(r.ranked.contains { $0.word == "מקלדת" && $0.sources[.symSpell] != nil })
        #expect(r.suggestions.allSatisfy { $0.kind != .correction })
    }

    @Test func explicitKenLMProposalParticipatesAndRespectsDomain() throws {
        let c = try make(.modern)
        let rows = c.hebrewPrefixEvidence(prefix: "הו", previous: "שלח", earlier: nil, context: "שלח ")
        #expect(rows.contains { $0.word == "הודעה" && $0.sources[.kenLM] != nil })
        let next = c.hebrewPrefixEvidence(prefix: "", previous: "שלח", earlier: nil, context: "שלח ")
        #expect(next.contains { $0.word == "הודעה" && $0.sources[.kenLM] != nil })
        #expect(!next.contains { $0.word == "תורה" || $0.word == "notHebrew" })
    }

    @Test func scopeAndPolicySurviveSnapshotsAndCorrectionsOff() throws {
        let c = try make(.modern)
        let typed = TypedWord("מקלדט")
        let copy = c.snapshot()
        #expect(copy.hebrewFusionPolicy == .unified)
        let result = copy.hebrewFusedSuggestions(
            for: typed, context: "שלח ", correcting: false, applying: false, guessing: true)
        #expect(result.ranked.allSatisfy { $0.sources[.symSpell] == nil && $0.sources[.latinIME] == nil })
        #expect(result.suggestions.dropFirst().allSatisfy { $0.text.hasPrefix("מקלדט") })
        #expect(try make(policy: .legacy).snapshot().hebrewFusionPolicy == .legacy)
    }

    @Test func appleCannotLeakUnscopedCompletions() throws {
        let c = try make(.modern)
        c.hebrewSystemCandidates = HebrewSystemCandidates(prefix: "תו", completions: ["תורה", "תורני"], guesses: [])
        let rows = c.hebrewPrefixEvidence(prefix: "תו", previous: nil, earlier: nil, context: "")
        #expect(rows.isEmpty)
    }

    @Test func calibratedPolicyPreservesExactPrefixAndProtectedCommit() throws {
        let c = try make(policy: .calibrated)
        let prefix = "מקל"
        let exact = c.hebrewPrefixEvidence(prefix: prefix, previous: nil, earlier: nil, context: "")
        let r = c.hebrewFusedSuggestions(
            for: TypedWord(prefix), context: "",
            correcting: true, applying: false, guessing: true)
        #expect(r.suggestions.dropFirst().map(\.text) == Array(exact.filter(\.validated).prefix(2).map(\.word)))
        #expect(c.snapshot().hebrewFusionPolicy == .calibrated)
        #expect(c.snapshot().hebrewTouchRankWeight == c.hebrewTouchRankWeight)
        #expect(c.correction(for: TypedWord("מקלדת")) == nil)
    }

    @Test func calibrationLeavesStrictRegisterRankingUnchanged() throws {
        let a = try make(.modern, policy: .unified)
        let b = try make(.modern, policy: .calibrated)
        let w = TypedWord("מקלדט", previous: "שלח")
        #expect(
            a.suggestions(for: w, context: "שלח ", correcting: true, guessing: true)
                == b.suggestions(for: w, context: "שלח ", correcting: true, guessing: true))
        #expect(a.correction(for: w, context: "שלח ") == b.correction(for: w, context: "שלח "))
    }

    @Test func productionDefaultUsesValidatedCalibration() {
        let c = Corrector(source: Lexicon(counts: [("שלום", 1.0)]))
        #expect(c.hebrewFusionPolicy == .calibrated)
        #expect(c.hebrewTouchRankWeight == 2.0)
        #expect(c.snapshot().hebrewFusionPolicy == .calibrated)
    }

    @Test func duplicateEvidenceHasStableOrderAndBestSourceRank() {
        var pool = HebrewFusionPool()
        pool.add("שלום", source: .symSpell, rank: 3)
        pool.add("שָׁלוֹם", source: .symSpell, rank: 0)
        pool.add("שלום", source: .latinIME, rank: 1)
        #expect(pool.values.count == 1)
        #expect(pool.values["שלום"]?.sources == [.symSpell: 0, .latinIME: 1])
    }
}
