import KeyboardCore
import Testing

@testable import KeyboardAndroid

struct LineTests {
    @Test func refreshingTheSameChatKeepsUndoAndRedo() {
        var engine = TypingEngine()
        let line = LineDocument("Start")
        engine.enterField(line)
        engine.handle(.paste(" here"), in: line)
        engine.documentChanged(line)
        engine.perform(.undo, in: line)
        #expect(line.text == "Start")
        engine.documentChanged(line)
        engine.perform(.redo, in: line)
        #expect(line.text == "Start here")
    }

    @Test(arguments: ["Private note only", "only", "Different", ""])
    func switchingChatsStartsFreshHistory(draft: String) {
        var engine = TypingEngine()
        let first = LineDocument()
        engine.enterField(first)
        engine.handle(.paste("Private note only"), in: first)
        #expect(engine.canUndo)

        let second = LineDocument(draft)
        engine.enterField(second)
        #expect(engine.text.before == draft)
        #expect(engine.text.owned == 0)
        #expect(!engine.canUndo)
        engine.perform(.undo, in: second)
        #expect(second.text == draft)
        engine.perform(.redo, in: second)
        #expect(second.text == draft)
    }

    @Test func redoStaysInTheOriginalEditor() {
        var engine = TypingEngine()
        let line = LineDocument()
        engine.enterField(line)
        engine.handle(.paste("Private note only"), in: line)
        engine.perform(.undo, in: line)
        #expect(engine.canRedo)

        let next = LineDocument()
        engine.enterField(next)
        #expect(!engine.canRedo)
        engine.perform(.redo, in: next)
        #expect(next.text.isEmpty)
    }
}
