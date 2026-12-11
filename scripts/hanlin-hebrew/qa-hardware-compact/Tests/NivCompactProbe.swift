import XCTest

final class NivCompactProbe: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.textViews["registration.normal"] }
    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "iikb." + id).firstMatch
    }

    private func start() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        let hardware = app.staticTexts["qa.hardwareState"]
        XCTAssertTrue(hardware.exists)
        try XCTSkipIf(
            hardware.label != "No physical keyboard", "This simulator check requires a disconnected physical keyboard.")
        field.tap()
        let language = element("language")
        if !language.waitForExistence(timeout: 4) {
            let globe = app.buttons.matching(identifier: "emoji").firstMatch
            if globe.exists && globe.isHittable { globe.tap() }
        }
        XCTAssertTrue(language.waitForExistence(timeout: 10), app.debugDescription)
        if !element("ש").exists { language.tap() }
        XCTAssertTrue(element("ש").waitForExistence(timeout: 10))
        XCTAssertFalse(element("keyboardPresentation").exists)
        XCTAssertFalse(element("expandKeys").exists)
    }

    private func screenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testMoreAndMediaReturnToKeyboard() throws {
        try start()
        let more = element("more")
        let letter = element("ש")
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        let original = more.label
        screenshot("normal-toolbar")
        more.tap()
        let returnLabel = NSPredicate(format: "label IN %@", ["Back to Keyboard", "חזרה למקלדת"])
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: returnLabel, object: more)], timeout: 8),
            .completed)
        XCTAssertFalse(letter.exists && letter.isHittable)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "iikb.more").count, 1)
        screenshot("extensions-return-icon")
        more.tap()
        XCTAssertTrue(letter.waitForExistence(timeout: 8))
        XCTAssertTrue(letter.isHittable)
        XCTAssertEqual(more.label, original)
        let files = app.descendants(matching: .any).matching(identifier: "niv.media.files").firstMatch
        XCTAssertTrue(files.exists && files.isHittable)
        files.tap()
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: returnLabel, object: more)], timeout: 8),
            .completed)
        XCTAssertFalse(letter.exists && letter.isHittable)
        screenshot("files-return-icon")
        more.tap()
        XCTAssertTrue(letter.waitForExistence(timeout: 8) && letter.isHittable)
        XCTAssertEqual(more.label, original)
        screenshot("keyboard-restored")
        print("NIV_DYNAMIC_RETURN_PASS")
    }

    func testPreferencePersistsAndNeverHidesDisconnectedKeyboard() throws {
        let niv = XCUIApplication(bundleIdentifier: "com.itorah.niv")
        XCUIDevice.shared.orientation = .portrait
        niv.launchArguments = ["-iikbSettings", "typing", "-AppleLanguages", "(en)"]
        niv.launch()
        let option = niv.switches.matching(identifier: "niv.hardwareSuggestions").firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 12), niv.debugDescription)
        let initial = option.value as? String
        XCTAssertTrue(["0", "1"].contains(initial ?? ""))
        func choose(_ value: String) {
            if (option.value as? String) != value { option.tap() }
            XCTAssertEqual(option.value as? String, value)
        }
        choose("1")
        screenshot("hardware-suggestions-enabled")
        niv.terminate()
        niv.launch()
        XCTAssertTrue(option.waitForExistence(timeout: 12))
        XCTAssertEqual(option.value as? String, "1")
        niv.terminate()
        try start()
        screenshot("full-keyboard-disconnected-enabled")
        app.terminate()
        niv.launch()
        XCTAssertTrue(option.waitForExistence(timeout: 12))
        choose("0")
        screenshot("hardware-suggestions-disabled")
        niv.terminate()
        try start()
        screenshot("full-keyboard-disconnected-disabled")
        app.terminate()
        niv.launch()
        XCTAssertTrue(option.waitForExistence(timeout: 12))
        choose(initial ?? "0")
        niv.terminate()
        print("NIV_HARDWARE_PREFERENCE_PERSISTENCE_PASS")
    }
}
