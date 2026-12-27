import Testing

@testable import KeyboardCore

struct HebrewTouchCorrectionTests {
    private func make(
        _ mode: HebrewPredictionMode = .modern, dictaOnly: Bool = false, joined: Double? = nil
    ) throws -> Corrector {
        func u32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        let rows = [
            "@modern\t1000\t1", "@torah\t1000\t1", "modern|גם\t100\t1\tאני\t90",
            "modern|אני\t100\t1\tרוצה\t90", "modern|ואני\t100\t1\tרוצה\t90",
            "torah|גם\t100\t1\tאני\t90",
        ].sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
        var offsets = [0]
        var bytes: [UInt8] = []
        for row in rows {
            bytes += row.utf8
            offsets.append(bytes.count)
        }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(rows.count) + offsets.flatMap(u32) + bytes)))
        let rare = Array("אהי".utf8)
        let header = Array("HEV1".utf8) + [1, 1, 0, rare.count + 2].flatMap(u32)
        let validity = try #require(HebrewValidityIndex(bytes: Bytes(header + [0, UInt8(rare.count)] + rare)))
        var counts: [(word: String, count: Double)] = [("אני", 500_000), ("רוצה", 300_000), ("גם", 200_000)]
        if !dictaOnly { counts.append(("אהי", 1)) }
        counts.append(("ואני", 100_000))
        counts += [("מחשבים", 50_000), ("זנטורה", 2_000), ("טלמורי", 500), ("טלמורו", 500)]
        if let joined { counts.append(("אנירוצה", joined)) }
        let words = Lexicon(counts: counts)
        let corrector = Corrector(
            source: words, corpusContext: corpus, hebrewValidity: dictaOnly ? validity : nil,
            hebrewPredictionMode: mode,
            hebrewDomainLexicon: mode == .mixed ? nil : words)
        var layout = LayoutContext(device: .phone, layer: .letters)
        layout.letters = .hebrew
        layout.languages = [.hebrew]
        corrector.grid = KeyboardGeometry(layout, screen: Size(width: 402, height: 874), style: .ios27).grid
        return corrector
    }

    private func typed(
        _ text: String, toward target: String, after previous: String, on grid: KeyGrid, offset: Double = 0.47
    ) throws
        -> TypedWord
    {
        let taps = try zip(text, target).map { letter, intended in
            let key = String(letter)
            guard let start = grid.frame(of: key) else { return Tap(x: 0, y: 0, key: key) }
            let end = try #require(grid.frame(of: String(intended)))
            return Tap(
                x: start.midX + offset * (end.midX - start.midX), y: start.midY + offset * (end.midY - start.midY),
                key: key)
        }
        return TypedWord(text, taps: taps, previous: previous)
    }

    @Test func modernCorrectsAnAdjacentTapFromItsOwnLexicon() throws {
        let c = try make()
        let slip = try typed("רטצה", toward: "רוצה", after: "אני", on: c.grid)
        #expect(c.correction(for: slip, context: "אני ") == "רוצה")
        let other = Corrector(
            source: c.source, corpusContext: c.corpusContext, hebrewPredictionMode: .modern,
            hebrewDomainLexicon: Lexicon(counts: [(word: "אני", count: 1.0)]))
        other.grid = c.grid
        #expect(other.correction(for: slip, context: "אני ") == nil)
    }

    @Test func rareValidSlipNeedsBothTheTapAndTheContext() throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            for dictaOnly in [false, true] {
                let c = try make(mode, dictaOnly: dictaOnly)
                let slip = try typed("אהי", toward: "אני", after: "גם", on: c.grid)
                #expect(c.correction(for: slip, context: "גם ") == "אני")
                let centered = try typed("אהי", toward: "אהי", after: "גם", on: c.grid)
                #expect(c.correction(for: centered, context: "גם ") == nil)
                let unrelated = try typed("אהי", toward: "אני", after: "אני", on: c.grid)
                #expect(c.correction(for: unrelated, context: "אני ") == nil)
                #expect(c.correction(for: TypedWord("אהי", previous: "גם"), context: "גם ") == nil)
            }
        }
    }

    @Test func spaceSplitsStrongPairsIncludingAnAttachedPrefixOrRepeatedKey() throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            for (text, expected) in [("אנירוצה", "אני רוצה"), ("ואנירוצה", "ואני רוצה"), ("אניירוצה", "אני רוצה")] {
                let c = try make(mode)
                var engine = TypingEngine()
                engine.settings.languages = [.hebrew]
                engine.settings.hebrewPredictionMode = mode
                engine.settings.autoCorrection = true
                engine.corrector = c
                let doc = TestDocument("גם ")
                engine.documentChanged(doc)
                let word = try typed(text, toward: text, after: "גם", on: c.grid)
                for tap in word.taps { engine.perform(.character(tap.key), in: doc, tap: tap) }
                engine.perform(.space, in: doc)
                #expect(doc.text == "גם " + expected + " ")
            }
            let rare = try make(mode, joined: 1)
            let pair = TypedWord("אנירוצה", previous: "גם")
            #expect(rare.correction(for: pair, context: "גם ") == "אני רוצה")
            #expect(rare.correction(for: TypedWord("אנירוצה", previous: "אני"), context: "אני ") == nil)
        }
    }

    @Test func realWordsPrefixesNamesAndPersonalChoicesBlockSplits() throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            let real = try make(mode, joined: 100_000)
            let pair = TypedWord("אנירוצה", previous: "גם")
            #expect(real.correction(for: pair, context: "גם ") == nil)
            #expect(real.correction(for: TypedWord("ואנירוצה", previous: "גם"), context: "גם ") == nil)
            let c = try make(mode)
            c.setNames([pair.text])
            #expect(c.correction(for: pair, context: "גם ") == nil)
            c.setNames([])
            c.changeMemory { $0.keep(pair.text) }
            #expect(c.correction(for: pair, context: "גם ") == nil)
            let taught = try make(mode)
            taught.record(pair.text, after: "גם")
            #expect(taught.correction(for: pair, context: "גם ") == "אני רוצה")
            taught.record(pair.text, after: "גם")
            #expect(taught.correction(for: pair, context: "גם ") == nil)
            #expect(c.correction(for: TypedWord("אני״רוצה", previous: "גם"), context: "גם ") == nil)
        }
    }

    @Test func attestedFirstNeighborCanWinOnAnAmbiguousTap() throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            let c = try make(mode)
            c.hebrewSystemCandidates = HebrewSystemCandidates(prefix: "אהי", completions: [], guesses: ["אני"])
            let slip = try typed("אהי", toward: "אני", after: "גם", on: c.grid, offset: 0.33)
            let bar = c.suggestions(for: slip, context: "גם ", correcting: true, guessing: true)
            #expect(bar.dropFirst().first?.text == "אני")
            #expect(c.correction(for: slip, context: "גם ") == "אני")
            let unknown = try typed("רטצה", toward: "רוצה", after: "אני", on: c.grid)
            #expect(c.correction(for: unknown, context: "אני ") == "רוצה")
        }
    }

    @Test func centeredUnknownProductAndMisspelledContactStay() throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            let c = try make(mode)
            let product = try typed("פלוזנט", toward: "פלוזנט", after: "אני", on: c.grid)
            #expect(c.correction(for: product, context: "אני ") == nil)
            let supported = try typed("רטצה", toward: "רטצה", after: "אני", on: c.grid)
            #expect(c.correction(for: supported, context: "אני ") == "רוצה")
            let unsupported = try typed("רטצה", toward: "רטצה", after: "גם", on: c.grid)
            #expect(c.correction(for: unsupported, context: "גם ") == nil)
            c.setNames(["רטצא"])
            let slip = try typed("רטצה", toward: "רוצה", after: "אני", on: c.grid)
            #expect(c.correction(for: slip, context: "אני ") == nil)
        }
    }

    @Test(arguments: ["מחשיבם", "מחשבם", "מחשקבים", "מחשבעם", "מחשבין", "מחשבימ"])
    func oneClearEditCanRecoverCenteredKeys(_ spelling: String) throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            let c = try make(mode)
            let word = try typed(spelling, toward: spelling, after: "גם", on: c.grid)
            #expect(c.correction(for: word, context: "גם ") == "מחשבים", "\(mode)")
        }
    }

    @Test func listedProductCanWinButUnknownAmbiguousAndNearbyNamesStay() throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            let c = try make(mode)
            func correction(_ text: String) throws -> String? {
                let word = try typed(text, toward: text, after: "גם", on: c.grid)
                return c.correction(for: word, context: "גם ")
            }
            #expect(try correction("זנטרוה") == "זנטורה")
            #expect(c.correction(for: TypedWord("זנטרוה", previous: "גם"), context: "גם ") == "זנטורה")
            #expect(try correction("לומטריקס") == nil)
            #expect(try correction("טלמור") == nil)
            let other = Corrector(
                source: c.source, corpusContext: c.corpusContext, hebrewPredictionMode: .modern,
                hebrewDomainLexicon: Lexicon(counts: [(word: "אני", count: 1.0)]))
            other.grid = c.grid
            let typo = try typed("זנטרוה", toward: "זנטרוה", after: "גם", on: c.grid)
            #expect(other.correction(for: typo, context: "גם ") == nil)
            for name in ["זנטרוה", "זנטרוי", "זנטרו", "זנטרוהי", "זנטורה"] {
                c.setNames([name])
                #expect(try correction("זנטרוה") == nil)
            }
        }
    }

    @Test func centeredJoinsUsePairOddsAndStrongInternalContinuations() throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            let c = try make(mode)
            for (spelling, expected) in [("רוצהמחשבים", "רוצה מחשבים"), ("גםאנירוצה", "גם אני רוצה")] {
                let word = try typed(spelling, toward: spelling, after: "אני", on: c.grid)
                #expect(c.correction(for: word, context: "אני ") == expected)
            }
        }
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func oneObservationDoesNotTeachASlipButUndoDoes(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let slip = try typed("מחשיבם", toward: "מחשיבם", after: "גם", on: c.grid)
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = mode
        engine.corrector = c
        engine.settings.autoCorrection = false
        let doc = TestDocument("גם ")
        engine.documentChanged(doc)
        for tap in slip.taps { engine.perform(.character(tap.key), in: doc, tap: tap) }
        engine.perform(.space, in: doc)
        #expect(c.memory.count(of: slip.text) == 1)
        #expect(!c.memory.isKept(slip.text))
        engine.settings.autoCorrection = true
        engine.type("גם ", in: doc)
        for tap in slip.taps { engine.perform(.character(tap.key), in: doc, tap: tap) }
        engine.perform(.space, in: doc)
        try #require(doc.text == "גם מחשיבם גם מחשבים ")
        engine.perform(.delete, in: doc)
        engine.accept(try #require(engine.suggestions.first { $0.kind == .revert }), in: doc)
        #expect(doc.text == "גם מחשיבם גם מחשיבם ")
        #expect(c.memory.isKept(slip.text))
        #expect(c.memory.count(of: "מחשבים") == 0)
        #expect(c.memory.count(of: slip.text) == 2)
        c.changeMemory { $0.forgetUsage(of: slip.text) }
        #expect(c.correction(for: slip, context: "גם ") == nil)
    }

    @Test func aSingleCountDoesNotBlockTouchEvidence() throws {
        for mode in [HebrewPredictionMode.modern, .mixed] {
            let seen = try make(mode)
            let touch = try typed("רטצה", toward: "רוצה", after: "אני", on: seen.grid)
            seen.record(touch.text, after: "אני")
            #expect(seen.correction(for: touch, context: "אני ") == "רוצה")
            seen.record(touch.text, after: "אני")
            #expect(seen.correction(for: touch, context: "אני ") == nil)
        }
    }

    @Test func keptLearnedAndNamedWordsStayAndReplacementsWin() throws {
        let c = try make()
        let slip = try typed("אהי", toward: "אני", after: "גם", on: c.grid)
        c.setNames(["אהי"])
        #expect(c.correction(for: slip, context: "גם ") == nil)
        c.setNames([])
        c.changeMemory { $0.keep("אהי") }
        #expect(c.correction(for: slip, context: "גם ") == nil)
        c.setReplacements([("אהי", "אחרי הצהריים")])
        #expect(c.correction(for: slip, context: "גם ") == "אחרי הצהריים")
        let taught = try make()
        for _ in 0..<2 { taught.record("אהי", after: "גם") }
        #expect(taught.correction(for: slip, context: "גם ") == nil)
    }

    @Test func sacredAndAbbreviationsKeepTheirSpelling() throws {
        let sacred = try make(.sacred)
        let rare = try typed("אהי", toward: "אני", after: "גם", on: sacred.grid)
        let slip = try typed("רטצה", toward: "רוצה", after: "אני", on: sacred.grid)
        #expect(sacred.correction(for: rare, context: "גם ") == nil)
        #expect(sacred.correction(for: slip, context: "אני ") == nil)
        let c = try make()
        for quote in ["׳", "״"] {
            let word = try typed("אה\(quote)י", toward: "אנ\(quote)י", after: "גם", on: c.grid)
            #expect(c.correction(for: word, context: "גם ") == nil)
        }
    }

    @Test func spaceAndRevertRespectPrivacyAndTheNextAttempt() throws {
        for restricted in [true, false] {
            let c = try make()
            var engine = TypingEngine(traits: InputTraits(isPrivate: restricted))
            engine.settings.languages = [.hebrew]
            engine.settings.hebrewPredictionMode = .modern
            engine.settings.autoCorrection = true
            engine.corrector = c
            let doc = TestDocument("גם ")
            engine.documentChanged(doc)
            let word = try typed("אהי", toward: "אני", after: "גם", on: c.grid)
            for tap in word.taps { engine.perform(.character(tap.key), in: doc, tap: tap) }
            engine.perform(.space, in: doc)
            if restricted {
                #expect(doc.text == "גם אהי ")
                continue
            }
            try #require(doc.text == "גם אני ")
            engine.perform(.delete, in: doc)
            let undo = try #require(engine.suggestions.first { $0.kind == .revert })
            engine.accept(undo, in: doc)
            #expect(doc.text == "גם אהי ")
            #expect(c.memory.isKept("אהי"))
            engine.type("גם ", in: doc)
            for tap in word.taps { engine.perform(.character(tap.key), in: doc, tap: tap) }
            engine.perform(.space, in: doc)
            #expect(doc.text == "גם אהי גם אהי ")
        }
    }
}
