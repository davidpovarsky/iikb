import Testing

@testable import KeyboardCore

struct RealThumbTests {
    private struct Typist {
        var engine = TypingEngine(traits: InputTraits(autocapitalization: .none))
        let document = TestDocument()
        let grid: KeyGrid

        init(width: Double = 402) {
            grid = phoneGrid(.english, .qwerty, width: width)
            engine.corrector = Corrector(source: SessionReplay.lexicon, network: SessionReplay.network)
            engine.defersSuggestions = true
            engine.use(grid)
            engine.documentChanged(document)
        }

        mutating func type(_ text: String, lowAt: Int? = nil) {
            for (index, character) in text.enumerated() {
                let frame = grid.frame(of: String(character))!
                tap(x: frame.midX, y: frame.midY + (index == lowAt ? 0.15 * frame.height : 0))
            }
        }

        mutating func tap(x: Double, y: Double) {
            let index = engine.key(atX: x, y: y, in: grid)!
            let key = grid.rows[index.row][index.key].key
            engine.handle(.type(key, Tap(x: x, y: y, key: key.label!)), in: document)
        }

        mutating func rank() throws {
            var job = try #require(engine.suggestionJob())
            job.run()
            engine.finish(job)
        }
    }

    @Test(arguments: [393.0, 402.0])
    func aLowTapOnIChangesTheCorrectionFromWorriedToWorked(width: Double) throws {
        for (low, expected) in [(false, "worried"), (true, "worked")] {
            var typist = Typist(width: width)
            typist.type("we ")
            typist.type("woried", lowAt: low ? 3 : nil)
            #expect(typist.document.text == "we woried")
            try typist.rank()
            #expect(typist.engine.suggestions.contains(Suggestion(expected, .correction)))
            typist.type(" ")
            #expect(typist.document.text == "we \(expected) ")
        }
    }

    @Test(arguments: [
        ("enouyh", 4, "enough"), ("difrerent", 3, "different"), ("prohlem", 3, "problem"),
        ("mornijg", 5, "morning"), ("versioj", 6, "version"),
    ])
    func aLowTapOnTheRowAboveIsCorrectedOnSpace(typed: String, index: Int, expected: String) {
        var typist = Typist()
        typist.type(typed, lowAt: index)
        #expect(typist.document.text == typed)
        typist.type(" ")
        #expect(typist.document.text == expected + " ")
    }

    @Test(arguments: [
        ("thjnk about workjng on everythjnf today", "think about working on everything today"),
        ("we have lkts", "we have lots"), ("all day lkng", "all day long"), ("go back hkme", "go back home"),
        ("we have lakts", "we have lakts"), ("ask mray", "ask Mary"),
    ])
    func centeredSlipsAreReadInContextBeforeTheBarCatchesUp(typed: String, expected: String) {
        var typist = Typist()
        typist.type(typed + " ")
        #expect(typist.document.text == expected + " ")
    }

    @Test(arguments: [("suxjss", "sucks"), ("mornjnf", "morning")])
    func aNearMissChangesOnlyWhenPicked(typed: String, expected: String) throws {
        for pick in [false, true] {
            var typist = Typist()
            typist.type(typed)
            try typist.rank()
            let candidate = try #require(typist.engine.suggestions.first { $0.text == expected })
            #expect(candidate.kind == .candidate)
            if pick {
                typist.engine.accept(candidate, in: typist.document)
            } else {
                typist.type(" ")
            }
            #expect(typist.document.text == (pick ? expected : typed) + " ")
        }
    }

    @Test(arguments: [("t", "h", 4.0), ("w", "h", 4.0), ("s", "h", 4.0), ("q", "u", 1.0)])
    func aBorderTapFollowsTheFirstThumbBeforeRanking(first: String, second: String, inset: Double) throws {
        var typist = Typist()
        let cell = typist.grid.cell(of: typist.grid.frame(of: second)!)
        let x = cell.x - inset
        let before = try #require(typist.engine.key(atX: x, y: cell.midY, in: typist.grid))
        #expect(typist.grid.rows[before.row][before.key].key.label != second)
        typist.type(first)
        #expect(typist.engine.suggestionsAreStale)
        typist.tap(x: x, y: cell.midY)
        #expect(typist.document.text == first + second)
    }

    @Test func anOldCompletionCannotCutOffLettersTypedWhileTheBarCatchesUp() throws {
        var typist = Typist()
        typist.type("ever")
        try typist.rank()
        let every = try #require(typist.engine.suggestions.first { $0.text == "every" })
        typist.type("yt")
        typist.engine.accept(every, in: typist.document)
        #expect(typist.document.text == "everyt")
        try typist.rank()
        let fresh = try #require(typist.engine.suggestions.first { $0.text == "everything" })
        typist.engine.accept(fresh, in: typist.document)
        #expect(typist.document.text == "everything ")
    }

    @Test func lateSuggestionsStayVisibleButCannotReplaceTheNextWord() throws {
        var typist = Typist()
        typist.type("ever")
        try typist.rank()
        let shown = typist.engine.suggestions
        let old = try #require(shown.first { $0.kind == .candidate })
        typist.type("y")
        var job = try #require(typist.engine.suggestionJob())
        typist.type("thing wor")
        job.run()
        typist.engine.finish(job)
        #expect(typist.engine.suggestions == shown)
        typist.engine.accept(old, in: typist.document)
        #expect(typist.document.text == "everything wor")
        try typist.rank()
        let fresh = try #require(typist.engine.suggestions.first { $0.text == "works" })
        typist.engine.accept(fresh, in: typist.document)
        #expect(typist.document.text == "everything works ")
    }
}
