import Foundation
import Testing

@testable import KeyboardCore

struct DictationFixesTests {
    private func edit(_ id: String, _ typed: String, _ final: String) -> DictationDraft.Outcome {
        .init(id: id, typed: typed, final: final, sent: true, uncertain: false, kind: .text)
    }

    private func twice(_ typed: String, _ final: String) -> [DictationDraft.Outcome] {
        [edit("1", typed, final), edit("2", typed, final)]
    }

    @Test func learnsFromSeparateCompletedDrafts() throws {
        func draft(_ id: String) throws -> DictationDraft.Outcome {
            var engine = TypingEngine()
            let document = ClippedDocument()
            engine.documentChanged(document)
            engine.handle(.dictated("Ask cloud today.", id: id), in: document)
            engine.documentChanged(document)
            document.select("cloud")
            engine.documentChanged(document)
            engine.handle(.paste("Claude"), in: document)
            engine.leaveField()
            return try #require(engine.takeDictations().first)
        }
        let first = try draft("1")
        let repeated = edit("1", "ask cloud and cloud today", "ask Claude and Claude today")
        #expect(Vocabulary().suggestedFixes(from: [repeated]).isEmpty)
        #expect(Vocabulary().suggestedFixes(from: [first, first]).isEmpty)
        let fixes = try Vocabulary().suggestedFixes(from: [first, draft("2")])
        #expect(fixes == [DictationFix(source: "cloud", spelling: "Claude", count: 2)])
    }

    @Test func skipsUncertainAndSpecialFields() {
        let pair = twice("ask cloud today", "ask Claude today")
        var uncertain = pair[1]
        uncertain.uncertain = true
        var address = pair[1]
        address.id = "3"
        address.kind = .email
        var code = pair[1]
        code.id = "4"
        code.content = .oneTimeCode
        #expect(Vocabulary().suggestedFixes(from: [pair[0], uncertain, address, code]).isEmpty)
    }

    @Test func ignoresDeletionsAdditionsRewritesAndUnsafeSpans() {
        for (typed, final) in [
            ("ask cloud", ""), ("call me", "call me soon"), ("call me soon", "call soon"),
            ("go to the moon", "walk in the room"), ("meet on Tuesday", "meet on Friday"),
            ("ask cloud", "Ask cloud."), ("on 25 today", "on 26 today"),
            ("use cloud.com today", "use claude.com today"), ("ask cloud now", "ask @Claude now"),
            ("try open, code here today", "try OpenCode here today"),
            ("a b c d e f g h i j", "a b c d efgh i j"),
        ] {
            #expect(Vocabulary().suggestedFixes(from: twice(typed, final)).isEmpty)
        }
    }

    @Test func blocksConflictsReversalsAndKeepingTheWordsInAnotherEdit() {
        let pair = twice("ask cloud today", "ask Claude today")
        for contradiction in [
            edit("3", "ask cloud today", "ask clout today"),
            edit("3", "ask cloud today", "ask CLAUDE today"),
            edit("3", "ask Claude today", "ask cloud today"),
            edit("3", "the cloud is red", "the cloud is blue"),
        ] {
            #expect(Vocabulary().suggestedFixes(from: pair + [contradiction]).isEmpty)
            #expect(Vocabulary().suggestedFixes(from: [contradiction] + pair).isEmpty)
        }
        let untouched = edit("3", "the cloud", "the cloud")
        #expect(Vocabulary().suggestedFixes(from: pair + [untouched]).count == 1)
    }

    @Test func aSuggestionChangesNothingUntilAcceptedAndCanBeEdited() throws {
        var vocabulary = Vocabulary()
        let pair = twice("ask cloud today", "ask Claude today")
        let fix = try #require(vocabulary.suggestedFixes(from: pair).first)
        #expect(vocabulary.corrected("ask cloud today") == "ask cloud today")
        #expect(vocabulary.accept(fix, as: "  ") == false)
        #expect(vocabulary.accept(fix, as: "Klaud") == true)
        #expect(vocabulary.terms == [.init("Klaud", heardAs: ["cloud"])])
        let restored = try JSONDecoder().decode(Vocabulary.self, from: JSONEncoder().encode(vocabulary))
        #expect(restored.corrected("cloud’s clouds and cloud") == "Klaud’s clouds and Klaud")
        #expect(restored.suggestedFixes(from: pair).isEmpty)
        vocabulary.terms = []
        #expect(vocabulary.suggestedFixes(from: pair).isEmpty)
        #expect(vocabulary.corrected("cloud") == "cloud")
    }

