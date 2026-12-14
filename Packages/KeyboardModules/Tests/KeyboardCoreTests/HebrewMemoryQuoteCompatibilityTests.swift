import Foundation
import Testing

@testable import KeyboardCore

struct HebrewMemoryQuoteCompatibilityTests {
    private let raw = "ג'מזו"
    private let canonical = "ג׳מזו"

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

    @Test(arguments: HebrewPredictionMode.allCases)
    func restoredQuoteSpellingRemainsAPersonalSuggestion(_ mode: HebrewPredictionMode) throws {
        let original = try corrector(mode)
        for _ in 0..<3 { original.record(raw, after: "אמר") }
        let saved = try JSONEncoder().encode(original.memory)
        let loaded = try JSONDecoder().decode(TypingMemory.self, from: saved)
        let restored = try corrector(mode)
        restored.changeMemory { $0 = loaded }
        let next = restored.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text)
        #expect(next.first == canonical)
        let prefix = restored.suggestions(
            for: TypedWord("ג׳", previous: "אמר"), context: "אמר ",
            correcting: false, applying: false, guessing: false
        ).map(\.text)
        #expect(prefix.contains(canonical))
        #expect(restored.memory == loaded)
        #expect(restored.memory.counts[raw] == 3)
        #expect(restored.memory.counts[canonical] == nil)
        if mode != .mixed {
            let other = try corrector(mode == .modern ? .sacred : .modern)
            other.changeMemory { $0 = loaded }
            #expect(!other.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text).contains(canonical))
        }
    }

    @Test func equivalentContextAndWordCountsAreCombinedWithoutChangingSavedKeys() throws {
        var memory = TypingMemory()
        memory.record(raw, after: "ג'ון", earlier: "אמר")
        memory.record(canonical, after: "ג׳ון", earlier: "אמר")
        let saved = memory
        #expect(memory.count(of: canonical) == 2)
        let seen = memory.count(of: canonical, after: "אמר ג׳ון")
        #expect(seen.count == 2)
        #expect(seen.total == 2)
        #expect(seen.types == 1)
        #expect(memory.predictions(after: "ג׳ון") == [canonical])
        #expect(memory.completions(for: "ג׳") == [canonical])
        #expect(memory == saved)
        memory.forget(raw, after: "ג'ון", earlier: "אמר")
        #expect(memory.counts[raw] == nil)
        #expect(memory.count(of: canonical) == 1)
        #expect(memory.total == 1)
    }

    @Test(arguments: [HebrewPredictionMode.modern, .sacred])
    func explicitKeepUsesTheObservedDomainWithoutRewritingIt(_ mode: HebrewPredictionMode) throws {
        let corrector = try corrector(mode)
        corrector.record(raw, after: "אמר")
        corrector.changeMemory { $0.keep(raw) }
        let saved = corrector.memory
        #expect(saved.isKept(canonical))
        #expect(corrector.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text).contains(canonical))
        let other = try self.corrector(mode == .modern ? .sacred : .modern)
        other.changeMemory { $0 = saved }
        #expect(!other.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text).contains(canonical))
        corrector.changeMemory { $0.stopKeeping(canonical) }
        #expect(!corrector.memory.isKept(raw))
        #expect(!corrector.memory.isKept(canonical))
        #expect(corrector.memory.counts == saved.counts)
        corrector.changeMemory { $0.keep(raw) }
        corrector.changeMemory { $0.stopKeeping(raw) }
        #expect(!corrector.memory.isKept(canonical))
    }

    @Test(arguments: HebrewPredictionMode.allCases)
    func forgettingEitherQuoteSpellingClearsEquivalentUsage(_ mode: HebrewPredictionMode) throws {
        for key in [raw, canonical] {
            let corrector = try corrector(mode)
            for _ in 0..<2 {
                corrector.record(raw, after: "אמר")
                corrector.record(canonical, after: "אמר")
                corrector.record("מכתב", after: raw)
                corrector.record("מכתב", after: canonical)
            }
            var app = AppWords()
            for form in [raw, canonical] {
                app.record(form, after: "אמר")
                app.record("מכתב", after: form)
            }
            corrector.changeMemory {
                $0.apps = ["mail": app]
                for scope in [HebrewPredictionMode.modern, .sacred] {
                    for form in [raw, canonical] {
                        $0.recordHebrew(form, after: "אמר", earlier: nil, mode: scope, app: "mail")
                        $0.recordHebrew("מכתב", after: form, earlier: nil, mode: scope, app: "mail")
                    }
                }
            }
            let before = corrector.memory
            corrector.changeMemory { $0.forgetUsage(of: key) }
            let saved = try JSONDecoder().decode(
                TypingMemory.self, from: JSONEncoder().encode(corrector.memory))
            for scope in HebrewPredictionMode.allCases {
                let history = saved.hebrewHistory(scope)
                #expect(history.count(of: canonical) == 0)
                #expect(history.count(of: "מכתב") == before.hebrewHistory(scope).count(of: "מכתב"))
                #expect(history.predictions(after: raw).isEmpty)
                #expect(history.predictions(after: canonical).isEmpty)
                let app = try #require(history.apps?["mail"])
                #expect(app.count(of: canonical).count == 0)
                #expect(app.count(of: "מכתב").count == 2)
                #expect(app.count(of: "מכתב", after: raw).total == 0)
                #expect(app.count(of: "מכתב", after: canonical).total == 0)
            }
            #expect(!corrector.predictions(after: "אמר", earlier: nil, context: "אמר ").map(\.text).contains(canonical))
        }
    }

    @Test func capacityPreservesAnExplicitlyKeptQuoteAlias() {
        var memory = TypingMemory()
        memory.record(raw, after: nil)
        memory.keep(canonical)
        for index in 0..<(TypingMemory.capacity - 1) {
            let word = "other\(index)"
            memory.record(word, after: nil)
            memory.record(word, after: nil)
        }
        #expect(memory.counts.count == TypingMemory.capacity)
        #expect(memory.counts[raw] == 1)
        #expect(memory.isKept(raw))
        memory.record("fresh", after: nil)
        #expect(memory.counts[raw] == 1)
        #expect(memory.counts[canonical] == nil)
        #expect(memory.counts["fresh"] == 1)
        #expect(memory.counts.count == TypingMemory.capacity)
        #expect(memory.isKept(raw))
        #expect(memory.total == memory.counts.values.reduce(0, +))
    }

    @Test func appCountsUseTheSameHebrewReadingAndEnglishStaysDistinct() {
        var app = AppWords()
        app.record(raw, after: "ג'ון")
        app.record(canonical, after: "ג׳ון")
        #expect(app.count(of: canonical).count == 2)
        let seen = app.count(of: canonical, after: "ג׳ון")
        #expect(seen.count == 2)
        #expect(seen.total == 2)
        #expect(seen.types == 1)
        var memory = TypingMemory()
        memory.record("O’Connor", after: "with")
        memory.record("O׳Connor", after: "with")
        memory.keep("O’Connor")
        #expect(memory.count(of: "O'Connor") == 1)
        #expect(memory.count(of: "O׳Connor") == 1)
        #expect(memory.isKept("O'Connor"))
        #expect(!memory.isKept("O׳Connor"))
        memory.stopKeeping("O׳Connor")
        #expect(memory.isKept("O'Connor"))
        #expect(memory.counts["O'Connor"] == 1)
        #expect(memory.counts["O׳Connor"] == 1)
    }
}
