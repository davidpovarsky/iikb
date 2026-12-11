import XCTest

final class ExtensionTest: XCTestCase {
    private func match(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
    }
    func testActivateAndRun() {
        continueAfterFailure = false
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        // Navigate actual Settings UI, no modification of system preference files.
        let add = match(settings, "Add New Keyboard…")
        let addPlain = match(settings, "Add New Keyboard")
        if !add.exists && !addPlain.exists {
            let general = match(settings, "General")
            if general.exists && general.isHittable { general.tap() }
            let keyboard = match(settings, "Keyboard")
            if keyboard.waitForExistence(timeout: 8) && keyboard.isHittable { keyboard.tap() }
            let keyboards = match(settings, "Keyboards")
            if keyboards.waitForExistence(timeout: 8) && keyboards.isHittable { keyboards.tap() }
        }
        let addItem = add.exists ? add : addPlain
        XCTAssertTrue(addItem.waitForExistence(timeout: 10), settings.debugDescription)
        addItem.tap()
        let item = settings.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Niv Dicta")
        ).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10), settings.debugDescription)
        item.tap()
        let app = XCUIApplication()
        app.launchArguments = ["--keyboard-test"]
        app.launch()
        let field = app.textViews["dicta.host.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        let run = app.buttons["dicta.probe.run"]
        if !run.exists {
            let globe = app.keys.matching(
                NSPredicate(format: "label CONTAINS[c] %@ OR identifier CONTAINS[c] %@", "keyboard", "keyboard")
            ).firstMatch
            if globe.exists {
                globe.press(forDuration: 1.2)
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.035, dy: 0.96)).press(forDuration: 1.2)
            }
            let option = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS[c] %@", "Niv Dicta")
            ).firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 8), app.debugDescription)
            option.tap()
        }
        XCTAssertTrue(run.waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["dicta.probe.sample"].tap()
        run.tap()
        let outcome = app.staticTexts["dicta.probe.result"]
        let p = NSPredicate(format: "label BEGINSWITH %@", "PASS")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: p, object: outcome)], timeout: 30), .completed,
            outcome.label)
        print("DICTA EXTENSION RESULT", outcome.label)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        self.add(shot)
    }
}
