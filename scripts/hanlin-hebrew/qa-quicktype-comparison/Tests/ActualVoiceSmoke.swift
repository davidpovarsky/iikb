import XCTest

final class ActualVoiceSmoke: XCTestCase {
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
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
    func testRealAppMicStartStopInExternalField() {
        continueAfterFailure = false
        let niv = XCUIApplication(bundleIdentifier: "com.itorah.niv")
        niv.launchArguments = ["-iikbLanguage", "he", "-iikbAutoCorrection", "YES", "-iikbPredictiveText", "YES"]
        niv.launch()
        let homeMic = niv.switches["home-mic"].firstMatch
        XCTAssertTrue(homeMic.waitForExistence(timeout: 12), niv.debugDescription)
        if homeMic.value as? String != "1" {
            let inner = homeMic.switches.firstMatch
            if inner.exists { inner.tap() } else { homeMic.tap() }
            let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            // Approve only the explicit microphone prompt on this isolated synthetic QA simulator.
            let labels = NSPredicate(format: "label IN %@", ["Allow", "OK", "אפשר", "אישור", "לאפשר", "התר"])
            for _ in 0..<5 {
                if homeMic.value as? String == "1" && !sb.alerts.firstMatch.exists { break }
                if sb.alerts.firstMatch.exists {
                    let allow = sb.alerts.buttons.matching(labels).firstMatch
                    if allow.exists && allow.isHittable { allow.tap() }
                }
                if niv.alerts.firstMatch.exists {
                    print("REAL_MIC_APP_ALERT|\(niv.alerts.firstMatch.label)")
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        XCTAssertTrue(
            wait(10) { homeMic.exists && homeMic.value as? String == "1" },
            "Could not enable the actual app microphone: " + niv.debugDescription)
        print("REAL_MIC_APP_ON")
        let host = XCUIApplication()
        host.launch()
        let field = host.textViews["qa.field"]
        field.tap()
        let mic = element(host, "iikb.mic")
        for _ in 0..<4 where !mic.exists {
            let globe = host.buttons.matching(identifier: "emoji").firstMatch
            if globe.exists {
                globe.tap()
                _ = mic.waitForExistence(timeout: 3)
            }
        }
        XCTAssertTrue(mic.waitForExistence(timeout: 8), host.debugDescription)
        XCTAssertTrue(
            wait(5) { mic.value as? String == "Mic On" },
            "Real microphone lock unavailable: \(mic.label) \(mic.value ?? "")")
        capture(host, "actual-voice-ready")
        mic.tap()
        XCTAssertTrue(
            wait(10) {
                mic.exists && ["Stop Dictating", "הפסק הכתבה"].contains(mic.label) && mic.value as? String != "Starting"
            }, host.debugDescription)
        XCTAssertEqual(host.state, .runningForeground)
        let time = element(host, "iikb.time")
        XCTAssertTrue(
            wait(10) { time.exists && ["0:01", "0:02", "0:03", "0:04", "0:05", "0:06"].contains(time.label) },
            "No recording clock: " + host.debugDescription)
        print("REAL_MIC_LISTENING|\(time.label)")
        capture(host, "actual-voice-listening")
        mic.tap()
        XCTAssertTrue(
            wait(7) { mic.exists && ["Dictate", "הכתב"].contains(mic.label) && mic.value as? String != "Starting" },
            host.debugDescription)
        XCTAssertEqual(host.state, .runningForeground)
        print("REAL_MIC_STOP_REQUEST_ACK|\(mic.value ?? "")")
        capture(host, "actual-voice-stop")
        XCTAssertTrue(
            wait(35) { mic.exists && ["Dictate", "הכתב"].contains(mic.label) && (mic.value as? String ?? "").isEmpty },
            "Capture/transcription did not return to idle")
        XCTAssertEqual(host.state, .runningForeground)
        capture(host, "actual-voice-idle")
        print("REAL_MIC_IDLE")
    }
}
