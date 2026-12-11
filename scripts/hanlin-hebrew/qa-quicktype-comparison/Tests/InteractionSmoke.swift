import XCTest

final class InteractionSmoke: XCTestCase {
    func testModesAndMic() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let field = app.textViews["qa.field"]
        field.tap()
        func element(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        let language = element("iikb.language")
        if !language.waitForExistence(timeout: 4) {
            let globe = app.buttons.matching(identifier: "emoji").firstMatch
            if globe.exists && globe.isHittable { globe.tap() }
        }
        XCTAssertTrue(language.waitForExistence(timeout: 10), app.debugDescription)
        if !element("iikb.ש").exists { language.tap() }
        XCTAssertTrue(element("iikb.ש").waitForExistence(timeout: 5))
        XCTAssertFalse(element("iikb.keyboardPresentation").exists)
        XCTAssertFalse(element("iikb.expandKeys").exists)
        let prediction = element("iikb.hebrewPrediction")
        XCTAssertTrue(prediction.waitForExistence(timeout: 5))
        prediction.tap()
        XCTAssertTrue(element("niv.mode.prediction.mixed").waitForExistence(timeout: 4))
        field.tap()
        XCTAssertFalse(element("niv.mode.prediction.mixed").exists)
        let mic = element("iikb.mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        mic.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5), "tap mic must not switch to Niv")
        print("MIC_SMOKE|foreground|\(mic.label)|\(mic.value ?? "")")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "niv-mode-mic-smoke"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
