import XCTest
final class InteractionSmoke: XCTestCase {
    func testModesAndMic() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        let field = app.textViews["qa.field"]
        field.tap()
        func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
        func recover() {
            for _ in 0..<4 where !element("iikb.keyboardPresentation").exists && !element("iikb.expandKeys").exists {
                let globe = app.buttons.matching(identifier: "emoji").firstMatch
                if globe.exists { globe.tap(); _ = element("iikb.keyboardPresentation").waitForExistence(timeout: 3) }
            }
        }
        recover()
        if element("iikb.expandKeys").exists { element("iikb.expandKeys").tap() }
        let mode = element("iikb.keyboardPresentation")
        XCTAssertTrue(mode.waitForExistence(timeout: 10), app.debugDescription)
        mode.tap()
        XCTAssertTrue(element("niv.mode.presentation.suggestionsOnly").waitForExistence(timeout: 4))
        field.tap()
        XCTAssertFalse(element("niv.mode.presentation.suggestionsOnly").exists, "outside field tap should dismiss")
        mode.tap()
        element("niv.mode.presentation.suggestionsOnly").tap()
        let expand = element("iikb.expandKeys")
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        XCTAssertFalse(element("iikb.more").exists, "no redundant menu in compact")
        let prediction = element("iikb.hebrewPrediction")
        prediction.tap()
        XCTAssertTrue(element("niv.mode.prediction.mixed").waitForExistence(timeout: 4))
        field.tap()
        XCTAssertFalse(element("niv.mode.prediction.mixed").exists)
        expand.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertTrue(element("iikb.ש").waitForExistence(timeout: 5))
        let mic = element("iikb.mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        mic.tap()
        Thread.sleep(forTimeInterval: 10)
        XCTAssertEqual(app.state, .runningForeground, "tap mic must not switch to Niv")
        print("MIC_SMOKE|foreground|\(mic.label)|\(mic.value ?? "")")
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="niv-mode-mic-smoke";shot.lifetime = .keepAlways;add(shot)
    }
}
