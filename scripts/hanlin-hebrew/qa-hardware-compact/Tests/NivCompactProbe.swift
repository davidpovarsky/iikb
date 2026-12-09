import XCTest

final class NivCompactProbe: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.textViews["registration.normal"] }
    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "iikb." + id).firstMatch
    }
    private func start(hebrew: Bool) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        let persistedExpand = element("expandKeys")
        if persistedExpand.exists { persistedExpand.tap() }
        let language = element("language")
        if !language.waitForExistence(timeout: 5) {
            for _ in 0..<3 {
                let globe = app.buttons.matching(identifier: "emoji").firstMatch
                guard globe.waitForExistence(timeout: 5) else { break }
                globe.tap()
                if language.waitForExistence(timeout: 5) { break }
            }
        }
        XCTAssertTrue(language.waitForExistence(timeout: 10), app.debugDescription)
        if !element(hebrew ? "ש" : "a").exists { language.tap() }
        XCTAssertTrue(element(hebrew ? "ש" : "a").waitForExistence(timeout: 10))
    }
    private func typeKeys(_ s: String) {
        for c in s {
            let key = element(c == " " ? "space" : String(c))
            XCTAssertTrue(key.waitForExistence(timeout: 5))
            key.tap()
        }
    }
    private func expectText(_ text: String) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [exp], timeout: 10), .completed, "Expected \(text); got \(field.value ?? "")")
    }
    private func screenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
    private func suggestions() -> [String] {
        (0..<3).compactMap {
            let slot = element("suggestion.\($0)")
            return slot.exists && !slot.label.isEmpty ? slot.label : nil
        }
    }
    private func collapse(_ letter: String) {
        let fullBar = element("more")
        let oldKey = element(letter)
        XCTAssertTrue(fullBar.waitForExistence(timeout: 8))
        print("FULL_GEOMETRY|bar=\(fullBar.frame)|key=\(oldKey.frame)")
        screenshot("full-before")
        let button = element("keyboardPresentation")
        XCTAssertTrue(button.waitForExistence(timeout: 8), app.debugDescription)
        button.tap()
        let choice = app.descendants(matching: .any).matching(
            NSPredicate(format: "label IN %@", ["Suggestions Only", "הצעות בלבד"])).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 8), app.debugDescription)
        choice.tap()
        let expand = element("expandKeys")
        XCTAssertTrue(expand.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(expand.isHittable)
        XCTAssertFalse(oldKey.exists && oldKey.isHittable)
        print("COMPACT_GEOMETRY|bar=\(expand.frame)|suggestions=\(suggestions())")
        screenshot("compact")
    }
    private func expand(_ letter: String) {
        element("expandKeys").tap()
        XCTAssertTrue(element(letter).waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(element(letter).isHittable)
        XCTAssertFalse(element("expandKeys").exists)
        screenshot("expanded")
    }
    func testHebrewCollapseAndSuggestionInsertion() {
        start(hebrew: true)
        typeKeys("אני רו")
        expectText("אני רו")
        let word = app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label == %@","iikb.suggestion.","רוצה")).firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 12), app.debugDescription)
        collapse("ש")
        XCTAssertTrue(word.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(word.isHittable)
        word.tap()
        expectText("אני רוצה ")
        expand("ש")
        print("NIV_COMPACT_HEBREW_PASS")
    }
    func testSyntheticExternalTypingInCompactMode() {
        start(hebrew: false)
        collapse("a")
        field.typeText("hel")
        expectText("hel")
        let word = app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label == %@","iikb.suggestion.","hello")).firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 12), "Synthetic input accepted by host but Niv suggestions: \(suggestions())")
        screenshot("synthetic-external-input")
        word.tap()
        expectText("hello ")
        expand("a")
        print("NIV_COMPACT_SYNTHETIC_INPUT_PASS")
    }
}
