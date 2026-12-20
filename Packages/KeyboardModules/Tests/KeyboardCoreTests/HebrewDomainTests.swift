import Foundation
import Testing

@testable import KeyboardCore

struct HebrewDomainTests {
    private func corpus() throws -> CorpusContextIndex {
        let rows = [
            "@aramaic\t1000\t1", "@modern\t1000\t1", "@torah\t1000\t1",
            "modern|אמר\t100\t2\tהיום\t70\tלי\t30",
            "torah|אמר\t100\t2\tרב\t70\tרבי\t30",
            "aramaic|אמר\t100\t1\tאביי\t100",
            "modern|אני רוצה מאוד היום\t100\t1\tלבדוק\t100",
            "modern|היום\t100\t1\tלדעת\t100",
        ].sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        var offsets = [0]
        var bytes: [UInt8] = []
        for row in rows {
            bytes += row.utf8
            offsets.append(bytes.count)
        }
        func u32(_ x: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: x >> (8 * $0)) } }
        return try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(rows.count) + offsets.flatMap(u32) + bytes)))
    }

    private func make(_ mode: HebrewPredictionMode) throws -> Corrector {
        let modernCounts: [(word: String, count: Double)] = [
            ("היום", 100), ("לי", 60), ("לבדוק", 40), ("לדעת", 20), ("מקלדת", 10),
        ]
        let sacredCounts: [(word: String, count: Double)] = [
            ("רב", 100), ("רבי", 50), ("אביי", 25), ("רבא", 10), ("תורה", 10),
        ]
        let fullCounts: [(word: String, count: Double)] = [
            ("היום", 30), ("לי", 20), ("רב", 100), ("רבי", 40), ("אביי", 30), ("רבא", 10), ("מקלדת", 10), ("לבדוק", 10),
            ("לדעת", 10),
        ]
        let modern = Lexicon(counts: modernCounts)
        let sacred = Lexicon(counts: sacredCounts)
        let full = Lexicon(counts: fullCounts)
        return Corrector(
            source: full, contextCandidates: ["אמר": ["רבא"]], corpusContext: try corpus(),
            hebrewPredictionMode: mode, hebrewDomainLexicon: mode == .modern ? modern : mode == .sacred ? sacred : nil)
    }
    @Test func additionalCorpusCanAddContextWithoutLeakingAcrossModes() throws {
        let base = try make(.modern)
        let extra = try corpus()
        let c = Corrector(
            source: base.source, corpusContext: try corpus(),
            hebrewAdditionalCorpus: extra, hebrewPredictionMode: .modern, hebrewDomainLexicon: base.hebrewDomainLexicon)
        #expect(c.predictions(after: "אמר", earlier: nil, context: "אמר ").first?.text == "היום")
        #expect(!c.predictions(after: "אמר", earlier: nil, context: "אמר ").contains { $0.text == "אביי" })
        #expect(c.snapshot().hebrewAdditionalCorpus?.count == extra.count)
    }

    @Test func domainWeightsAndRanking() throws {
        let index = try corpus()
        let modern = index.hebrewDistribution(keys: ["אמר"], mode: .modern)
        #expect(modern["היום"] != nil && modern["רב"] == nil && modern["אביי"] == nil)
        let sacred = index.hebrewDistribution(keys: ["אמר"], mode: .sacred)
        #expect(sacred["היום"] == nil && sacred["רב"] != nil && sacred["אביי"] != nil)
        let a = try make(.modern)
        let b = try make(.sacred)
        let modernWords = a.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text)
        let sacredWords = b.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text)
        #expect(modernWords.first == "היום")
        #expect(!modernWords.contains("רב") && !modernWords.contains("רבא") && !modernWords.contains("אביי"))
        #expect(sacredWords.contains("רב") && !sacredWords.contains("היום"))
        #expect(a.source.isWord("רב"))
        #expect(b.source.isWord("מקלדת"))
        #expect(a.correction(for: TypedWord("רב", previous: "אמר"), context: "אמר ") == nil)
    }
    @Test func deferredModeSwitchDropsOldOffersAndKeepsHistory() throws {
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = .modern
        let modern = try make(.modern)
        for _ in 0..<12 { modern.record("מחשבון", after: "אמר") }
        engine.corrector = modern
        engine.defersSuggestions = true
        let doc = TestDocument()
        engine.documentChanged(doc)
        engine.type("אמר ", in: doc)
        var first = try #require(engine.suggestionJob())
        first.run()
        engine.finish(first)
        try #require(engine.suggestions.contains { $0.text == "מחשבון" })

        engine.suggestionsChanged()
        var delayed = try #require(engine.suggestionJob())
        #expect(engine.suggestions.contains { $0.text == "מחשבון" })
        engine.settings.hebrewPredictionMode = .sacred
        let sacred = try make(.sacred)
        sacred.changeMemory { $0 = modern.memory }
        engine.corrector = sacred
        engine.suggestionsChanged()
        #expect(engine.suggestions.isEmpty)
        delayed.run()
        engine.finish(delayed)
        #expect(engine.suggestionsAreStale && engine.suggestions.isEmpty)
        var next = try #require(engine.suggestionJob())
        next.run()
        engine.finish(next)
        #expect(engine.suggestions.contains { $0.text == "רב" })
        #expect(!engine.suggestions.contains { $0.text == "מחשבון" })

        engine.settings.hebrewPredictionMode = .modern
        let restored = try make(.modern)
        restored.changeMemory { $0 = sacred.memory }
        engine.corrector = restored
        engine.suggestionsChanged()
        #expect(engine.suggestions.isEmpty)
        var last = try #require(engine.suggestionJob())
        last.run()
        engine.finish(last)
        #expect(engine.suggestions.contains { $0.text == "מחשבון" })
    }

    @Test func scopeSurvivesMemoryCopyAndSerialization() throws {
        let a = try make(.modern)
        let b = try make(.sacred)
        for _ in 0..<12 { a.record("מחשבון", after: "אמר") }
        b.changeMemory { $0 = a.memory }
        for _ in 0..<12 { b.record("גמרא", after: "אמר") }
        #expect(b.predictions(after: "אמר", earlier: nil, context: "אמר ").first?.text == "גמרא")
        #expect(!b.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text).contains("מחשבון"))
        let decoded = try JSONDecoder().decode(TypingMemory.self, from: JSONEncoder().encode(b.memory))
        a.changeMemory { $0 = decoded }
        #expect(a.predictions(after: "אמר", earlier: nil, context: "אמר ").first?.text == "מחשבון")
        #expect(!a.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text).contains("גמרא"))
        #expect(a.snapshot().predictions(after: "אמר", earlier: nil, context: "אמר ").first?.text == "מחשבון")
    }
    @Test func modeMigrationAndRoundtrip() throws {
        let original = KeyboardSettings.initial
        #expect(original.hebrewPredictionMode == .mixed)
        var data = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        data.removeValue(forKey: "hebrewMode")
        let decoded = try JSONDecoder().decode(
            KeyboardSettings.self, from: JSONSerialization.data(withJSONObject: data))
        #expect(decoded.hebrewPredictionMode == .mixed)
        for mode in HebrewPredictionMode.allCases {
            var s = original
            s.hebrewPredictionMode = mode
            #expect(
                try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(s)).hebrewPredictionMode
                    == mode)
        }
    }
    @Test func strictModeDoesNotSilentlyFallbackToMixed() throws {
        let mixed = try make(.mixed)
        let missing = Corrector(
            source: mixed.source, contextCandidates: ["אמר": ["רבא"]], corpusContext: try corpus(),
            hebrewPredictionMode: .modern)
        #expect(missing.predictions(after: "אמר", earlier: nil, context: "אמר ").isEmpty)
    }

    @Test func usesFourWordContext() throws {
        let a = try make(.modern)
        let words = a.predictions(after: "היום", earlier: "מאוד", context: "אני רוצה מאוד היום ").map(\.text)
        #expect(words.first == "לבדוק")
    }

    @Test func appleCandidateFusionIsPrefixBoundAndManual() throws {
        let corrector = try make(.modern)
        corrector.hebrewSystemCandidates = HebrewSystemCandidates(
            prefix: "מק",
            completions: ["מקווה", "מקלדת", "מקום", "תורה", "מק", "מקווה"], guesses: [])
        let result = corrector.suggestions(
            for: TypedWord("מק", previous: "אני"),
            context: "אני ", correcting: true, applying: true, guessing: true)
        #expect(result.first == Suggestion("מק", .literal))
        #expect(result.contains { $0.text == "מקווה" || $0.text == "מקלדת" })
        #expect(!result.contains { $0.kind == .correction || $0.text == "תורה" })
        let sacred = try make(.sacred)
        sacred.hebrewSystemCandidates = HebrewSystemCandidates(prefix: "ר", completions: ["רוצה", "רואה"], guesses: [])
        #expect(
            !sacred.suggestions(
                for: TypedWord("ר", previous: "אמר"), context: "אמר ",
                correcting: true, applying: false, guessing: true
            ).contains { $0.text == "רוצה" })
    }

    @Test func publicCheckerQueryRespectsFieldPrivacyAndRegister() throws {
        for mode in HebrewPredictionMode.allCases {
            for privateField in [true, false] {
                var engine = TypingEngine(traits: InputTraits(isPrivate: privateField))
                engine.settings.languages = [.hebrew]
                engine.settings.hebrewPredictionMode = mode
                engine.corrector = try make(mode)
                engine.defersSuggestions = true
                let doc = TestDocument()
                engine.documentChanged(doc)
                engine.type("מק", in: doc)
                var job = try #require(engine.suggestionJob())
                #expect(job.hebrewSystemQuery == (privateField || mode == .sacred ? nil : "מק"))
                job.addHebrewSystemCandidates(
                    HebrewSystemCandidates(prefix: "אחר", completions: ["אחרון"], guesses: []))
                job.run()
                engine.finish(job)
                #expect(!engine.suggestions.contains { $0.text == "אחרון" })
            }
        }
    }

    @Test func strictTouchModelUsesScopedLexiconAndHistory() throws {
        let a = try make(.modern)
        let b = try make(.sacred)
        let typed = TypedWord("מ")
        #expect(a.lexicon === a.hebrewDomainLexicon)
        #expect(b.lexicon === b.hebrewDomainLexicon)
        #expect(a.isKnown(TypedWord("רב")))
        #expect(b.isKnown(TypedWord("מקלדת")))
        for _ in 0..<8 { b.record("גמרא", after: "אמר") }
        a.changeMemory { $0 = b.memory }
        #expect(a.rankingHistory.counts["גמרא"] == nil)
        #expect(a.languageModel(try #require(a.lexicon)).memory.counts["גמרא"] == nil)
        let grid = KeyGrid.standard
        a.grid = grid
        #expect(!a.ranked(typed).contains { $0.word == "גמרא" })
        a.record("מחשבון", after: "אמר")
        a.record("מחשבון", after: "אמר")
        #expect(a.rankingHistory.counts["מחשבון"] == 2)
        a.forget("מחשבון", after: "אמר")
        #expect(a.rankingHistory.counts["מחשבון"] == 1)
    }

    @Test func appleCannotPushKnownContextOutOfTheBar() throws {
        let corrector = try make(.modern)
        let typed = TypedWord("לד", previous: "היום")
        let baseline = corrector.suggestions(
            for: typed, context: "היום ", correcting: true, applying: false, guessing: true)
        corrector.hebrewSystemCandidates = HebrewSystemCandidates(
            prefix: "לד",
            completions: ["לדוד", "לדבר", "לדוגמה", "לדעת"], guesses: ["לב"])
        let fused = corrector.suggestions(
            for: typed, context: "היום ", correcting: true, applying: false, guessing: true)
        #expect(baseline.contains { $0.text == "לדעת" })
        #expect(fused.contains { $0.text == "לדעת" })
        #expect(fused.first?.kind == .literal)
        #expect(!fused.contains { $0.kind == .correction })
    }
}
