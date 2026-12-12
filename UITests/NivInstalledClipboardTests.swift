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
        // Settings can retain the Add New Keyboard sheet from an interrupted setup attempt.
        let cancelAddKeyboard = settings.navigationBars["Add New Keyboard"].buttons["Cancel"].firstMatch
        if cancelAddKeyboard.exists { cancelAddKeyboard.tap() }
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
            // Add New Keyboard identifies the containing app; installed keyboards use the extension ID.
            let niv = settings.cells["com.itorah.niv"].firstMatch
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
        UIPasteboard.general.string = "Niv clipboard permission fixture"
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

    func testConfigureInstalledKeyboardAccess() {
        continueAfterFailure = false
        enableKeyboard()
        enablePasteFromOtherApps()
        openKeyboard()
        XCTAssertTrue(app.showsIikb(relaunching: false), app.debugDescription)
        shot("installed-keyboard-access-configured")
    }

    func testInstalledClipboardTextAndImageOffer() {
        continueAfterFailure = false
        // Run testConfigureInstalledKeyboardAccess once on this simulator before the acceptance sequence.
        let sample = "שלום  @Example @Example — clipboard QA"
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: sample]])
        openKeyboard()
        let offer = app.descendants(matching: .any).matching(identifier: "iikb.paste").firstMatch
        if !offer.waitForExistence(timeout: 8) {
            shot("installed-offer-missing")
            XCTFail("Installed paste offer absent: " + app.debugDescription)
            return
        }
        shot("installed-plain-text-offer")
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
        shot("installed-image-offer")
    }

    func testInstalledRichPastePreservesFormattingThroughTheSystemMenu() throws {
        continueAfterFailure = false
        let sample = "Bold italic שלום"
        let styled = NSMutableAttributedString(string: sample, attributes: [.font: UIFont.systemFont(ofSize: 17)])
        styled.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 17), range: NSRange(location: 0, length: 4))
        styled.addAttribute(.font, value: UIFont.italicSystemFont(ofSize: 17), range: NSRange(location: 5, length: 6))
        let rtf = try styled.data(
            from: NSRange(location: 0, length: styled.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: sample, UTType.rtf.identifier: rtf]])
        let generation = UIPasteboard.general.changeCount
        openKeyboard(extraArguments: ["-nivRichPasteProbe"])
        let offer = app.descendants(matching: .any).matching(identifier: "iikb.paste").firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 10), app.debugDescription)
        offer.tap()
        let field = app.textViews.firstMatch
        XCTAssertEqual(field.value as? String, "", "A rich offer must not silently insert its text fallback")
        XCTAssertEqual(UIPasteboard.general.changeCount, generation)
        XCTAssertEqual(UIPasteboard.general.data(forPasteboardType: UTType.rtf.identifier), rtf)

        // This is the receiving app's public edit menu, not a request to the extension to paste remotely.
        field.press(forDuration: 1)
        let menuPaste = app.menuItems["Paste"].firstMatch
        let paste = menuPaste.exists ? menuPaste : app.buttons["Paste"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 8) && paste.isHittable, app.debugDescription)
        paste.tap()
        let receipt = app.descendants(matching: .any).matching(identifier: "niv.qa.richPaste").firstMatch
        let digest = SHA256.hash(data: Data(sample.utf8)).map { String(format: "%02x", $0) }.joined()
        let expected = "received:\(digest):bold=4:italic=6"
        let accepted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", expected), object: receipt)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 10), .completed, receipt.debugDescription)
        XCTAssertEqual(field.value as? String, sample)
        shot("installed-system-rich-paste")
    }

    func testExplicitFileCopyFromMediaShelfDragsOriginalFileIntoHost() throws {
        continueAfterFailure = false
        let name = "Niv-Clipboard-QA.pdf"
        let bytes = Data("%PDF-1.7\nNiv selected file fixture\n%%EOF".utf8)
        openKeyboard(extraArguments: ["-nivFileDropProbe", "-nivSeedMediaFile"])
        let files = app.buttons["niv.media.files"].firstMatch
        XCTAssertTrue(files.waitForExistence(timeout: 10) && files.isHittable, app.debugDescription)
        files.tap()
        let grid = app.collectionViews["niv.media.files.grid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 10), app.debugDescription)
        let file = grid.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "niv.media.file.", name)
        ).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 10) && file.isHittable, app.debugDescription)
        file.tap()
        let offer = app.descendants(matching: .any).matching(identifier: "iikb.paste").firstMatch
        let receiver = app.descendants(matching: .any).matching(identifier: "niv.qa.fileDrop").firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 10) && offer.isHittable, app.debugDescription)
        XCTAssertTrue(receiver.waitForExistence(timeout: 10) && receiver.isHittable, app.debugDescription)
        shot("explicit-file-copy-before-drag")
        offer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.7, thenDragTo: receiver.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.25)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let accepted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "received:" + digest + ":name=" + name), object: receiver)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 15), .completed, receiver.debugDescription)
        XCTAssertEqual(app.textViews.firstMatch.value as? String, "")
        shot("explicit-file-copy-host-received")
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
            XCTAssertEqual(
                result, .completed,
                "Drag \(index + 1): receiver=\(receiver.value as Any), source=\(offer.value as Any)")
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
                result, .completed,
                "Data receipt and completed drop required: receiver=\(receiver.value as Any), source=\(offer.value as Any)"
            )
        }
    }
}
