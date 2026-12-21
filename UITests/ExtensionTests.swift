import XCTest

/// What only the real keyboard extension shows: iOS bringing it back up in an app, what reaches it from outside its
/// process (the app's settings and transcripts through the App Group, iOS's text replacements, another app's copy with
/// Full Access). Everything it does with them is checked in process (`scripts/coretest`, KeyboardUITests).
final class ExtensionTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-iikbFocus", "YES", "-iikbResetSettings", "YES", "-iikbOneHanded", "off"]
    }

    private var text: String { app.textViews.firstMatch.value as? String ?? "" }

    func testTheBarDrawsAgainAfterTheAppComesBackFromTheBackground() {
        app.launchWithIikb()
        type("hel")
        XCUIDevice.shared.press(.home)
        app.activate()
        type("p")
        XCTAssertEqual(text, "Help")
        XCTAssertTrue(wait { self.suggestion(0).label == "Help" })
    }

    func testTheAppsAutoCorrectionSettingReachesTheKeyboard() {
        app.launchArguments += ["-iikbSettings", "typing"]
        app.launch()
        let toggle = app.switches["Auto-Correction"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(wait { toggle.value as? String == "0" })
        app.terminate()
        app.launchArguments = ["-iikbFocus", "YES"]
        app.launchWithIikb()
        type("helo ")
        XCTAssertEqual(text, "Helo ")
    }

    func testIOSsTextReplacementsReachTheKeyboard() {
        addTextReplacement(shortcut: "omw", phrase: "On my way!")
        app.launchWithIikb()
        type("omw ")
        XCTAssertEqual(text, "On my way! ")
    }

    /// The app's transcripts (scripts/sim fill puts shots/demo's in) open from the menu's shelf, and a tap types one.
    func testTheAppsTranscriptsReachTheKeyboard() {
        app.launchWithIikb()
        open("transcripts")
        let row = app.descendants(matching: .any).matching(identifier: "iikb.transcript.0").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the app's transcripts are in the panel")
        let words = row.staticTexts["iikb.clip.text"].label.prefix(20)
        row.tap()
        XCTAssertTrue(wait { self.text.contains(words) }, "a tap types it into the app")
    }

    /// What another app copied reaches the clipboard panel once Full Access and Paste from Other Apps let it.
    func testAnotherAppsCopyReachesTheKeyboardWithFullAccess() throws {
        let copied = "Meet at Sightglass on 7th, 4pm?"
        UIPasteboard.general.string = copied
        app.launchWithIikb()
        open("clipboard")
        let message = app.buttons["iikb.clipboard.message"]
        if message.waitForExistence(timeout: 2), message.label.contains("Paste from Other Apps") {
            message.tap()
            try allowPasteFromOtherApps()
            app.launchWithIikb()
            open("clipboard")
        }
        let row = app.descendants(matching: .any).matching(identifier: "iikb.clip.\(copied)").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "what you copied in another app is kept")
        row.tap()
        XCTAssertTrue(wait { self.text.contains(copied) }, "a tap types it into the app")
    }

    private func open(_ shelf: String) {
        let more = app.buttons["iikb.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "the bar's More button shows")
        more.tap()
        let head = app.buttons["iikb.shelf.\(shelf)"]
        XCTAssertTrue(head.waitForExistence(timeout: 3), "the menu has the \(shelf) shelf")
        head.tap()
    }

    private func addTextReplacement(shortcut: String, phrase: String) {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        let back = settings.buttons.matching(identifier: "BackButton").firstMatch
        while back.waitForExistence(timeout: 2) { tapCenter(back) }
        tapCenter(settings.buttons["General"].firstMatch, in: settings)
        tapCenter(settings.buttons["Keyboard"].firstMatch, in: settings)
        tapCenter(
            settings.descendants(matching: .any).matching(
                NSPredicate(format: "identifier == 'USER_DICTIONARY' OR label == 'Text Replacement'")
            ).firstMatch, in: settings)
        if settings.staticTexts[shortcut].waitForExistence(timeout: 2) { return settings.terminate() }
        settings.buttons["Add"].firstMatch.tap()
        let fields = settings.textFields
        XCTAssertTrue(fields.firstMatch.waitForExistence(timeout: 5))
        fields.element(boundBy: 0).tap()
        fields.element(boundBy: 0).typeText(phrase)
        fields.element(boundBy: 1).tap()
        fields.element(boundBy: 1).typeText(shortcut)
        settings.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(settings.staticTexts[shortcut].waitForExistence(timeout: 5))
        settings.terminate()
    }

    /// Settings lists only the rows on screen, so a row further down shows once it's scrolled to.
    private func tapCenter(_ element: XCUIElement, in settings: XCUIApplication? = nil) {
        var swipes = 0
        while let settings, !element.waitForExistence(timeout: 2) || !element.isHittable, swipes < 8 {
            settings.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func suggestion(_ index: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "iikb.suggestion.\(index)").firstMatch
    }

    private func type(_ text: String) {
        for character in text {
            app.keys.matching(identifier: "iikb.\(character == " " ? "space" : String(character))").firstMatch.tap()
        }
    }

    private func wait(_ condition: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        return XCTWaiter.wait(for: [expectation], timeout: 10) == .completed
    }
}
