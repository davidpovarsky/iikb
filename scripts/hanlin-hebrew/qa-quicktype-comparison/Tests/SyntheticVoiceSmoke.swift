import XCTest

/// Tests only keyboard UI and its application protocol against synthetic, non-personal data.
/// No audio is captured and no speech recognizer is invoked by this test.
final class SyntheticVoiceSmoke: XCTestCase {
    private func wait(_ seconds: Double, _ done: @escaping () -> Bool) -> Bool {
        XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in done() }, object: nil)], timeout: seconds)
            == .completed
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
    func testSyntheticVoiceLifecycle() {
        continueAfterFailure = false
        let host = XCUIApplication()
        host.launch()
        XCUIDevice.shared.orientation = .portrait
        let field = host.textViews["qa.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap()
        let mic = host.descendants(matching: .any).matching(identifier: "iikb.mic").firstMatch
        XCTAssertTrue(mic.waitForExistence(timeout: 12), host.debugDescription)
        XCTAssertTrue(wait(8) { mic.value as? String == "Mic On" }, host.debugDescription)
        capture(host, "synthetic-mic-ready")
        mic.tap()
        let clock = host.descendants(matching: .any).matching(identifier: "iikb.time").firstMatch
        XCTAssertTrue(
            wait(12) {
                mic.exists && ["Stop Dictating", "הפסק הכתבה"].contains(mic.label)
                    && mic.value as? String != "Starting" && clock.exists
            }, host.debugDescription)
        XCTAssertTrue(
            wait(10) { clock.exists && ["0:01", "0:02", "0:03", "0:04", "0:05", "0:06"].contains(clock.label) },
            host.debugDescription)
        XCTAssertEqual(host.state, .runningForeground)
        print("SYNTHETIC_VOICE_LISTENING|" + clock.label)
        capture(host, "synthetic-mic-listening")
        mic.tap()
        XCTAssertTrue(
            wait(12) {
                mic.exists && !["Stop Dictating", "הפסק הכתבה"].contains(mic.label)
                    && mic.value as? String != "Starting"
            }, host.debugDescription)
        XCTAssertEqual(host.state, .runningForeground)
        capture(host, "synthetic-mic-stopped")
        let expected = "בדיקת הכתבה סינתטית"
        XCTAssertTrue(wait(15) { (field.value as? String ?? "").contains(expected) }, host.debugDescription)
        XCTAssertEqual((field.value as? String ?? "").components(separatedBy: expected).count - 1, 1)
        XCTAssertTrue(
            wait(12) { mic.exists && ["Dictate", "הכתב"].contains(mic.label) && (mic.value as? String ?? "").isEmpty },
            host.debugDescription)
        XCTAssertEqual(host.state, .runningForeground)
        capture(host, "synthetic-mic-idle")
        print("SYNTHETIC_VOICE_PASS|inline start, clock, stop, exact-once text, idle")
    }
}
