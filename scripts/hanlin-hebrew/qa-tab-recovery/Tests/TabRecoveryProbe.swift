import XCTest

final class TabRecoveryProbe: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.itorah.niv")
    private func shot(_ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        print("TREE_BEGIN|\(name)\n\(app.debugDescription)\nTREE_END|\(name)")
    }
    private func tab(_ title: String) -> XCUIElement {
        let names: [String: [String]] = [
            "home": ["iikb", "Niv", "בית", "ניב"], "transcripts": ["Transcripts", "תמלולים"],
            "clipboard": ["Clipboard", "לוח העתקה"], "stats": ["Stats", "סטטיסטיקה"],
            "settings": ["Settings", "הגדרות"],
        ]
        let buttons = app.tabBars.buttons
        let namesForTab = names[title] ?? [title]
        let named = buttons.matching(NSPredicate(format: "label IN %@", namesForTab)).firstMatch
        if named.exists { return named }
        return app.buttons.matching(NSPredicate(format: "label IN %@", namesForTab)).firstMatch
    }
    func testLegacyEditInventory() {
        continueAfterFailure = false
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        let target = tab("transcripts")
        XCTAssertTrue(target.waitForExistence(timeout: 20), app.debugDescription)
        shot("legacy-before")
        target.press(forDuration: 1.1)
        shot("legacy-edit")
    }
    func testRemoveLegacyTabs() {
        continueAfterFailure = false
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(tab("transcripts").waitForExistence(timeout: 15))
        tab("transcripts").press(forDuration: 1.1)
        let drop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        for name in ["transcripts", "clipboard", "stats", "settings", "home"] {
            let item = tab(name)
            if item.exists && item.isHittable {
                item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
                    forDuration: 0.3, thenDragTo: drop, withVelocity: .slow, thenHoldForDuration: 0.5)
                print("REMOVAL|\(name)|\(tab(name).exists)")
            }
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)).tap()
        shot("legacy-after-removal")
        app.terminate()
        app.launch()
        shot("legacy-after-relaunch")
    }
    func testProtectedTabsAndSettingsNavigation() {
        continueAfterFailure = false
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(tab("home").waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(tab("settings").exists)
        XCTAssertTrue(tab("transcripts").exists)
        tab("transcripts").press(forDuration: 1.1)
        let drop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        for name in ["home", "settings"] {
            let item = tab(name)
            XCTAssertTrue(item.exists && item.isHittable)
            item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
                forDuration: 0.3, thenDragTo: drop, withVelocity: .slow, thenHoldForDuration: 0.5)
            print("PROTECTED|\(name)|\(tab(name).exists)")
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)).tap()
        XCTAssertTrue(tab("home").exists)
        XCTAssertTrue(tab("settings").exists)
        shot("protected-tabs")
        tab("settings").tap()
        let page = app.buttons["tabBar"]
        XCTAssertTrue(page.waitForExistence(timeout: 10), app.debugDescription)
        if !page.isHittable { app.swipeUp() }
        page.tap()
        let restore = app.buttons["niv.restoreTabs"]
        XCTAssertTrue(restore.waitForExistence(timeout: 8), app.debugDescription)
        shot("settings-normal-entry")
    }
    func testPhoneRestore() {
        continueAfterFailure = false
        app.launchArguments = ["-iikbSettings", "tabBar"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        let restore = app.buttons["niv.restoreTabs"]
        XCTAssertTrue(restore.waitForExistence(timeout: 15), app.debugDescription)
        restore.tap()
        let feedback = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "All tabs restored", "כל הטאבים שוחזרו")
        ).firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(tab("settings").exists)
        shot("compact-phone")
    }
    func testNewSettingsAndRestore() {
        continueAfterFailure = false
        app.launchArguments = ["-iikbSettings", "tabBar"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        let restore = app.buttons["niv.restoreTabs"]
        XCTAssertTrue(restore.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(tab("settings").exists, app.debugDescription)
        XCTAssertTrue(tab("home").exists, app.debugDescription)
        shot("new-settings-before")
        let optional = tab("transcripts")
        XCTAssertTrue(optional.exists, app.debugDescription)
        optional.press(forDuration: 1.1)
        let drop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        optional.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.3, thenDragTo: drop, withVelocity: .slow, thenHoldForDuration: 0.5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)).tap()
        let removed = tab("transcripts").waitForNonExistence(timeout: 5)
        print("OPTIONAL_REMOVED|\(removed)")
        shot("new-after-removal")
        XCTAssertTrue(tab("settings").exists && tab("home").exists, app.debugDescription)
        XCTAssertTrue(restore.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(removed, "Transcripts was not removed: \(app.debugDescription)")
        XCTAssertTrue(!tab("transcripts").exists, "Transcripts reappeared before Restore: \(app.debugDescription)")
        restore.tap()
        let feedback = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "All tabs restored", "כל הטאבים שוחזרו")
        ).firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 8), app.debugDescription)
        for name in ["home", "transcripts", "clipboard", "stats", "settings"] {
            XCTAssertTrue(tab(name).exists, "Missing \(name): \(app.debugDescription)")
        }
        shot("new-settings-restored")
        app.terminate()
        app.launch()
        XCTAssertTrue(restore.waitForExistence(timeout: 12))
        for name in ["home", "transcripts", "clipboard", "stats", "settings"] {
            XCTAssertTrue(tab(name).exists, "Missing after relaunch: \(name)")
        }
        shot("new-settings-relaunch")
    }
}
