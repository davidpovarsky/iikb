import Testing

@testable import KeyboardCore

struct HebrewTouchCorrectionTests {
    private func make(
        _ mode: HebrewPredictionMode = .modern, dictaOnly: Bool = false, joined: Double? = nil,
        extra: [(word: String, count: Double)] = [], links: [String]? = nil
    ) throws -> Corrector {
        func u32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        let rows =
            (links ?? [
                "@modern\t1000\t1", "@torah\t1000\t1", "modern|גם\t100\t1\tאני\t90",
                "modern|אני\t100\t1\tרוצה\t90", "modern|ואני\t100\t1\tרוצה\t90",
                "torah|גם\t100\t1\tאני\t90",
            ]).sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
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
        let words = Lexicon(counts: counts + extra)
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

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func anAttachedPrefixVetoesTheSplitButAllowsAStemSlip(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode, extra: [("מז", 500), ("גטרה", 500), ("זגטרה", 500), ("מזגורה", 50_000)])
        let slip = try typed("מזגטרה", toward: "מזגורה", after: "גם", on: c.grid)
        #expect(c.correction(for: slip, context: "גם ") == "מזגורה")
        let extra = try typed("זנטורהב", toward: "זנטורהב", after: "גם", on: c.grid)
        #expect(c.correction(for: extra, context: "גם ") == "זנטורה")
        #expect(c.correction(for: TypedWord("זנטורהי"), context: "גם ") == nil)
        c.setNames(["מזגטרה"])
        #expect(c.correction(for: slip, context: "גם ") == nil)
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
            #expect(rare.correction(for: pair, context: "גם ") == nil)
            let centered = try typed(pair.text, toward: pair.text, after: "גם", on: rare.grid)
            #expect(rare.correction(for: centered, context: "גם ") == nil)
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
            let slip = try typed("אהי", toward: "אני", after: "גם", on: c.grid, offset: 0.33)
            let bar = c.suggestions(for: slip, context: "גם ", correcting: true, guessing: true)
            #expect(bar.dropFirst().first == Suggestion("אני", .correction))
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

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func inflectionsAndRepeatedPrefixesSurviveContext(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode, extra: [("תוכניות", 500), ("בית", 500), ("לכת", 500), ("כתוב", 500)])
        for (input, stem) in [("תוכניותי", "תוכניות"), ("בבית", "בית"), ("ללכת", "לכת"), ("אכתוב", "כתוב")] {
            for _ in 0..<2 { c.record(stem, after: "גם") }
            let word = try typed(input, toward: input, after: "גם", on: c.grid)
            #expect(c.correction(for: word, context: "גם ") == nil)
            #expect(c.correction(for: TypedWord(input, previous: "גם"), context: "גם ") == nil)
        }
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func compoundsNeedSupportAndTriplesNeedBothLinks(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode, extra: [("מיכאל", 120), ("ישראל", 2_000)])
        let compound = try typed("מיכאלישראל", toward: "מיכאלישראל", after: "", on: c.grid)
        #expect(c.correction(for: compound, context: "") == nil)
        let competing = try make(mode, extra: [("מיכאל", 120), ("ישראל", 2_000), ("מיכלישראל", 800)])
        #expect(competing.correction(for: compound, context: "") == nil)
        for _ in 0..<2 { c.record("ישראל", after: "מיכאל") }
        #expect(c.correction(for: compound, context: "") == "מיכאל ישראל")
        let links = ["modern|גם\t100\t1\tאני\t90", "modern|אני\t100\t1\tרוצה\t90"]
        for link in links {
            let partial = try make(mode, links: ["@modern\t1000\t1", link])
            let triple = try typed("גםאנירוצה", toward: "גםאנירוצה", after: "", on: c.grid)
            #expect(partial.correction(for: triple, context: "") == nil)
            #expect(partial.correction(for: TypedWord("אנירוצה"), context: "") == "אני רוצה")
        }
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func quotedRepairsAndNumberBoundaries(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode, extra: [("צה״ל", 300), ("צ׳אט", 300), ("מחשבי", 50_000), ("מ", 20_000), ("דקות", 500)])
        for (text, expected) in [("צה״לל", "צה״ל"), ("צ׳אטט", "צ׳אט")] {
            #expect(c.correction(for: TypedWord(text), context: "") == expected)
        }
        #expect(c.correction(for: TypedWord("1מחשבימ"), context: "") == nil)
        let run = try typed("1מחשבימ", toward: "1מחשבימ", after: "", on: c.grid)
        #expect(c.correction(for: run, context: "") == nil)
        #expect(c.correction(for: TypedWord("1אנירוצה"), context: "") == nil)
        #expect(c.correction(for: TypedWord("10דקות"), context: "") == "10 דקות")
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func unknownContextDoesNotMeanSentenceStart(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode, links: ["@modern\t1000\t1", "modern|<s>\t100\t1\tרוצה\t90"])
        let word = TypedWord("רטצה")
        #expect(c.correction(for: word, context: nil) == nil)
        #expect(c.correction(for: word, context: "") == "רוצה")
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func contactReadingsVetoEditsWithoutPromotingDictionaryNames(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode, extra: [("אהבה", 200), ("אהדה", 1)])
        let prefix = TypedWord("אה")
        let before = c.completions(for: prefix, context: "")
        for name in ["זנטְרוה", "זנטר׳וה", "זנטר״וה", "זנטר'וה"] {
            c.setNames([name, "אהדה"])
            let copy = c.snapshot()
            #expect(copy.correction(for: TypedWord("זנטרוה")) == nil)
            #expect(copy.completions(for: prefix, context: "") == before)
        }
        c.setNames([])
        #expect(c.correction(for: TypedWord("זנטרוה")) == "זנטורה")
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func onlySpaceDecisionsAreLabeledCorrections(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        for _ in 0..<2 { c.record("מחשבימ", after: "גם") }
        for (input, offer) in [("רוצהה", "רוצה"), ("מחשבימ", "מחשבים")] {
            let word = try typed(input, toward: input, after: "גם", on: c.grid)
            let bar = c.suggestions(for: word, context: "גם ", correcting: true, guessing: true)
            #expect(bar.contains(Suggestion(offer, .candidate)))
            #expect(!bar.contains { $0.kind == .correction })
            #expect(c.correction(for: word, context: "גם ") == nil)
        }
    }

    private func keyboard(_ c: Corrector, in doc: TestDocument) -> TypingEngine {
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = c.hebrewPredictionMode
        engine.settings.autoCorrection = true
        engine.corrector = c
        engine.documentChanged(doc)
        return engine
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func automaticResultsDoNotTeachContinuations(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let centered = try typed("רטצה", toward: "רטצה", after: "גם", on: c.grid)
        let slip = try typed("רטצה", toward: "רוצה", after: "גם", on: c.grid)
        #expect(c.correction(for: centered, context: "גם ") == nil)
        for _ in 0..<2 {
            let doc = TestDocument("גם ")
            var engine = keyboard(c, in: doc)
            for tap in slip.taps { engine.perform(.character(tap.key), in: doc, tap: tap) }
            engine.perform(.space, in: doc)
            #expect(doc.text == "גם רוצה ")
            engine.endSession()
        }
        #expect(c.memory.touches.taps(for: "ו", on: c.grid) == 0)
        #expect(c.memory.count(of: "רוצה") == 2)
        #expect(c.memory.count(of: "רוצה", after: "גם").count == 0)
        #expect(c.correction(for: centered, context: "גם ") == nil)
        for _ in 0..<2 {
            let doc = TestDocument("גם ")
            var engine = keyboard(c, in: doc)
            engine.type("רוצה ", in: doc)
        }
        #expect(c.correction(for: centered, context: "גם ") == "רוצה")
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func commonCompletionIsOnlyAnObservation(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let doc = TestDocument("גם ")
        var engine = keyboard(c, in: doc)
        engine.type("אנ", in: doc)
        let choice = try #require(engine.suggestions.first { $0.text == "אני" })
        let kept = c.memory.kept
        engine.accept(choice, in: doc)
        #expect(doc.text == "גם אני ")
        #expect(c.memory.kept == kept)
        #expect(c.memory.count(of: "אני") == 1)
        #expect(!c.hebrewCompletions("אנ").contains("אני"))
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func deliberateCandidateProtectsSpellingUntilUndo(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let doc = TestDocument("גם ")
        var engine = keyboard(c, in: doc)
        engine.type("אה", in: doc)
        let choice = try #require(engine.suggestions.first { $0.text == "אהי" && $0.kind == .candidate })
        engine.accept(choice, in: doc)
        let slip = try typed("אהי", toward: "אני", after: "גם", on: c.grid)
        #expect(c.memory.isKept("אהי"))
        #expect(c.correction(for: slip, context: "גם ") == nil)
        #expect(c.hebrewCompletions("אה").contains("אהי"))
        engine.perform(.undo, in: doc)
        #expect(!c.memory.isKept("אהי"))
        #expect(c.correction(for: slip, context: "גם ") == "אני")
        #expect(!c.hebrewCompletions("אה").contains("אהי"))
        engine.perform(.redo, in: doc)
        #expect(c.hebrewCompletions("אה").contains("אהי"))
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func revertingASplitLearnsTheRestoredContext(_ mode: HebrewPredictionMode) throws {
        for input in ["אנירוצה", "אניירוצה", "גםאנירוצה"] {
            let c = try make(mode)
            let doc = ClippedDocument("לפני כן גם ", window: 6)
            var engine = keyboard(c, in: doc)
            engine.type(input + " ", in: doc)
            try #require(doc.text.hasSuffix("אני רוצה "))
            engine.perform(.delete, in: doc)
            engine.accept(try #require(engine.suggestions.first { $0.kind == .revert }), in: doc)
            #expect(doc.text == "לפני כן גם " + input + " ")
            let history = c.memory.hebrewHistory(mode)
            #expect(history.count(of: input, after: "גם").count == 1)
            #expect(history.count(of: input, after: "אני").count == 0)
        }
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func deleteOffersOnlyRevertWithPredictionsOff(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let doc = TestDocument()
        var engine = keyboard(c, in: doc)
        engine.settings.predictiveText = false
        engine.type("אנירוצה ", in: doc)
        #expect(doc.text == "אני רוצה ")
        #expect(!engine.showsSuggestions)
        engine.defersSuggestions = true
        engine.perform(.delete, in: doc)
        var job = try #require(engine.suggestionJob())
        job.run()
        engine.finish(job)
        #expect(engine.showsSuggestions)
        #expect(engine.suggestions == [Suggestion("אנירוצה", .revert)])
        if let revert = engine.suggestions.first {
            engine.defersSuggestions = false
            engine.accept(revert, in: doc)
            #expect(doc.text == "אנירוצה ")
            #expect(!engine.showsSuggestions)
        }
        let other = TestDocument()
        var ordinary = keyboard(try make(mode), in: other)
        ordinary.settings.predictiveText = false
        ordinary.type("אנירוצה ", in: other)
        ordinary.perform(.undo, in: other)
        #expect(other.text.isEmpty)
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func plainContinuationsUseOnlyTheSavedRow(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let letters = Array("אבגדהוזחטיכלמנסעפצקרשת")
        let words = (0..<49).map { "זג" + String([letters[$0 / 22], letters[$0 % 22]]) }
        for word in words.prefix(48) { c.record(word, after: "גם") }
        let plain = c.rankingHistory
        #expect(plain.readings == HebrewReadings())
        #expect(plain.hebrewContinuations(after: "גם").count == 48)
        let last = try #require(words.last)
        for _ in 0..<2 { c.record(last, after: "גם") }
        let broad = c.rankingHistory
        #expect(broad.hebrewContinuations(after: "גם").count == 48)
        #expect(broad.hebrewContinuations(after: "גם")[last] == 2)
        #expect(broad.count(of: last, after: "גם").total == 50)
        for _ in 0..<2 { c.forget(last, after: "גם") }
        #expect(c.rankingHistory == plain)
        c.record("צ'אט", after: "גם")
        #expect(c.rankingHistory.count(of: "צ׳אט", after: "גם").count == 1)
        c.forget("צ'אט", after: "גם")
        #expect(c.rankingHistory == plain)
    }

    @Test(arguments: [HebrewPredictionMode.modern, .mixed])
    func prefixSourcesAreBoundedAndStayCurrent(_ mode: HebrewPredictionMode) throws {
        let c = try make(mode)
        let letters = Array("אבגדהוזחטיכלמנסעפצקרשת")
        let suffixes = (0..<120).map { String([letters[$0 / 22], letters[$0 % 22]]) }
        c.setNames(suffixes.map { "זגנ" + $0 })
        for suffix in suffixes {
            for _ in 0..<2 { c.record("זגפ" + suffix, after: "צ'אט") }
        }
        func proposals(_ corrector: Corrector, _ prefix: String) -> [HebrewFusionEvidence] {
            corrector.hebrewPrefixEvidence(prefix: prefix, previous: nil, earlier: nil, context: "")
        }
        let copy = c.snapshot()
        let contextual = copy.hebrewPrefixEvidence(prefix: "", previous: "צ׳אט", earlier: nil, context: "צ׳אט ")
        #expect(contextual.filter { $0.sources[.personal] != nil }.count <= 48)
        let broad = proposals(copy, "זג")
        for source in [HebrewFusionSource.personal, .name] {
            let matches = broad.filter { $0.sources[source] != nil }
            #expect(!matches.isEmpty)
            #expect(matches.count <= 48)
        }
        let end = try #require(suffixes.last)
        let narrow = "זגפ" + end.prefix(1)
        let word = "זגפ" + end
        #expect(proposals(copy, narrow).contains { $0.word == word })
        c.forget(word, after: "צ'אט")
        #expect(!proposals(c, narrow).contains { $0.word == word })
        #expect(proposals(copy, narrow).contains { $0.word == word })
        c.changeMemory { $0.keep(word) }
        #expect(proposals(c, narrow).contains { $0.word == word })
        c.changeMemory { $0.forgetUsage(of: word) }
        #expect(!proposals(c, narrow).contains { $0.word == word })
        #expect(c.rankingHistory.followingCounts(after: "צ׳אט")[word] == nil)
    }
}
