import Foundation
import Testing

@testable import KeyboardCore

struct NivCloudPredictionTests {
    func engine(enabled: Bool = true, mode: HebrewPredictionMode = .modern) throws -> TypingEngine {
        let words: [(word: String, count: Double)] = [
            ("שלח", 100), ("שלום", 80), ("הודעה", 65), ("המסמך", 60), ("הקובץ", 55),
            ("היום", 50), ("הבית", 45), ("רוצה", 40), ("סודי", 5),
        ]
        let lex = Lexicon(counts: words)
        let row = Array("@modern\t1000\t1".utf8)
        func u32(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        let corpus = try #require(
            CorpusContextIndex(bytes: Bytes(Array("HXC2".utf8) + u32(1) + u32(0) + u32(row.count) + row)))
        var e = TypingEngine()
        e.settings.languages = [.hebrew]
        e.settings.hebrewPredictionMode = mode
        e.settings.cloudHebrewPrediction = enabled
        e.settings.autoCorrection = false
        e.corrector = Corrector(
            source: lex, corpusContext: corpus, hebrewPredictionMode: mode, hebrewDomainLexicon: lex)
        return e
    }

    @Test func defaultOffAndOldSettingsDecode() throws {
        var settings = KeyboardSettings.initial
        #expect(!settings.cloudHebrewPrediction)
        settings.cloudHebrewPrediction = true
        let encoded = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(KeyboardSettings.self, from: encoded).cloudHebrewPrediction)
        var old = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        old.removeValue(forKey: "cloudHebrew")
        let data = try JSONSerialization.data(withJSONObject: old)
        #expect(!(try JSONDecoder().decode(KeyboardSettings.self, from: data)).cloudHebrewPrediction)
    }

    @Test func mergeBoundedAndValidated() {
        let ranked = NivCloudFusion.rank(
            local: ["הודעה", "הקובץ", "המסמך"],
            remote: ["המסמך", "הקובץ"], prefix: "ה", eligible: { _ in true })
        #expect(ranked == ["המסמך", "הקובץ"])
        let filtered = NivCloudFusion.rank(
            local: ["הודעה", "הקובץ"],
            remote: ["ה", "invalid", "המסמך"], prefix: "ה", eligible: { _ in false })
        #expect(filtered == ["הודעה", "הקובץ"])
    }

    @Test func noHostContextAndStaleResponseRejected() throws {
        var e = try engine()
        let document = TestDocument("סודי ")
        e.type("שלח ה", in: document)
        let plan = try #require(e.makeCloudPlan())
        #expect(plan.context == "שלח")
        #expect(plan.prefix == "ה")
        #expect(!plan.context.contains("סודי"))
        #expect(e.canApplyCloud(plan))
        let baseline = e.suggestions
        let applied1 = e.applyCloud(["אדם", "לאמילה"], to: plan)
        #expect(!applied1)
        #expect(e.suggestions == baseline)
        e.type("מ", in: document)
        #expect(!e.canApplyCloud(plan))
        let applied2 = e.applyCloud(["המסמך"], to: plan)
        #expect(!applied2)
    }

    @Test func protectedLocalBarAndOptOutRemainLocal() throws {
        var e = try engine()
        let document = TestDocument()
        e.type("שלח ה", in: document)
        let plan = try #require(e.makeCloudPlan())
        let old = e.suggestions
        e.suggestions = [Suggestion("ה", .literal), Suggestion("הקובץ", .correction)]
        #expect(e.makeCloudPlan() == nil)
        let applied3 = e.applyCloud(["המסמך"], to: plan)
        #expect(!applied3)
        e.suggestions = old
        e.settings.cloudHebrewPrediction = false
        #expect(e.makeCloudPlan() == nil)
        let applied4 = e.applyCloud(["המסמך"], to: plan)
        #expect(!applied4)
    }

    @Test func optOutRetiresOnlyCloudRankingsBeforeDeferredLocalRefresh() throws {
        var e = try engine()
        let document = TestDocument()
        e.defersSuggestions = true
        e.log = SessionLog(clock: .init { ProcessInfo.processInfo.systemUptime })
        e.type("שלום, שלח ה", in: document)
        var initial = try #require(e.suggestionJob())
        initial.run()
        e.finish(initial)
        let plan = try #require(initial.cloudPlan)
        let local = e.suggestions
        let learned = e.corrector?.memory.total
        var control = e
        control.settings.cloudHebrewPrediction = false
        #expect(!local.isEmpty)
        #expect(control.suggestions == local)

        let applied = e.applyCloud(["המסמך", "הקובץ"], to: plan)
        #expect(applied)
        #expect(e.suggestions != local)
        #expect(e.log?.steps.last?.barSource == .cloud)
        #expect(e.log?.steps.last?.bar?.words == e.suggestions)
        e.settings.cloudHebrewPrediction = false
        #expect(e.suggestionsAreStale)
        #expect(e.suggestions == local)
        let delayed = e.applyCloud(["המסמך"], to: plan)
        #expect(!delayed)
        var job = try #require(e.suggestionJob())
        job.run()
        #expect(job.cloudPlan == nil)
        e.finish(job)
        #expect(e.suggestions == local)
        #expect(e.log?.steps.last?.barSource == .local)
        #expect(document.text == "שלום, שלח ה")
        #expect(e.corrector?.memory.total == learned)

        e.settings.cloudHebrewPrediction = true
        #expect(!e.canApplyCloud(plan))
        e.settings.cloudHebrewPrediction = false
        #expect(e.suggestions == local)
    }

    @Test func optOutDoesNotRestoreLocalSuggestionsForAnEarlierWord() throws {
        var e = try engine()
        let document = TestDocument()
        e.type("שלום, שלח ה", in: document)
        let plan = try #require(e.makeCloudPlan())
        let applied = e.applyCloud(["המסמך", "הקובץ"], to: plan)
        #expect(applied)
        e.defersSuggestions = true
        e.type("מ", in: document)
        e.settings.cloudHebrewPrediction = false
        #expect(e.suggestions.isEmpty)
    }

    @Test func privateAndOtherModesNeverMakePlan() throws {
        for mode in [HebrewPredictionMode.mixed, .sacred] {
            var e = try engine(mode: mode)
            e.type("שלח ה", in: TestDocument())
            #expect(e.makeCloudPlan() == nil)
        }
        var e = try engine()
        let doc = TestDocument()
        e.type("שלח ה", in: doc)
        e.update(InputTraits(isPrivate: true))
        #expect(e.makeCloudPlan() == nil)
    }
}
