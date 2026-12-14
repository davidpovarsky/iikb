import Testing

@testable import KeyboardCore

struct NivCloudOwnedContextTests {
    @Test(arguments: ["שלום, ", "שלום. ", "שלום! ", "שלום? ", "hello "])
    func resumesAfterEarlierUnsupportedToken(_ earlier: String) throws {
        var engine = try NivCloudPredictionTests().engine()
        let document = TestDocument("סודי ")
        engine.type(earlier + "שלח ה", in: document)
        let plan = try #require(engine.makeCloudPlan())
        #expect(plan.context == "שלח")
        #expect(plan.prefix == "ה")
        #expect(!plan.context.contains("סודי"))
    }

    @Test(arguments: ["שלום\n", "hello\t", "שלום\u{00A0}"])
    func usesOnlyTheOwnedRunAfterAWhitespaceBoundary(_ earlier: String) throws {
        var engine = try NivCloudPredictionTests().engine()
        engine.type(earlier + "שלח ה", in: TestDocument())
        let plan = try #require(engine.makeCloudPlan())
        #expect(plan.context == "שלח")
        #expect(plan.prefix == "ה")
    }

    @Test func keepsTheExistingEightWordAndCharacterBounds() throws {
        var engine = try NivCloudPredictionTests().engine()
        let document = TestDocument("סודי ")
        engine.type("hello " + String(repeating: "שלום ", count: 12) + "שלח ה", in: document)
        let plan = try #require(engine.makeCloudPlan())
        #expect(plan.context == (Array(repeating: "שלום", count: 7) + ["שלח"]).joined(separator: " "))
        #expect(plan.context.count <= 160)
        #expect(plan.context.split(separator: " ").count == 8)
    }

    @Test(arguments: ["סודי\n", "סודי\t", "סודי\u{00A0}"])
    func fullyOwnedWordAfterHostWhitespaceDoesNotReadHostText(_ host: String) throws {
        var engine = try NivCloudPredictionTests().engine()
        engine.type("שלח ה", in: TestDocument(host))
        let plan = try #require(engine.makeCloudPlan())
        #expect(plan.context == "שלח")
        #expect(!plan.context.contains("סודי"))
    }

    @Test func partialHostWordIsNeverReconstructed() throws {
        var first = try NivCloudPredictionTests().engine()
        first.type("שלום ה", in: TestDocument("סודי"))
        #expect(first.makeCloudPlan() == nil)
        var later = try NivCloudPredictionTests().engine()
        later.type("שלום שלח ה", in: TestDocument("סודי"))
        let plan = try #require(later.makeCloudPlan())
        #expect(plan.context == "שלח")
        #expect(!plan.context.contains("שלום"))
        #expect(!plan.context.contains("סודי"))
    }

    @Test(arguments: ["abcשלח ", "12345 ", "example.test ", "hello ", "שלום, "])
    func unsupportedMostRecentTokenStillStaysLocal(_ context: String) throws {
        var engine = try NivCloudPredictionTests().engine()
        engine.type(context + "ה", in: TestDocument())
        #expect(engine.makeCloudPlan() == nil)
    }

    @Test func resumedPlanOnlyChangesTheManualBar() throws {
        var engine = try NivCloudPredictionTests().engine()
        let document = TestDocument()
        engine.type("שלום, שלח ה", in: document)
        let plan = try #require(engine.makeCloudPlan())
        let learned = engine.corrector?.memory.total
        let before = document.text
        let applied = engine.applyCloud(["המסמך", "הקובץ"], to: plan)
        #expect(applied)
        #expect(
            engine.suggestions == [
                Suggestion("ה", .literal), Suggestion("המסמך", .candidate), Suggestion("הודעה", .candidate),
            ])
        #expect(document.text == before)
        #expect(engine.corrector?.memory.total == learned)
        engine.type(" ", in: document)
        #expect(document.text == before + " ")
    }

    @Test(arguments: ["private", "off", "stale", "mode"])
    func resumedPlanRetainsPrivacyOptInRevisionAndModeGuards(_ change: String) throws {
        var engine = try NivCloudPredictionTests().engine()
        let document = TestDocument()
        engine.type("שלום, שלח ה", in: document)
        let plan = try #require(engine.makeCloudPlan())
        switch change {
        case "private": engine.update(InputTraits(isPrivate: true))
        case "off": engine.settings.cloudHebrewPrediction = false
        case "stale": engine.type("מ", in: document)
        default: engine.settings.hebrewPredictionMode = .sacred
        }
        let baseline = engine.suggestions
        #expect(!engine.canApplyCloud(plan))
        let applied = engine.applyCloud(["המסמך"], to: plan)
        #expect(!applied)
        #expect(engine.suggestions == baseline)
    }
}
