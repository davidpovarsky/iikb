import Foundation
import Testing

@testable import KeyboardCore

/// Where upstream's typing changes meet Niv's several languages and Hebrew styles (docs/FORK_DECISIONS.md).
struct ForkMergeTests {
    /// Ranking the word after an elision follows the context again on the job's own copy, which gives it new shares and a
    /// new generation: its answer still belongs to the corrector it was copied from.
    @Test func aBarRankedApartAfterAnElisionIsTakenWithTwoLanguages() throws {
        let german = Lexicon(counts: [(word: "haus", count: 100.0), (word: "der", count: 900.0)])
        let packs = [
            LanguagePack(.french, lexicon: elisionLexicon, network: elisionNetwork),
            LanguagePack(.german, lexicon: german, network: testNetwork),
        ]
        var engine = TypingEngine(traits: InputTraits(autocapitalization: .none))
        engine.corrector = Corrector(typing: packs, words: Lexicon(merging: [elisionLexicon, german]))
        engine.defersSuggestions = true
        let document = TestDocument()
        engine.documentChanged(document)
        for character in "de l'" {
            engine.perform(character == " " ? .space : .character(String(character)), in: document)
            var job = try #require(engine.suggestionJob())
            job.run()
            engine.finish(job)
            #expect(!engine.suggestionsAreStale, "after \(document.text)")
        }
    }

    /// An answer ranked before the Hebrew style changed belongs to the other style's words.
    @Test func aBarRankedBeforeTheContextChangedIsNotTaken() throws {
        var engine = TypingEngine(traits: InputTraits(autocapitalization: .none))
        engine.corrector = Corrector(source: elisionLexicon, network: elisionNetwork)
        engine.defersSuggestions = true
        let document = TestDocument()
        engine.documentChanged(document)
        engine.perform(.character("d"), in: document)
        var job = try #require(engine.suggestionJob())
        job.run()
        engine.corrector?.forgetContext()
        engine.finish(job)
        #expect(engine.suggestionsAreStale)
    }

    @Test func undoingAWordAfterAStyleSwitchTakesItOutOfTheStyleItWasTypedIn() {
        let words = Lexicon(counts: [(word: "מכתב", count: 100.0), (word: "אמר", count: 100.0)])
        func corrector(_ mode: HebrewPredictionMode) -> Corrector {
            Corrector(source: words, hebrewPredictionMode: mode, hebrewDomainLexicon: words)
        }
        var memory = TypingMemory()
        for mode in [HebrewPredictionMode.modern, .sacred] {
            memory.recordHebrew("מכתב", after: "אמר", earlier: nil, mode: mode, app: nil)
            memory.record("מכתב", after: "אמר", earlier: nil)
        }
        let sacred = corrector(.sacred)
        sacred.changeMemory { $0 = memory }
        sacred.forget("מכתב", after: "אמר", earlier: nil, in: nil, hebrew: .modern)
        #expect(sacred.memory.hebrewHistory(.modern).counts["מכתב", default: 0] == 0)
        #expect(sacred.memory.hebrewHistory(.sacred).counts["מכתב", default: 0] == 1)
    }

    /// English beside German must not turn German's "hell" into "he'll" in a German sentence.
    @Test func anEnglishContractionIsNotWrittenIntoGerman() {
        let german = Lexicon(
            counts: [("das", 900), ("licht", 200), ("ist", 900), ("sehr", 500), ("hell", 300), ("hier", 400)].map {
                (word: $0.0, count: Double($0.1))
            })
        let english = SeveralLanguagesTests.english
        let packs = [
            LanguagePack(.english, lexicon: english, network: SessionReplay.network),
            LanguagePack(.german, lexicon: german),
        ]
        let corrector = Corrector(typing: packs, words: Lexicon(merging: [english, german]))
        corrector.grid = AlphabetTests.grid
        for context in ["das licht ist sehr ", "das licht ist hier "] {
            corrector.follow(context)
            #expect(corrector.apostrophe(for: "hell", written: "hell", after: context) == nil)
        }
    }
}