    @Test func existingWordsAndAliasesWinEvenIfTheSuggestionIsStale() throws {
        let pair = twice("ask cloud today", "ask Claude today")
        let fix = try #require(Vocabulary().suggestedFixes(from: pair).first)
        for term in [
            Vocabulary.Term("Cloud"), .init("Clout", heardAs: ["cl-oud"]), .init("CLAUDE"),
            .init("Claudie", heardAs: ["claude"]),
        ] {
            var vocabulary = Vocabulary([term])
            #expect(vocabulary.suggestedFixes(from: pair).isEmpty)
            #expect(vocabulary.accept(fix) == false)
            #expect(vocabulary == Vocabulary([term]))
        }
        var vocabulary = Vocabulary([.init("Claude", heardAs: ["clod"])])
        #expect(vocabulary.accept(fix) == true)
        #expect(vocabulary.terms == [.init("Claude", heardAs: ["clod", "cloud"])])
        #expect(vocabulary.corrected("cloud and clod") == "Claude and Claude")
    }

    @Test func possessivesReplayTheEditedSpellingAndRespectExistingAliases() throws {
        let edits = twice("ask cloud’s team", "ask Claude’s team")
        var vocabulary = Vocabulary()
        let fix = try #require(vocabulary.suggestedFixes(from: edits).first)
        #expect(vocabulary.accept(fix) == true)
        for mark in ["'", "’", "‘"] {
            let heard = "ask cloud" + mark + "s team"
            #expect(vocabulary.corrected(heard) == "ask Claude’s team")
            var manual = Vocabulary([.init("Sky", heardAs: ["cloud"])])
            #expect(manual.suggestedFixes(from: edits).isEmpty)
            #expect(manual.accept(fix) == false)
            #expect(manual.corrected(heard) == "ask Sky" + mark + "s team")
        }
        #expect(vocabulary.corrected("ask cloud today") == "ask cloud today")
        let alias = Vocabulary([.init("Sky", heardAs: ["cloud’s"])])
        #expect(alias.corrected("cloud's team") == "Sky team")
        #expect(alias.suggestedFixes(from: edits).isEmpty)
    }

    @Test func dismissalSurvivesRelearningAndCanBeUndone() throws {
        var vocabulary = Vocabulary()
        let pair = twice("we use open code daily", "we use OpenCode daily")
        let fix = try #require(vocabulary.suggestedFixes(from: pair).first)
        var manual = Vocabulary([.init("Koad", heardAs: ["code"])])
        #expect(manual.suggestedFixes(from: pair).isEmpty)
        #expect(manual.accept(fix) == false)
        #expect(manual.corrected("open code") == "open Koad")
        vocabulary.dismiss(fix)
        vocabulary = try JSONDecoder().decode(Vocabulary.self, from: JSONEncoder().encode(vocabulary))
        #expect(vocabulary.suggestedFixes(from: pair + [edit("3", "try open code here", "try OpenCode here")]).isEmpty)
        #expect(vocabulary.accept(fix) == false)
        #expect(vocabulary.corrected("open code") == "open code")
        vocabulary.reconsider("OPEN-CODE")
        #expect(vocabulary.accept(fix) == true)
        #expect(vocabulary.terms == [.init("OpenCode")])
        #expect(vocabulary.corrected("open code") == "OpenCode")
    }

    @Test func learnsSeparatedChangesAndIntentionalCapitals() {
        let pair = twice("try swift with cloud today", "try Swift with Claude today")
        let fixes = Vocabulary().suggestedFixes(from: pair)
        #expect(fixes.map(\.spelling) == ["Claude", "Swift"])
        let reversed = twice("try swift", "try Swift") + [edit("3", "a Swift bird", "a swift bird")]
        #expect(Vocabulary().suggestedFixes(from: reversed).isEmpty)
    }
}
