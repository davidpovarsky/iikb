import UIKit
import XCTest

/// The bar's mic against a stand-in for the app (`scripts/voicetest` holds the microphone lock and answers the
/// keyboard's signals the way `Listener` does), since a simulator can't record for the real one.
final class VoiceTests: XCTestCase {
    func testTheBarsMicStartsAndStopsDictationInPlace() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let shots = environment["IIKB_SHOTS"] else { throw XCTSkip("Run through scripts/voicetest") }
        continueAfterFailure = false

        let app = XCUIApplication()
        app.launchArguments = [
            "-iikbFocus", "YES", "-iikbOrientation", "portrait", "-iikbOneHanded", "off", "-iikbMicKey", "NO",
        ]
        app.launchWithIikb()
        for letter in "pizza" { key(String(letter), in: app).tap() }

        let mic = app.buttons["iikb.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5), "the mic is always beside the suggestions")
        XCTAssertTrue(wait(for: mic, label: "Dictate", value: "Mic On"), "it says when the app keeps the microphone on")
        let emoji = app.keys.matching(identifier: "iikb.suggestion.emoji.0").firstMatch
        XCTAssertTrue(emoji.waitForExistence(timeout: 3), "the word's emoji sit beside the mic")
        XCTAssertLessThan(emoji.frame.maxX, mic.frame.minX + 1)
        try shot("\(shots)-on")

        mic.tap()
        XCTAssertTrue(
            wait(for: mic, label: "Stop Dictating", value: nil),
            "tapping the mic starts listening without opening the app")
        let time = app.staticTexts["iikb.time"]
        XCTAssertTrue(
            wait { time.exists && ["0:02", "0:03", "0:04"].contains(time.label) },
            "the time is what the app has recorded, \(time.label)")
        try shot("\(shots)-listening")

        mic.tap()
        XCTAssertTrue(
            wait(for: mic, label: "Dictate", value: "Writing"),
            "tapping it again stops, and while that's written down the mic can dictate again")
        let waiting = app.staticTexts["iikb.waiting"]
        let chip = app.staticTexts["iikb.saved.0"]
        XCTAssertTrue(
            wait { waiting.label == "Model loading…" && chip.exists && chip.label == "0:05" },
            "a dictation waiting for the model shows it's saved, with its length")
        try shot("\(shots)-writing")

        mic.tap()
        XCTAssertTrue(
            wait(for: mic, label: "Stop Dictating", value: nil),
            "a tap while the last is written down starts the next dictation")
        let saved = app.staticTexts["iikb.saved"]
        XCTAssertTrue(
            wait { saved.exists && saved.label == "1 saved" }, "while you talk, the bar still counts the one waiting")
        try shot("\(shots)-listening-saved")
        let field = app.textViews.firstMatch
        XCTAssertTrue(
            wait { (field.value as? String ?? "").hasSuffix("hello from the mic") },
            "the first is typed once it's written, while the next records")

        mic.tap()
        XCTAssertTrue(
            wait { (field.value as? String ?? "").hasSuffix("hello from the mic and again") },
            "the next is typed after it")
        XCTAssertTrue(wait(for: mic, label: "Dictate", value: "Mic On"))
        try shot("\(shots)-typed")

        let notice = app.descendants(matching: .any).matching(identifier: "iikb.notice").firstMatch
        XCTAssertTrue(
            wait { notice.exists && notice.label == "Saved to Transcripts" },
            "one stopped in a keyboard that has since closed says where it is")
        XCTAssertTrue((field.value as? String ?? "").hasSuffix("and again"), "and isn't typed here")
        try shot("\(shots)-elsewhere")

        mic.press(forDuration: 0.8)
        XCTAssertTrue(
            wait(for: mic, label: "Stop Dictating", value: nil),
            "holding the mic dictates as a tap does: only the app turns the microphone off")
        mic.tap()
        XCTAssertTrue(
            wait(for: mic, label: "Dictate", value: nil),
            "a dictation the app left unfinished when it ended doesn't hold the mic")
        try shot("\(shots)-off")
    }

    /// Cancelling turns the recording to dust and brings the mic back, with nothing typed. With IIKB_DUST, from a
    /// stand-in run as `scripts/voiceapp.py <id> <group> cancel`, while the simulator films it.
    func testACancelledRecordingTurnsToDust() throws {
        guard let shots = ProcessInfo.processInfo.environment["IIKB_DUST"] else {
            throw XCTSkip("Run with scripts/voiceapp.py cancel")
        }
        continueAfterFailure = false

        let app = XCUIApplication()
        app.launchArguments = [
            "-iikbFocus", "YES", "-iikbOrientation", "portrait", "-iikbOneHanded", "off", "-iikbMicKey", "NO",
        ]
        app.launchWithIikb()
        for letter in "hello" { key(String(letter), in: app).tap() }
        let field = app.textViews.firstMatch
        let typed = field.value as? String ?? ""

        let mic = app.buttons["iikb.mic"]
        for take in 1...2 {
            mic.tap()
            XCTAssertTrue(wait(for: mic, label: "Stop Dictating", value: nil))
            Thread.sleep(forTimeInterval: 2.5)
            try shot("\(shots)-recording-\(take)")
            app.buttons["iikb.cancel"].tap()
            XCTAssertTrue(wait { mic.label == "Dictate" }, "cancelling stops listening")
            Thread.sleep(forTimeInterval: 1.5)
            try shot("\(shots)-after-\(take)")
            XCTAssertEqual(field.value as? String ?? "", typed, "and types nothing")
        }
    }

