import Testing

@testable import KeyboardCore

struct WordEditingTests {
    typealias Typist = SessionLogTests.Typist

    private func check(
        _ typist: Typist, _ text: String, _ words: [String], sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        #expect(typist.host.text == text, sourceLocation: sourceLocation)
        let memory = try #require(typist.engine.corrector?.memory)
        let expected = Corrector(source: testLexicon)
        expected.app = "com.example.chat"
        var previous = ""
        var earlier: String?
        for word in words {
            expected.record(word, after: previous, earlier: earlier)
            earlier = previous
            previous = Words.plain(word).lowercased()
        }
        #expect(memory.total == words.count, sourceLocation: sourceLocation)
        #expect(memory.counts == expected.memory.counts, sourceLocation: sourceLocation)
        #expect(memory.following == expected.memory.following, sourceLocation: sourceLocation)
        #expect(
            memory.apps?["com.example.chat"] ?? AppWords() == expected.memory.apps?["com.example.chat"] ?? AppWords(),
            sourceLocation: sourceLocation)
    }

    @Test(arguments: [true, false]) func replacingTheSecondWordReconsidersTheFirst(byWord: Bool) throws {
        var typist = Typist()
        typist.type("well see ")
        try check(typist, "We’ll see ", ["We’ll", "see"])
        if byWord {
            typist.engine.deleteWord(in: typist.host)
        } else {
            typist.delete(4)
        }
        typist.type("done ")
        try check(typist, "Well done ", ["Well", "done"])
        typist.delete(5)
        typist.type("see ")
        try check(typist, "We’ll see ", ["We’ll", "see"])
    }

    @Test func changingTheSpaceAfterAPickKeepsThePick() throws {
        var typist = Typist()
        typist.type("i know its")
        typist.pick(try #require(typist.engine.suggestions.first { $0.kind == .literal }).text)
        typist.delete()
        typist.engine.handle(.slide("."), in: typist.host)
        try check(typist, "I know its.", ["I", "know", "its"])
        #expect(typist.engine.corrector?.memory.apostropheLogOdds(for: "its") == -Math.log(2))
    }

    @Test func historyRestoresBothReadings() throws {
        var typist = Typist()
        typist.type("well see ")
        typist.engine.handle(.trigger(Key(.redo)), in: typist.host)
        typist.engine.handle(.trigger(Key(.undo)), in: typist.host)
        try check(typist, "Well ", ["Well"])
        typist.engine.handle(.trigger(Key(.redo)), in: typist.host)
        try check(typist, "We’ll see ", ["We’ll", "see"])
        typist.engine.handle(.trigger(Key(.undo)), in: typist.host)
        typist.type("see ")
        try check(typist, "We’ll see ", ["We’ll", "see"])
    }

    @Test func punctuationAndSpaceCloseTheSameWord() throws {
        var typist = Typist()
        typist.type("well see ")
        typist.delete()
        typist.engine.handle(.slide(","), in: typist.host)
        try check(typist, "We’ll see,", ["We’ll", "see"])
        typist.delete()
        typist.type(" ")
        try check(typist, "We’ll see ", ["We’ll", "see"])
    }

    @Test func punctuationAfterReversingAPairDoesNotLearnItAgain() throws {
        var typist = Typist()
        typist.type("well see ")
        typist.delete()
        typist.pick(try #require(typist.engine.suggestions.first { $0.kind == .revert }).text)
        typist.delete()
        typist.engine.handle(.slide("!"), in: typist.host)
        try check(typist, "Well see!", ["Well", "see"])
        #expect(typist.engine.corrector?.memory.apostropheLogOdds(for: "well") == -Math.log(2))
    }

    @Test func finishingThenSendingCountsTheLastWordJustOnce() throws {
        var typist = Typist()
        typist.type("well see")
        typist.engine.finishWord(in: typist.host)
        try check(typist, "We’ll see", ["We’ll", "see"])
        typist.host.text = ""
        typist.host.cursor = 0
        typist.report()
        try check(typist, "", ["We’ll", "see"])
    }

    @Test func removingOneOccurrenceLeavesTheOthersInTheirOriginalApps() throws {
        var typist = Typist()
        let corrector = try #require(typist.engine.corrector)
        typist.engine.changeApp("mail")
        typist.type("well see ")
        let original = corrector.memory
        typist.engine.changeApp("com.example.chat")
        typist.host.text = ""
        typist.host.cursor = 0
        typist.report()
        typist.type("well see ")
        typist.engine.handle(.trigger(Key(.undo)), in: typist.host)
        typist.engine.handle(.trigger(Key(.undo)), in: typist.host)
        #expect(typist.host.text.isEmpty)
        #expect(corrector.memory.counts == original.counts)
        #expect(corrector.memory.following == original.following)
        #expect(corrector.memory.apps?["mail"] == original.apps?["mail"])
        #expect(corrector.memory.apps?["com.example.chat"] == AppWords())
    }

    @Test(arguments: [true, false]) func theFinalSpellingOfTheSecondWordDecidesTheFirst(pick: Bool) throws {
        var typist = Typist()
        typist.type("well seee")
        let correction = try #require(typist.engine.suggestions.first { $0.kind == .correction })
        #expect(correction.text == "see")
        if pick {
            typist.pick(correction.text)
        } else {
            typist.type(" ")
        }
        try check(typist, "We’ll see ", ["We’ll", "see"])
        typist.delete()
        let undo = try #require(typist.engine.suggestions.first { $0.kind == .revert })
        #expect(undo.text == (pick ? "Well see" : "Well seee"))
        typist.pick(undo.text)
        let restored = pick ? "see" : "seee"
        try check(typist, "Well \(restored) ", ["Well", restored])
    }

    @Test func pickingAnAlternativeWhileOfferedUndoReplacesTheCountedWord() throws {
        var typist = Typist()
        typist.type("well see ")
        typist.delete()
        let next = try #require(typist.engine.suggestions.first { $0.kind == .candidate })
        typist.pick(next.text)
        var fresh = Typist()
        fresh.type("well " + next.text + " ")
        let first = try #require(fresh.host.text.split(separator: " ").first)
        try check(typist, fresh.host.text, [String(first), next.text])
        typist.engine.handle(.trigger(Key(.undo)), in: typist.host)
        try check(typist, "We’ll see ", ["We’ll", "see"])
    }

    @Test func undoingAPickRestoresThePreviousPreferenceAndRedoCountsOnce() throws {
        var typist = Typist()
        typist.type("well")
        typist.pick(try #require(typist.engine.suggestions.first { $0.kind == .literal }).text)
        typist.type("well")
        typist.pick(try #require(typist.engine.suggestions.first { $0.kind == .literal }).text)
        let corrector = try #require(typist.engine.corrector)
        func votes() -> Int? { corrector.memory.learnedWords.first { $0.key == "well" }?.apostropheChoices }
        #expect(votes() == 2)
        typist.engine.handle(.trigger(Key(.undo)), in: typist.host)
        try check(typist, "Well ", ["Well"])
        #expect(votes() == 1)
        typist.engine.handle(.trigger(Key(.redo)), in: typist.host)
        try check(typist, "Well well ", ["Well", "well"])
        #expect(votes() == 2)
    }
}
