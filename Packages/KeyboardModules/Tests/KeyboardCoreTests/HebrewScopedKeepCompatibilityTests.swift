import Foundation
import Testing

@testable import KeyboardCore

struct HebrewScopedKeepCompatibilityTests {
    private let learnedWord = "מזנקר"
    private let globalOnlyWord = "חרזון"

    private func corrector(_ mode: HebrewPredictionMode) throws -> Corrector {
        let rows = ["@aramaic\t1000\t1", "@modern\t1000\t1", "@torah\t1000\t1"]
        var offsets = [0]
        var bytes: [UInt8] = []
        for row in rows {
            bytes += row.utf8
            offsets.append(bytes.count)
        }
        func u32(_ value: Int) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(rows.count) + offsets.flatMap(u32) + bytes)))
        let words = Lexicon(counts: [(word: "מכתב", count: 100.0), (word: "מסמך", count: 100.0)])
        return Corrector(
            source: words, corpusContext: corpus, hebrewPredictionMode: mode,
            hebrewDomainLexicon: mode == .mixed ? nil : words)
    }

    private func next(_ corrector: Corrector) -> [String] {
        corrector.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text)
    }

    private func prefix(_ text: String, in corrector: Corrector) -> [String] {
        corrector.suggestions(
            for: TypedWord(text, previous: "אמר"), context: "אמר ",
            correcting: true, applying: false, guessing: true
        ).map(\.text)
    }

    @Test(arguments: [HebrewPredictionMode.modern, .sacred])
    func restoredGlobalKeepRequiresAnObservationInTheSelectedRegister(_ mode: HebrewPredictionMode) throws {
        let original = try corrector(mode)
        original.record(learnedWord, after: "אמר")
        original.changeMemory {
            $0.keep(learnedWord)
            $0.record(globalOnlyWord, after: "אמר")
            $0.keep(globalOnlyWord)
        }
        let loaded = try JSONDecoder().decode(TypingMemory.self, from: JSONEncoder().encode(original.memory))
        #expect(loaded.isKept(learnedWord))
        #expect(loaded.isKept(globalOnlyWord))
        #expect(loaded.hebrewHistory(mode).count(of: learnedWord) == 1)
        #expect(!loaded.hebrewHistory(mode).isKept(learnedWord))
        #expect(loaded.hebrewHistory(mode).count(of: globalOnlyWord) == 0)

        let restored = try corrector(mode)
        restored.changeMemory { $0 = loaded }
        #expect(next(restored).contains(learnedWord))
        #expect(prefix("מז", in: restored).contains(learnedWord))
        #expect(!next(restored).contains(globalOnlyWord))
        #expect(!prefix("חר", in: restored).contains(globalOnlyWord))
        #expect(restored.memory == loaded)

        let other = try corrector(mode == .modern ? .sacred : .modern)
        other.changeMemory { $0 = loaded }
        #expect(!next(other).contains(learnedWord))
        #expect(!prefix("מז", in: other).contains(learnedWord))
        #expect(!prefix("חר", in: other).contains(globalOnlyWord))
        let mixed = try corrector(.mixed)
        mixed.changeMemory { $0 = loaded }
        #expect(prefix("חר", in: mixed).contains(globalOnlyWord))
    }

    @Test(arguments: [HebrewPredictionMode.modern, .sacred])
    func stoppingKeepRevokesPrefixAuthorityWithoutErasingObservedNextWord(_ mode: HebrewPredictionMode) throws {
        let corrector = try corrector(mode)
        #expect(!next(corrector).contains(learnedWord))
        corrector.record(learnedWord, after: "אמר")
        #expect(!corrector.memory.isKept(learnedWord))
        // A real observation is weak manual next-word evidence, not prefix or edit authority.
        #expect(next(corrector).contains(learnedWord))
        #expect(corrector.correction(for: TypedWord(learnedWord)) == nil)
        #expect(!prefix("מז", in: corrector).contains(learnedWord))

        corrector.changeMemory { $0.keep(learnedWord) }
        #expect(next(corrector).contains(learnedWord))
        #expect(prefix("מז", in: corrector).contains(learnedWord))
        let counts = corrector.memory.counts
        let domainCounts = corrector.memory.hebrewHistory(mode).counts
        corrector.changeMemory { $0.stopKeeping(learnedWord) }
        #expect(corrector.memory.counts == counts)
        #expect(corrector.memory.hebrewHistory(mode).counts == domainCounts)
        // Removing keep leaves actual usage intact; only forgetting usage removes the weak next word.
        #expect(next(corrector).contains(learnedWord))
        #expect(!prefix("מז", in: corrector).contains(learnedWord))
        #expect(corrector.correction(for: TypedWord(learnedWord)) == nil)

        corrector.changeMemory { $0.keep(learnedWord) }
        corrector.changeMemory { $0.forgetUsage(of: learnedWord) }
        #expect(corrector.memory.isKept(learnedWord))
        #expect(corrector.memory.count(of: learnedWord) == 0)
        #expect(corrector.memory.hebrewHistory(mode).count(of: learnedWord) == 0)
        #expect(corrector.correction(for: TypedWord(learnedWord)) == nil)
        #expect(!next(corrector).contains(learnedWord))
        #expect(!prefix("מז", in: corrector).contains(learnedWord))
        let loaded = try JSONDecoder().decode(TypingMemory.self, from: JSONEncoder().encode(corrector.memory))
        corrector.changeMemory { $0 = loaded }
        corrector.record(learnedWord, after: "אמר")
        #expect(corrector.memory.hebrewHistory(mode).count(of: learnedWord) == 1)
        #expect(next(corrector).contains(learnedWord))
        #expect(prefix("מז", in: corrector).contains(learnedWord))
    }
}
