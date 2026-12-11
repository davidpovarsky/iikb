import CryptoKit
import UIKit
import UniformTypeIdentifiers
import XCTest

/// Exercises the installed extension against a real host field on a dedicated simulator.
/// All clipboard values are synthetic; permissions are changed only through Settings UI.
final class NivInstalledClipboardTests: XCTestCase {
    private let app = XCUIApplication()
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func element(_ name: String, in application: XCUIApplication) -> XCUIElement {
        application.descendants(matching: .any).matching(
            NSPredicate(format: "label ==[c] %@ OR identifier == %@", name, name)
        ).firstMatch
    }

    private func tapVisible(
        _ row: XCUIElement, in application: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        for _ in 0..<5 {
            if row.exists && row.isHittable { break }
            application.swipeUp()
        }
        XCTAssertTrue(
            row.waitForExistence(timeout: 8) && row.isHittable, application.debugDescription, file: file, line: line)
        row.tap()
    }

    private func enableKeyboard() {
        app.launchArguments = [
            "-iikbFocus", "NO", "-iikbLanguage", "en", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        settings.launch()
        // Navigate the public Settings UI, including its iPad split-view layout.
        let general = settings.buttons["com.apple.settings.general"].firstMatch
        tapVisible(general, in: settings)
        let keyboard = settings.buttons["com.apple.settings.general.keyboard"].firstMatch
        tapVisible(keyboard, in: settings)
        let keyboards = settings.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Keyboards")).firstMatch
        tapVisible(keyboards, in: settings)
        let installed = settings.cells["com.itorah.niv.keyboard"].firstMatch
        if !installed.exists {
            let add = settings.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Add New Keyboard"))
                .firstMatch
            tapVisible(add, in: settings)
            let niv = settings.descendants(matching: .any).matching(
                NSPredicate(
                    format: "identifier == %@ OR label CONTAINS[c] %@", "com.itorah.niv.keyboard", "Niv Keyboard")
            ).firstMatch
            tapVisible(niv, in: settings)
        }
        tapVisible(installed, in: settings)
        let full = settings.switches.matching(NSPredicate(format: "label CONTAINS[c] %@", "Full Access")).firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 10), settings.debugDescription)
        if full.value as? String != "1" {
            full.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
            let allow = settings.alerts.buttons["Allow"].firstMatch
            let systemAllow = springboard.alerts.buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 3) {
                allow.tap()
            } else if systemAllow.waitForExistence(timeout: 3) {
                systemAllow.tap()
            }
            if full.value as? String != "1" {
                let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                a.name = "full-access-not-enabled"
                a.lifetime = .keepAlways
                add(a)
                XCTFail(
                    "Full Access remains off. Settings: " + settings.debugDescription + "\nSpringBoard: "
                        + springboard.debugDescription)
            }
        }
        XCTAssertEqual(full.value as? String, "1")
        app.activate()
    }

    private func allowPasteIfPrompted() {
        for _ in 0..<3 {
            let prompt = springboard.alerts.buttons["Allow Paste"].firstMatch
            if prompt.exists {
                prompt.tap()
                return
            }
            let inApp = app.alerts.buttons["Allow Paste"].firstMatch
            if inApp.exists {
                inApp.tap()
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }

    private func enablePasteFromOtherApps() {
        // The containing app has an explicit Setup action for this iOS permission.
        app.terminate()
        app.launchArguments = [
            "-iikbFocus", "NO", "-iikbSettings", "access", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let pasteSetup = app.descendants(matching: .any).matching(identifier: "iikb.setup.paste").firstMatch
        XCTAssertTrue(pasteSetup.waitForExistence(timeout: 10), app.debugDescription)
        if pasteSetup.exists {
            tapVisible(pasteSetup, in: app)
            allowPasteIfPrompted()
            XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 12), settings.debugDescription)
            let paste = settings.buttons.matching(
                NSPredicate(format: "label BEGINSWITH[c] %@", "Paste from Other Apps")
            ).firstMatch
            if !paste.waitForExistence(timeout: 4) {
                tapVisible(settings.buttons["com.apple.settings.apps"].firstMatch, in: settings)
                let niv = settings.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "Niv"))
                    .firstMatch
                tapVisible(niv, in: settings)
            }
            let row = settings.descendants(matching: .any).matching(
                NSPredicate(format: "label BEGINSWITH[c] %@", "Paste from Other Apps")
            ).firstMatch
            tapVisible(row, in: settings)
            let allow = settings.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "Allow"))
                .firstMatch
            tapVisible(allow, in: settings)
            app.activate()
        }
    }

    private func openKeyboard(extraArguments: [String] = []) {
        app.terminate()
        app.launchArguments =
            [
                "-iikbFocus", "YES", "-iikbText", "", "-iikbLanguage", "en", "-AppleLanguages", "(en)", "-AppleLocale",
                "en_US",
            ] + extraArguments
        app.launch()
        allowPasteIfPrompted()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        let space = app.keys.matching(identifier: "iikb.space").firstMatch
        if !space.waitForExistence(timeout: 8) {
            let globe = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "Next keyboard"))
                .firstMatch
            if globe.waitForExistence(timeout: 5) {
                globe.press(forDuration: 1)
                let niv = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Niv"))
                    .firstMatch
                if niv.waitForExistence(timeout: 5) { niv.tap() } else { globe.tap() }
            }
        }
        XCTAssertTrue(app.showsIikb(relaunching: false), app.debugDescription)
        allowPasteIfPrompted()
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testInstalledClipboardTextAndImageOffer() {
        continueAfterFailure = false
        // The previous run already verified Full Access through the Settings UI.
        let sample = "שלום  @Example @Example — clipboard QA"
        UIPasteboard.general.setItems([
            [
                UTType.utf8PlainText.identifier: sample,
                UTType.html.identifier: Data("<b>Clipboard QA</b>".utf8),
            ]
        ])
        enablePasteFromOtherApps()
        openKeyboard()
        let offer = app.descendants(matching: .any).matching(identifier: "iikb.paste").firstMatch
        if !offer.waitForExistence(timeout: 8) {
            shot("installed-offer-missing")
            XCTFail("Installed paste offer absent: " + app.debugDescription)
            return
        }
        shot("installed-rich-text-offer")
        offer.tap()
        let field = app.textViews.firstMatch
        let accepted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", sample), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 8), .completed, field.debugDescription)
        shot("installed-text-inserted")

        let image = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 96)).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 96))
            UIColor.systemYellow.setFill()
            ctx.fill(CGRect(x: 8, y: 8, width: 64, height: 64))
        }
        UIPasteboard.general.setItems([[UTType.png.identifier: image.pngData()!]])
        openKeyboard()
        XCTAssertTrue(offer.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(offer.label.localizedCaseInsensitiveContains("Image"), offer.label)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        shot("installed-image-offer")
    }

    func testInstalledImageDragLoadsPublicImageInHost() throws {
        try verifyImageDrags(types: [.png, .jpeg])
    }

    func testInstalledJPEGDragLoadsPublicImageInHost() throws {
        try verifyImageDrags(types: [.jpeg])
    }

    func testRepeatedImageDragsWithoutRelaunch() throws {
        continueAfterFailure = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: 360, height: 480)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 360, height: 480))
            UIColor.systemYellow.setFill()
            context.fill(CGRect(x: 12, y: 32, width: 140, height: 160))
        }
        let png = try XCTUnwrap(image.pngData())
        let jpeg = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
        UIPasteboard.general.setItems([[UTType.png.identifier: png]])
        openKeyboard(extraArguments: ["-nivImageDropProbe", "-nivImageDropSequence"])
        let offer = app.descendants(matching: .any).matching(identifier: "iikb.paste").firstMatch
        let receiver = app.descendants(matching: .any).matching(identifier: "niv.qa.imageDrop").firstMatch
        XCTAssertTrue(receiver.waitForExistence(timeout: 10), app.debugDescription)
        for (index, bytes) in [png, png, jpeg, jpeg].enumerated() {
            if index == 2 {
                UIPasteboard.general.setItems([[UTType.jpeg.identifier: jpeg]])
            }
            // The receiving host can resign its text field after a successful drop.
            // Reopen the keyboard through the normal UI, without relaunching the host.
            if !app.keys.matching(identifier: "iikb.space").firstMatch.exists {
                let field = app.textViews.firstMatch
                XCTAssertTrue(field.exists)
                field.tap()
                XCTAssertTrue(app.showsIikb(relaunching: false), app.debugDescription)
            }
            XCTAssertTrue(offer.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertEqual(offer.label, "Image")
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            shot("same-host-before-" + String(index))
            offer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
                forDuration: 0.7, thenDragTo: receiver.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                withVelocity: .slow, thenHoldForDuration: 0.25)
            let accepted = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", "received:" + String(index + 1) + ":" + digest),
                object: receiver)
            let result = XCTWaiter.wait(for: [accepted], timeout: 15)
            shot("same-host-after-" + String(index))
            XCTAssertEqual(result, .completed, "Drag " + String(index + 1) + ": " + String(describing: receiver.value))
        }
    }

    private func verifyImageDrags(types: [UTType]) throws {
        continueAfterFailure = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 720)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 480, height: 720))
            UIColor.systemYellow.setFill()
            context.fill(CGRect(x: 40, y: 40, width: 160, height: 240))
        }
        let representations: [(UTType, Data)] = [
            (.png, try XCTUnwrap(image.pngData())),
            (.jpeg, try XCTUnwrap(image.jpegData(compressionQuality: 0.9))),
        ]
        for (index, representation) in representations.filter({ types.contains($0.0) }).enumerated() {
            let (type, bytes) = representation
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            UIPasteboard.general.setItems([[type.identifier: bytes]])
            openKeyboard(extraArguments: ["-nivImageDropProbe"])
            let offer = app.descendants(matching: .any).matching(identifier: "iikb.paste").firstMatch
            let receiver = app.descendants(matching: .any).matching(identifier: "niv.qa.imageDrop").firstMatch
            XCTAssertTrue(offer.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(receiver.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertEqual(offer.label, "Image")
            shot("before-drag-" + String(index))
            offer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
                forDuration: 0.7, thenDragTo: receiver.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                withVelocity: .slow, thenHoldForDuration: 0.25)
            let accepted = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", "received:" + digest), object: receiver)
            let result = XCTWaiter.wait(for: [accepted], timeout: 15)
            shot("after-drag-" + String(index))
            XCTAssertEqual(
                result, .completed, "Data receipt and completed drop required: " + String(describing: receiver.value))
        }
    }
}
