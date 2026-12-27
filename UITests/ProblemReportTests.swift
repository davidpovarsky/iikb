import XCTest

final class ProblemReportTests: XCTestCase {
    func testTheReportShowsOnlyStatesAndCountsAndIsSharedByHand() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-iikbSettings", "about"]
        app.launch()
        let report = app.buttons["iikb.about.report"]
        XCTAssertTrue(report.waitForExistence(timeout: 10))
        try shot(app, "about")
        report.tap()
        let full = app.descendants(matching: .any)["host_diagnostics_full_report"].firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        try shot(app, "report")
        full.tap()
        let text = app.staticTexts["host_diagnostics_json"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        try shot(app, "full")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.label.utf8)) as? [String: Any])
        XCTAssertEqual(
            Set(json.keys),
            [
                "schemaVersion", "push", "smcp", "appGroup", "keychain", "os", "build", "sdkPins", "errors",
                "appVersion", "keyboard",
            ])
        XCTAssertTrue(
            Set(try XCTUnwrap(json["keyboard"] as? [String: Any]).keys).isSubset(of: ["added", "fullAccess", "faults"]))
        app.navigationBars.buttons.firstMatch.tap()
        let share = app.buttons["host_diagnostics_share"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 10))
        try shot(app, "share")
    }

    /// Needs the keyboard added with Full Access, as scripts/uitest leaves it.
    func testTheReportCountsWhatTheKeyboardNotedWithoutItsText() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-iikbFocus", "YES"]
        app.launchWithIikb()
        app.terminate()
        app.launchArguments = ["-iikbSettings", "about"]
        app.launch()
        let report = app.buttons["iikb.about.report"]
        XCTAssertTrue(report.waitForExistence(timeout: 10))
        report.tap()
        let full = app.descendants(matching: .any)["host_diagnostics_full_report"].firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        try shot(app, "keyboard-report")
        full.tap()
        let text = app.staticTexts["host_diagnostics_json"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.label.utf8)) as? [String: Any])
        let keyboard = try XCTUnwrap(json["keyboard"] as? [String: Any])
        XCTAssertEqual(keyboard["added"] as? String, "on")
        XCTAssertEqual(keyboard["fullAccess"] as? String, "on")
        XCTAssertEqual(
            Set(try XCTUnwrap(keyboard["faults"] as? [String: Int]).keys),
            ["stalls", "memoryWarnings", "unexpectedEnds", "stuckKeys", "lostDictations"])
        XCTAssertFalse(text.label.contains("com."), "the log's text, which names apps, reached the report")
        XCTAssertFalse(text.label.contains("keyboard appeared"))
    }

    private func shot(_ app: XCUIApplication, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["IIKB_REPORT_SHOTS"] else { return }
        try app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appending(path: name + ".png"))
    }
}
