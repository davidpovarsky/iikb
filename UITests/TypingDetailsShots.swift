import XCTest

/// Raycast's typing details held while scripts/menushots (CLASS=TypingDetailsShots) shoots each screen of the Duo:
/// each pose is left as `<prefix>-<name>.hold`, holding the seconds to wait before the shot.
final class TypingDetailsShots: XCTestCase {
    @MainActor func testHeldDetails() throws {
        let environment = ProcessInfo.processInfo.environment
        let prefix = try XCTUnwrap(environment["IIKB_SHOTS"])
        try XCTSkipUnless(prefix.contains("/details/"), "only scripts/menushots shoots these")
        continueAfterFailure = false
        let orientation = environment["IIKB_ORIENTATION"] ?? "portrait"
        let launch = { (more: [String]) in launchDetails(["-iikbOrientation", orientation] + more) }

        var app = launch(["-iikbNumberHints", "YES", "-iikbText", "Coffee at noon with the team "])
        shoot("\(prefix)-hints")
        let w = key("w", in: app)
        shoot("\(prefix)-hint-hold", after: 1.5) { w.press(forDuration: 3) }
        let emoji = key("emoji", in: app)
        shoot("\(prefix)-emoji-hold", after: 1.5) { emoji.press(forDuration: 3) }
        let delete = key("delete", in: app)
        let start = delete.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        shoot("\(prefix)-delete-slide", after: 3) {
            start.press(
                forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: -delete.frame.width * 1.8, dy: 0)),
                withVelocity: 200, thenHoldForDuration: 5)
        }
        app.terminate()

        app = launch(["-FullKeyboardType", "7", "-iikbText", "me@mail"])
        let period = key(".", in: app)
        shoot("\(prefix)-endings", after: 1.5) { period.press(forDuration: 3) }
        app.terminate()

        app = launch(["-iikbCurrency", "euro"])
        key("numbers", in: app).tap()
        shoot("\(prefix)-currency")
        app.terminate()

        for layout in ["dvorak", "colemak", "workman"] {
            app = launch(["-iikbLayout", layout])
            shoot("\(prefix)-\(layout)")
            app.terminate()
        }
        _ = launch(["-iikbLayout", "", "-iikbCurrency", "automatic"])
    }

    /// Leaves `<name>.hold` for the script, then holds while it waits `after` seconds and shoots, and waits for it.
    private func shoot(_ name: String, after seconds: Double = 1, _ hold: () -> Void = {}) {
        FileManager.default.createFile(atPath: "\(name).hold", contents: Data("\(seconds)".utf8))
        hold()
        let gone = Date().addingTimeInterval(10)
        while FileManager.default.fileExists(atPath: "\(name).hold"), Date() < gone {
            Thread.sleep(forTimeInterval: 0.1)
        }
    }
}

@MainActor private func launchDetails(_ arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments =
        ["-iikbFocus", "YES", "-iikbResetSettings", "YES", "-iikbAutoCorrection", "NO"] + arguments
    app.launchWithIikb()
    return app
}

private func key(_ name: String, in app: XCUIApplication) -> XCUIElement {
    app.keys.matching(identifier: "iikb.\(name)").firstMatch
}
