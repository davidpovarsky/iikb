import Foundation
import Testing

@testable import KeyboardCore

struct HebrewAppLearningTests {
    private let firstApp = "test.app.first"
    private let secondApp = "test.app.second"

    private func engine(_ mode: HebrewPredictionMode) throws -> TypingEngine {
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
        var engine = TypingEngine()
        engine.settings = .initial
        engine.settings.languages = [.hebrew]
        engine.settings.hebrewPredictionMode = mode
        engine.corrector = Corrector(
            source: words, corpusContext: corpus, hebrewPredictionMode: mode,
            hebrewDomainLexicon: mode == .mixed ? nil : words)
        return engine
    }

    private func openField(_ text: String, in engine: inout TypingEngine) -> TestDocument {
        engine.leaveField()
        let document = TestDocument(text)
        let report = engine.documentChanged(document)
        #expect(report == .changed)
        #expect(engine.text.before == text)
        #expect(engine.text.owned == 0)
        return document
    }

    private func train(_ word: String, app: String?, in engine: inout TypingEngine, times: Int = 8) {
        engine.changeApp(app)
        for _ in 0..<times {
            let document = openField("אמר ", in: &engine)
            for character in word {
                let glyph = String(character)
                engine.handle(.type(.character(glyph), Tap(x: 0, y: 0, key: glyph)), in: document)
            }
            engine.handle(.type(Key(.space), Tap(x: 0, y: 0, key: " ")), in: document)
            #expect(document.text == "אמר \(word) ")
        }
    }

    private func bar(in engine: inout TypingEngine, app: String?, prefix: String = "") -> [String] {
        engine.changeApp(app)
        _ = openField("אמר " + prefix, in: &engine)
        return engine.suggestions.map(\.text)
    }

    @Test(arguments: HebrewPredictionMode.allCases)
    func typedWordsPersonalizeNextAndPrefixRankingInTheirApp(_ mode: HebrewPredictionMode) throws {
        var keyboard = try engine(mode)
        let coldFirst = bar(in: &keyboard, app: firstApp)
        let coldSecond = bar(in: &keyboard, app: secondApp)
        #expect(coldFirst == coldSecond)
        #expect(Set(coldFirst) == ["מכתב", "מסמך"])

        train("מכתב", app: firstApp, in: &keyboard)
        train("מסמך", app: secondApp, in: &keyboard)
        #expect(bar(in: &keyboard, app: firstApp).first == "מכתב")
        #expect(bar(in: &keyboard, app: secondApp).first == "מסמך")
        #expect(bar(in: &keyboard, app: firstApp, prefix: "מ").dropFirst().first == "מכתב")
        #expect(bar(in: &keyboard, app: secondApp, prefix: "מ").dropFirst().first == "מסמך")

        let memory = try #require(keyboard.corrector).memory
        let loaded = try JSONDecoder().decode(TypingMemory.self, from: JSONEncoder().encode(memory))
        var restored = try engine(mode)
        restored.corrector?.changeMemory { $0 = loaded }
        #expect(bar(in: &restored, app: firstApp).first == "מכתב")
        #expect(bar(in: &restored, app: secondApp).first == "מסמך")
        #expect(memory.total == 16)
        #expect(memory.hebrewHistory(mode).total == 16)
        #expect(memory.hebrewHistory(mode).apps?[firstApp]?.total == 8)
        #expect(memory.hebrewHistory(mode).apps?[secondApp]?.total == 8)
    }

    @Test(arguments: HebrewPredictionMode.allCases)
    func unknownHostStillLearnsWithoutCreatingAppHistory(_ mode: HebrewPredictionMode) throws {
        var keyboard = try engine(mode)
        train("מסמך", app: nil, in: &keyboard)
        #expect(bar(in: &keyboard, app: nil).first == "מסמך")
        #expect(bar(in: &keyboard, app: nil, prefix: "מ").dropFirst().first == "מסמך")
        let memory = try #require(keyboard.corrector).memory
        #expect(memory.apps == nil)
        #expect(memory.hebrewHistory(mode).apps == nil)
    }

    @Test func appHistoryStaysInItsRegisterAndForgettingRemovesIt() throws {
        var modern = try engine(.modern)
        train("מכתב", app: firstApp, in: &modern, times: 2)
        let modernMemory = try #require(modern.corrector).memory
        var sacred = try engine(.sacred)
        sacred.corrector?.changeMemory { $0 = modernMemory }
        train("מסמך", app: firstApp, in: &sacred, times: 2)
        let corrector = try #require(sacred.corrector)
        let memory = corrector.memory
        #expect(memory.hebrewHistory(.sacred).apps?[firstApp]?.counts["מכתב"] == nil)
        #expect(memory.hebrewHistory(.modern).apps?[firstApp]?.counts["מסמך"] == nil)
        #expect(memory.apps?[firstApp]?.counts["מכתב"] == 2)
        #expect(memory.apps?[firstApp]?.counts["מסמך"] == 2)

        corrector.forget("מסמך", after: "אמר")
        #expect(corrector.memory.hebrewHistory(.sacred).apps?[firstApp]?.counts["מסמך"] == 1)
        #expect(corrector.memory.hebrewHistory(.sacred).apps?[firstApp]?.following["אמר"]?["מסמך"] == 1)
        #expect(corrector.memory.hebrewHistory(.modern) == memory.hebrewHistory(.modern))
        corrector.changeMemory { $0.forgetUsage(of: "מסמך") }
        #expect(corrector.memory.hebrewHistory(.sacred).apps?[firstApp]?.counts["מסמך"] == nil)
        #expect(corrector.memory.hebrewHistory(.sacred).apps?[firstApp]?.following["אמר"]?["מסמך"] == nil)
        #expect(corrector.memory.apps?[firstApp]?.counts["מסמך"] == nil)
        #expect(corrector.memory.hebrewHistory(.modern) == memory.hebrewHistory(.modern))
    }
}
