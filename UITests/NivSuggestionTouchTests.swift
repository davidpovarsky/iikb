import UIKit
import XCTest

final class NivSuggestionTouchTests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement {
        app.textViews.matching(NSPredicate(format: "label == %@", "Try iikb")).firstMatch
    }
    private var text: String { field.value as? String ?? "" }
    private func key(_ id: String) -> XCUIElement {
        app.keys.matching(identifier: "iikb." + id).firstMatch
    }
    private func expectText(_ expected: String) {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [e], timeout: 8), .completed, "Expected \(expected), received \(text)")
    }
    private func type(_ string: String) {
        for c in string {
            let k = key(c == " " ? "space" : String(c))
            XCTAssertTrue(k.waitForExistence(timeout: 8))
            k.tap()
        }
    }
    private func start(hebrew: Bool) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "-iikbTab", "home", "-iikbFocus", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        if !field.isHittable {
            let home = app.buttons.matching(NSPredicate(format: "label == %@", "Niv")).firstMatch
            if home.isHittable { home.tap() }
        }
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        XCTAssertTrue(field.isHittable, "The Niv home text field must be visible")
        field.tap()
        if !key("language").waitForExistence(timeout: 8) {
            // By name: a fixed spot misses the globe on an iPhone 17 and hits `123` on an iPhone Duo.
            let globe = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "Next keyboard"))
                .firstMatch
            XCTAssertTrue(globe.waitForExistence(timeout: 10), app.debugDescription)
            globe.press(forDuration: 1.2)
            let choice = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS[c] %@", "Niv Keyboard")
            ).firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 10), app.debugDescription)
            choice.tap()
        }
        XCTAssertTrue(key("language").waitForExistence(timeout: 15))
        if !key(hebrew ? "ש" : "a").exists { key("language").tap() }
        XCTAssertTrue(key(hebrew ? "ש" : "a").waitForExistence(timeout: 10))
    }
    private func suggestion(word: String) -> XCUIElement {
        let s = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "iikb.suggestion.", word)
        ).firstMatch
        XCTAssertTrue(s.waitForExistence(timeout: 12), "Missing \(word): \(app.debugDescription)")
        return s
    }
    func testHebrewEdgesSmallDriftAndCancelledDrag() {
        start(hebrew: true)
        type("מה הם ההרחבו")
        let s = suggestion(word: "ההרחבות")
        let before = text
        let center = s.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 0, dy: 35)))
        expectText(before)
        s.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.82)).tap()
        expectText("מה הם ההרחבות ")
        type("שיש באפליקצי")
        let second = suggestion(word: "באפליקציה")
        let p = second.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.82))
        p.press(forDuration: 0.05, thenDragTo: p.withOffset(CGVector(dx: 5, dy: 6)))
        expectText("מה הם ההרחבות שיש באפליקציה ")
        key("numbers").tap()
        XCTAssertTrue(key("1").waitForExistence(timeout: 8))
        key("1").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        expectText("מה הם ההרחבות שיש באפליקציה 1")
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "niv-hebrew-suggestion-touch-acceptance"
        a.lifetime = .keepAlways
        add(a)
    }
    func testHebrewFastSwipeInsideSuggestion() {
        start(hebrew: true)
        type("אני רו")
        let s = suggestion(word: "רוצה")
        XCTAssertGreaterThan(s.frame.width * 0.7, 18)
        let left = s.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        let right = s.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.6))
        right.press(forDuration: 0.01, thenDragTo: left, withVelocity: .fast, thenHoldForDuration: 0)
        expectText("אני רוצה ")
    }

    func testHebrewSwipeToAdjacentSuggestion() {
        start(hebrew: true)
        type("אני רו")
        let target = suggestion(word: "רוצה")
        let candidates = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "iikb.suggestion."))
        let neighbors = candidates.allElementsBoundByIndex.filter {
            $0.exists && !$0.label.isEmpty && $0.label != target.label
        }
        guard
            let from = neighbors.min(by: {
                abs($0.frame.midX - target.frame.midX) < abs($1.frame.midX - target.frame.midX)
            })
        else { return XCTFail("No adjacent suggestion") }
        let start = from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.01, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        expectText("אני רוצה ")
    }

    func testHebrewNumericSuggestionsBottomEdge() {
        // An empty field shows the Paste offer when a previous clipboard test leaves its fixture behind.
        UIPasteboard.general.items = []
        start(hebrew: true)
        key("numbers").tap()
        XCTAssertTrue(key("1").waitForExistence(timeout: 8))
        let s = app.descendants(matching: .any).matching(identifier: "iikb.suggestion.1").firstMatch
        XCTAssertTrue(s.waitForExistence(timeout: 12))
        let word = s.label
        XCTAssertFalse(word.isEmpty)
        s.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.82)).tap()
        expectText(word + " ")
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "niv-hebrew-numeric-suggestion-acceptance"
        a.lifetime = .keepAlways
        add(a)
    }
    func testEnglishSuggestionEdges() {
        start(hebrew: false)
        type("hel")
        let s = app.descendants(matching: .any).matching(identifier: "iikb.suggestion.2").firstMatch
        XCTAssertTrue(s.waitForExistence(timeout: 12))
        XCTAssertFalse(s.label.isEmpty)
        let word = s.label
        s.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.82)).tap()
        expectText(word + " ")
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "niv-english-suggestion-touch-acceptance"
        a.lifetime = .keepAlways
        add(a)
    }
}