    /// With Settings › Layout › Record Key on, the same mic sits left of 123 in the globe's place. Starting and stopping
    /// from it is the bar's mic's test above; the stand-in app answers one test per run.
    func testTheRecordKeySitsLeftOf123() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let shots = environment["IIKB_SHOTS"] else { throw XCTSkip("Run through scripts/voicetest") }
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("Record Key is the iPhone's") }
        continueAfterFailure = false

        let app = XCUIApplication()
        app.launchArguments = [
            "-iikbFocus", "YES", "-iikbOrientation", "portrait", "-iikbOneHanded", "off", "-iikbMicKey", "YES",
        ]
        app.launchWithIikb()
        let mic = app.buttons["iikb.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        let numbers = key("numbers", in: app)
        try shot("\(shots)-key-on")
        XCTAssertTrue(
            wait {
                numbers.exists && abs(mic.frame.midY - numbers.frame.midY) < 2
                    && mic.frame.maxX <= numbers.frame.minX + 1
            }, "the mic sits left of 123: \(mic.frame), 123 \(numbers.frame)")
        XCTAssertFalse(app.keys.matching(identifier: "iikb.next keyboard").firstMatch.exists, "in the globe's place")

        XCTAssertEqual(mic.label, "Dictate", "it's the same mic, ready to dictate")
        app.terminate()
        app.launchArguments = ["-iikbFocus", "YES", "-iikbMicKey", "NO"]
        app.launch()
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        XCTAssertTrue(wait { numbers.exists && mic.frame.maxY < numbers.frame.minY }, "the mic returns to the bar")
    }

    /// Each stop animation, from the bar's mic and from the Record Key, for `scripts/stoptest` to film against
    /// `scripts/voiceapp.py <id> <group> stops`: two seconds recorded, stopped, written down and typed. IIKB_FILM names
    /// the file each stop's time goes to, so the film can be cut at it.
    func testEachStopAnimation() throws {
        guard let log = ProcessInfo.processInfo.environment["IIKB_FILM"] else {
            throw XCTSkip("Run through scripts/stoptest")
        }
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let animations = (environment["IIKB_STOPS"].flatMap { $0.isEmpty ? nil : $0 } ?? "squeeze drain card").split(
            separator: " "
        ).map(String.init)
        let places = (environment["IIKB_PLACES"].flatMap { $0.isEmpty ? nil : $0 } ?? "bar key").split(separator: " ")
            .map(String.init)
        var stops = ""
        let app = XCUIApplication()
        for place in places {
            for animation in animations {
                app.launchArguments = [
                    "-iikbFocus", "YES", "-iikbOrientation", "portrait", "-iikbOneHanded", "off", "-iikbMicKey",
                    place == "key" ? "YES" : "NO", "-iikbStopAnimation", animation,
                ]
                app.launchWithIikb()
                let mic = app.buttons["iikb.mic"].firstMatch
                XCTAssertTrue(wait { mic.exists && mic.label == "Dictate" })
                Thread.sleep(forTimeInterval: 1)
                mic.tap()
                XCTAssertTrue(wait(for: mic, label: "Stop Dictating", value: nil))
                Thread.sleep(forTimeInterval: 2.5)
                stops += "\(place) \(animation) \(Date().timeIntervalSince1970)\n"
                mic.tap()
                XCTAssertTrue(wait { mic.label == "Dictate" })
                Thread.sleep(forTimeInterval: 3)
            }
        }
        try stops.write(toFile: log, atomically: true, encoding: .utf8)
    }

    private func wait(for element: XCUIElement, label: String, value: String?) -> Bool {
        wait {
            element.exists && element.label == label
                && (element.value as? String).flatMap { $0.isEmpty ? nil : $0 } == value
        }
    }

    private func wait(_ condition: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        return XCTWaiter.wait(for: [expectation], timeout: 10) == .completed
    }

    private func shot(_ path: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path + ".png"))
    }

    private func key(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let iikb = app.keys.matching(identifier: "iikb.\(name)").firstMatch
        return iikb.exists ? iikb : app.keys.matching(NSPredicate(format: "label ==[c] %@", name)).firstMatch
    }
}
