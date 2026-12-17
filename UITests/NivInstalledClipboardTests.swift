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

    private func installedFullAccessSwitch() -> XCUIElement {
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
        return full
    }

    private func enableKeyboard() {
        let full = installedFullAccessSwitch()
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
                // Settings can resume the keyboard detail instead of the app's permissions page.
                // Follow the system back buttons only while neither destination is available.
                let apps = settings.buttons["com.apple.settings.apps"].firstMatch
                let back = settings.navigationBars.buttons["BackButton"].firstMatch
                for _ in 0..<6 {
                    if paste.exists || apps.exists { break }
                    guard back.exists && back.isHittable else { break }
                    back.tap()
                }
                if !paste.exists {
                    tapVisible(apps, in: settings)
                    let niv = settings.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "Niv"))
                        .firstMatch
                    tapVisible(niv, in: settings)
                }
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

    #if targetEnvironment(simulator)
    private func selectKeyboard(_ name: String) {
        let globe = element("Next keyboard", in: app)
        XCTAssertTrue(globe.waitForExistence(timeout: 5) && globe.isHittable, app.debugDescription)
        globe.press(forDuration: 1)
        let choice = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH[c] %@", name)
        ).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5) && choice.isHittable, app.debugDescription)
        choice.tap()
    }

    func testInstalledKeyboardWithoutFullAccessSwitchesToEnglishAndBack() {
        continueAfterFailure = false
        let full = installedFullAccessSwitch()
        if full.value as? String == "1" {
            full.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        }
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: full)
        XCTAssertEqual(XCTWaiter.wait(for: [off], timeout: 8), .completed, settings.debugDescription)
        XCTAssertEqual(full.value as? String, "0")
        let access = XCTAttachment(screenshot: settings.screenshot())
        access.name = "installed-full-access-off"
        access.lifetime = .keepAlways
        add(access)

        openKeyboard()
        let space = app.keys.matching(identifier: "iikb.space").firstMatch
        XCTAssertTrue(space.isHittable, app.debugDescription)
        shot("installed-full-access-off-before-switch")
        selectKeyboard("English (US)")
        XCTAssertTrue(space.waitForNonExistence(timeout: 8), app.debugDescription)
        let letter = app.keyboards.firstMatch.keys.matching(NSPredicate(format: "label ==[c] 'a'")).firstMatch
        XCTAssertTrue(letter.waitForExistence(timeout: 8) && letter.isHittable, app.debugDescription)
        XCTAssertFalse(space.exists)
        letter.tap()
        let field = app.textViews.firstMatch
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value ==[c] 'a'"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 8), .completed, field.debugDescription)
        XCTAssertFalse(space.exists)
        shot("installed-system-english-keyboard")

        selectKeyboard("Niv")
        XCTAssertTrue(space.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(space.isHittable, app.debugDescription)
        XCTAssertEqual((field.value as? String)?.lowercased(), "a")
        shot("installed-full-access-off-after-switch")
    }
    #endif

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

    private struct PhotoFixture: Decodable {
        let assetID: String
        let type: String
        let name: String
        let digest: String
        let bytes: Int
    }

    private struct PhotoRepresentation: Decodable {
        let digest: String
        let bytes: Int
        let type: String
        let name: String?
    }

    private struct PhotoReceipt: Decodable {
        let count: Int
        let type: String
        let name: String
        let registeredTypes: [String]
        let representations: [String: PhotoRepresentation]
    }

    private func seedGalleryFixtures() throws -> [PhotoFixture] {
        app.terminate()
        app.launchArguments = [
            "-iikbFocus", "NO", "-nivSeedPhotoFixtures", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let allowNames = ["Allow Full Access", "Allow Access to All Photos", "Allow All Photos"]
        let allow = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@", allowNames)).firstMatch
        let inApp = app.alerts.buttons.matching(NSPredicate(format: "label IN %@", allowNames)).firstMatch
        if allow.waitForExistence(timeout: 3) {
            allow.tap()
        } else if inApp.exists {
            inApp.tap()
        }
        let receipt = app.descendants(matching: .any).matching(identifier: "niv.qa.photoFixtures").firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 10), app.debugDescription)
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@ OR value BEGINSWITH %@", "ready:", "failed:"),
            object: receipt)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed, app.debugDescription)
        let value = try XCTUnwrap(receipt.value as? String)
        XCTAssertTrue(value.hasPrefix("ready:"), value + "\n" + springboard.debugDescription)
        guard value.hasPrefix("ready:") else { throw CocoaError(.fileReadUnknown) }
        let json = Data(value.dropFirst("ready:".count).utf8)
        let attachment = XCTAttachment(data: json, uniformTypeIdentifier: UTType.json.identifier)
        attachment.name = "direct-gallery-original-resource-receipts"
        attachment.lifetime = .keepAlways
        add(attachment)
        let fixtures = try JSONDecoder().decode([PhotoFixture].self, from: json)
        XCTAssertEqual(fixtures.count, 3)
        XCTAssertEqual(
            Set(fixtures.map(\.type)), Set([UTType.png.identifier, UTType.jpeg.identifier, UTType.heic.identifier]))
        XCTAssertEqual(Set(fixtures.map(\.assetID)).count, 3)
        for fixture in fixtures {
            XCTAssertFalse(fixture.assetID.isEmpty)
            XCTAssertFalse(fixture.name.isEmpty)
            XCTAssertEqual(fixture.digest.count, 64)
            XCTAssertGreaterThan(fixture.bytes, 0)
        }
        return fixtures
    }

    private func directGalleryCell(_ fixture: PhotoFixture) -> XCUIElement {
        let grid = app.descendants(matching: .any).matching(identifier: "niv.media.photos.grid").firstMatch
        if !grid.exists {
            let photos = app.buttons["niv.media.photos"].firstMatch
            XCTAssertTrue(photos.waitForExistence(timeout: 10) && photos.isHittable, app.debugDescription)
            photos.tap()
        }
        XCTAssertTrue(grid.waitForExistence(timeout: 10), app.debugDescription)
        let cell = grid.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND value == %@", "niv.media.photo.", fixture.assetID)
        ).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10) && cell.isHittable, app.debugDescription)
        XCTAssertEqual(cell.value as? String, fixture.assetID)
        return cell
    }

    private func directDrag(from source: XCUIElement, to receiver: XCUIElement) {
        XCTAssertTrue(source.isHittable && receiver.isHittable, app.debugDescription)
        source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.7, thenDragTo: receiver.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.25)
    }

    private func verifyDirectPhoto(
        _ fixture: PhotoFixture, from cell: XCUIElement, to receiver: XCUIElement, count: Int,
        pasteboardGeneration: Int
    ) throws {
        directDrag(from: cell, to: receiver)
        let prefix = "received:" + String(count) + ":"
        let accepted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@", prefix), object: receiver)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 15), .completed, receiver.debugDescription)
        let value = try XCTUnwrap(receiver.value as? String)
        XCTAssertTrue(value.hasPrefix(prefix), value)
        guard value.hasPrefix(prefix) else { throw CocoaError(.fileReadUnknown) }
        let receipt = try JSONDecoder().decode(PhotoReceipt.self, from: Data(value.dropFirst(prefix.count).utf8))
        XCTAssertEqual(receipt.count, count)
        XCTAssertEqual(receipt.type, fixture.type)
        XCTAssertEqual(receipt.name, fixture.name)
        XCTAssertTrue(receipt.registeredTypes.contains(fixture.type))
        XCTAssertTrue(receipt.registeredTypes.contains(UTType.image.identifier))
        XCTAssertEqual(
            Set(receipt.representations.keys), Set(["concreteData", "imageData", "concreteFile", "imageFile"]))
        for (key, representation) in receipt.representations {
            XCTAssertEqual(representation.digest, fixture.digest, key)
            XCTAssertEqual(representation.bytes, fixture.bytes, key)
            XCTAssertEqual(representation.type, fixture.type, key)
            if key.hasSuffix("File") {
                XCTAssertEqual(representation.name, fixture.name, key)
            } else {
                XCTAssertNil(representation.name, key)
            }
        }
        XCTAssertEqual(UIPasteboard.general.changeCount, pasteboardGeneration)
        XCTAssertEqual(app.textViews.firstMatch.value as? String, "")
    }

    func testDirectFileCellDragPreservesOriginalFileWithoutCopying() throws {
        continueAfterFailure = false
        let name = "Niv-Clipboard-QA.pdf"
        let bytes = Data("%PDF-1.7\nNiv selected file fixture\n%%EOF".utf8)
        UIPasteboard.general.string = "Direct file drag must preserve this clipboard"
        let generation = UIPasteboard.general.changeCount
        openKeyboard(extraArguments: ["-nivFileDropProbe", "-nivSeedMediaFile"])
        let files = app.buttons["niv.media.files"].firstMatch
        XCTAssertTrue(files.waitForExistence(timeout: 10) && files.isHittable, app.debugDescription)
        files.tap()
        let grid = app.collectionViews["niv.media.files.grid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 10), app.debugDescription)
        let file = grid.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "niv.media.file.", name)
        ).firstMatch
        let receiver = app.descendants(matching: .any).matching(identifier: "niv.qa.fileDrop").firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 10) && file.isHittable, app.debugDescription)
        XCTAssertTrue(receiver.waitForExistence(timeout: 10) && receiver.isHittable, app.debugDescription)
        XCTAssertEqual(UIPasteboard.general.changeCount, generation)
        shot("direct-file-cell-before-drag")
        directDrag(from: file, to: receiver)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let accepted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "received:" + digest + ":name=" + name), object: receiver)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 15), .completed, receiver.debugDescription)
        XCTAssertEqual(UIPasteboard.general.changeCount, generation)
        XCTAssertEqual(app.textViews.firstMatch.value as? String, "")
        shot("direct-file-cell-host-received")
    }

    func testActualGalleryPNGJPEGHEICDragPreservesAllOriginalRepresentations() throws {
        continueAfterFailure = false
        let fixtures = try seedGalleryFixtures()
        let ordered = try [UTType.png, .jpeg, .heic].map { type in
            try XCTUnwrap(fixtures.first { $0.type == type.identifier })
        }
        for (index, fixture) in ordered.enumerated() {
            UIPasteboard.general.string = "Direct gallery clipboard guard " + fixture.type
            let generation = UIPasteboard.general.changeCount
            openKeyboard(extraArguments: ["-nivDirectPhotoDropProbe", "-nivPhotoDropType", fixture.type])
            var cell = directGalleryCell(fixture)
            let receiver = app.descendants(matching: .any).matching(identifier: "niv.qa.directPhotoDrop").firstMatch
            XCTAssertTrue(receiver.waitForExistence(timeout: 10) && receiver.isHittable, app.debugDescription)
            shot("direct-gallery-before-" + String(index))
            try verifyDirectPhoto(fixture, from: cell, to: receiver, count: 1, pasteboardGeneration: generation)
            if index == 0 {
                if !cell.isHittable {
                    app.textViews.firstMatch.tap()
                    XCTAssertTrue(app.showsIikb(relaunching: false), app.debugDescription)
                    cell = directGalleryCell(fixture)
                }
                try verifyDirectPhoto(fixture, from: cell, to: receiver, count: 2, pasteboardGeneration: generation)
            }
            shot("direct-gallery-received-" + String(index))
        }
        let again = try XCTUnwrap(ordered.first)
        let generation = UIPasteboard.general.changeCount
        openKeyboard(extraArguments: ["-nivDirectPhotoDropProbe", "-nivPhotoDropType", again.type])
        let cell = directGalleryCell(again)
        let receiver = app.descendants(matching: .any).matching(identifier: "niv.qa.directPhotoDrop").firstMatch
        XCTAssertTrue(receiver.waitForExistence(timeout: 10) && receiver.isHittable, app.debugDescription)
        try verifyDirectPhoto(again, from: cell, to: receiver, count: 1, pasteboardGeneration: generation)
        shot("direct-gallery-original-asset-after-relaunch")
    }

    func testActualGalleryRejectedDropDoesNotCopyOrType() throws {
        continueAfterFailure = false
        let fixtures = try seedGalleryFixtures()
        let fixture = try XCTUnwrap(fixtures.first { $0.type == UTType.png.identifier })
        UIPasteboard.general.string = "Rejected gallery drag must preserve this clipboard"
        let generation = UIPasteboard.general.changeCount
        openKeyboard(extraArguments: [
            "-nivDirectPhotoDropProbe", "-nivPhotoDropType", fixture.type, "-nivRejectPhotoDrop",
        ])
        let cell = directGalleryCell(fixture)
        let receiver = app.descendants(matching: .any).matching(identifier: "niv.qa.directPhotoDrop").firstMatch
        XCTAssertTrue(receiver.waitForExistence(timeout: 10) && receiver.isHittable, app.debugDescription)
        directDrag(from: cell, to: receiver)
        let rejected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "rejected:" + fixture.type), object: receiver)
        XCTAssertEqual(XCTWaiter.wait(for: [rejected], timeout: 10), .completed, receiver.debugDescription)
        XCTAssertEqual(UIPasteboard.general.changeCount, generation)
        XCTAssertEqual(app.textViews.firstMatch.value as? String, "")
        shot("direct-gallery-rejected-without-copy")
    }

    private func clipboardCard(preview: String) -> XCUIElement {
        let tool = app.buttons["iikb.tool.clipboard"].firstMatch
        XCTAssertTrue(tool.waitForExistence(timeout: 10) && tool.isHittable, app.debugDescription)
        tool.tap()
        let list = app.collectionViews["iikb.clipboard"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), app.debugDescription)
        let card = list.descendants(matching: .any).matching(identifier: "iikb.clip." + String(preview.prefix(40)))
            .firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10) && card.isHittable, app.debugDescription)
        return card
    }

    func testDirectClipboardTextAndURLCardsDragIntoHostWithoutCopying() throws {
        continueAfterFailure = false
        let token = String(UUID().uuidString.prefix(8))
        let samples = ["Direct " + token + " שלום English", "https://example.com/direct/" + token]
        for (index, sample) in samples.enumerated() {
            if index == 0 {
                UIPasteboard.general.string = sample
            } else {
                UIPasteboard.general.url = try XCTUnwrap(URL(string: sample))
            }
            let generation = UIPasteboard.general.changeCount
            openKeyboard()
            let field = app.textViews.firstMatch
            let card = clipboardCard(preview: sample)
            XCTAssertEqual(field.value as? String, "")
            XCTAssertEqual(UIPasteboard.general.changeCount, generation)
            shot("direct-clipboard-before-" + String(index))
            directDrag(from: card, to: field)
            let accepted = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", sample), object: field)
            XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 10), .completed, field.debugDescription)
            XCTAssertEqual(UIPasteboard.general.changeCount, generation)
            shot("direct-clipboard-received-" + String(index))
        }
    }

    func testDirectClipboardRichCardDropsFormattingWithoutCopying() throws {
        continueAfterFailure = false
        let sample = "Bold italic " + String(UUID().uuidString.prefix(8)) + " שלום"
        let styled = NSMutableAttributedString(string: sample, attributes: [.font: UIFont.systemFont(ofSize: 17)])
        styled.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 17), range: NSRange(location: 0, length: 4))
        styled.addAttribute(.font, value: UIFont.italicSystemFont(ofSize: 17), range: NSRange(location: 5, length: 6))
        let rtf = try styled.data(
            from: NSRange(location: 0, length: styled.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: sample, UTType.rtf.identifier: rtf]])
        let generation = UIPasteboard.general.changeCount
        openKeyboard(extraArguments: ["-nivRichPasteProbe"])
        let field = app.textViews.firstMatch
        let card = clipboardCard(preview: sample)
        XCTAssertEqual(field.value as? String, "")
        shot("direct-clipboard-rich-before-drag")
        directDrag(from: card, to: field)
        let receipt = app.descendants(matching: .any).matching(identifier: "niv.qa.richPaste").firstMatch
        let digest = SHA256.hash(data: Data(sample.utf8)).map { String(format: "%02x", $0) }.joined()
        let accepted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "received:\(digest):bold=4:italic=6"), object: receipt)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 10), .completed, receipt.debugDescription)
        XCTAssertEqual(field.value as? String, sample)
        XCTAssertEqual(UIPasteboard.general.changeCount, generation)
        XCTAssertEqual(UIPasteboard.general.data(forPasteboardType: UTType.rtf.identifier), rtf)
        shot("direct-clipboard-rich-host-received")
    }

    private struct ClipboardFixture {
        let preview: String
        let items: [[String: Data]]
        let attachmentName: String
        let attachmentData: Data
    }

    private struct ClipboardReadReceipt: Decodable {
        let type: String
        let data: Data
        let digest: String
        let bytes: Int
    }

    private struct ClipboardItemReceipt: Decodable {
        let registeredTypes: [String]
        let name: String?
        let representations: [String: ClipboardReadReceipt]
    }

    private struct ClipboardDropReceipt: Decodable {
        let count: Int
        let items: [ClipboardItemReceipt]
    }

    private func clipboardRichFixture() throws -> ClipboardFixture {
        let token = String(UUID().uuidString.prefix(8))
        let preview = "Direct multi " + token + " שלום"
        let second = "RTFD second " + token + " עברית English "
        let attachmentName = "Niv-RTFD-" + token + ".txt"
        let attachmentData = Data(("Original attachment " + token + "\nשלום bytes").utf8)
        let wrapper = FileWrapper(regularFileWithContents: attachmentData)
        wrapper.preferredFilename = attachmentName
        let attachment = NSTextAttachment()
        attachment.fileWrapper = wrapper
        let styled = NSMutableAttributedString(string: second, attributes: [.font: UIFont.systemFont(ofSize: 17)])
        styled.append(NSAttributedString(attachment: attachment))
        let rtfd = try styled.data(
            from: NSRange(location: 0, length: styled.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        let html = Data(
            ("<!doctype html><html><head><meta charset=\"utf-8\"></head>"
                + "<body><strong>" + preview + "</strong><p>Original HTML " + token + "</p></body></html>").utf8)
        let fixture = ClipboardFixture(
            preview: preview,
            items: [
                [
                    UTType.utf8PlainText.identifier: Data(preview.utf8), UTType.html.identifier: html,
                    "com.niv.qa.multi-first": Data([0x00, 0xFF, 0x01]) + Data(token.utf8),
                ],
                [
                    UTType.utf8PlainText.identifier: Data(styled.string.utf8), UTType.flatRTFD.identifier: rtfd,
                    "com.niv.qa.multi-second": Data(token.utf8) + Data([0xFE, 0x00, 0x02]),
                ],
            ],
            attachmentName: attachmentName, attachmentData: attachmentData)
        XCTAssertFalse(rtfd.isEmpty)
        XCTAssertLessThan(fixture.items.flatMap(\.values).reduce(0) { $0 + $1.count }, 64 * 1024)
        try verifyClipboardAttachment(rtfd, fixture: fixture)
        return fixture
    }

    private func verifyClipboardAttachment(_ data: Data, fixture: ClipboardFixture) throws {
        let content = try NSAttributedString(
            data: data, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
        var attachments: [NSTextAttachment] = []
        content.enumerateAttribute(.attachment, in: NSRange(location: 0, length: content.length)) { value, _, _ in
            if let attachment = value as? NSTextAttachment { attachments.append(attachment) }
        }
        XCTAssertEqual(attachments.count, 1)
        let wrapper = try XCTUnwrap(attachments.first?.fileWrapper)
        XCTAssertTrue(wrapper.isRegularFile)
        XCTAssertEqual(wrapper.preferredFilename, fixture.attachmentName)
        XCTAssertEqual(wrapper.regularFileContents, fixture.attachmentData)
    }

    // UIPasteboard serializes HTML as a fresh TXT.rtf file on each RTFD read.
    // Confirm the timestamp independently with another read from the same generation.
    // Explicitly supplied representations never enter this path.
    private func generatedHTMLRTFD(_ original: Data, received: Data, since start: UInt32) throws -> Data {
        let again = try XCTUnwrap(UIPasteboard.general.data(
            forPasteboardType: UTType.flatRTFD.identifier, inItemSet: IndexSet(integer: 0))?.first)
        let end = UInt32(Date().timeIntervalSince1970)
        let marker = Data("TXT.rtf".utf8) + Data([16, 0, 0, 0])
        let offset = try XCTUnwrap(original.range(of: marker, options: .backwards)).upperBound
        guard offset + 16 == original.count, received.count == original.count, again.count == original.count
        else { throw CocoaError(.fileReadCorruptFile) }
        func timestamp(_ data: Data) -> UInt32 {
            data[offset..<(offset + 4)].reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
        let first = timestamp(original)
        let captured = timestamp(received)
        let last = timestamp(again)
        XCTAssertLessThanOrEqual(start, first)
        XCTAssertLessThanOrEqual(first, captured)
        XCTAssertLessThanOrEqual(captured, last)
        XCTAssertLessThanOrEqual(last, end)
        func serialized(at second: UInt32) -> Data {
            var expected = original
            withUnsafeBytes(of: second.littleEndian) { expected.replaceSubrange(offset..<(offset + 4), with: $0) }
            return expected
        }
        XCTAssertEqual(again, serialized(at: last))
        let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [.documentType: NSAttributedString.DocumentType.rtfd]
        let before = try NSAttributedString(data: original, options: options, documentAttributes: nil)
        let after = try NSAttributedString(data: received, options: options, documentAttributes: nil)
        XCTAssertTrue(before.isEqual(to: after))
        print("Generated RTFD seconds: \(first), \(captured), \(last)")
        return serialized(at: captured)
    }

    private func directClipboardReceipt(
        for items: [[String: Data]], from card: XCUIElement, pasteboardGeneration: Int,
        generatedHTMLSince: UInt32? = nil
    ) throws -> ClipboardDropReceipt {
        let field = app.textViews.firstMatch
        let receiver = app.descendants(matching: .any).matching(identifier: "niv.qa.directClipboardDrop").firstMatch
        XCTAssertTrue(receiver.waitForExistence(timeout: 10) && receiver.isHittable, app.debugDescription)
        XCTAssertEqual(field.value as? String, "")
        XCTAssertEqual(UIPasteboard.general.changeCount, pasteboardGeneration)
        directDrag(from: card, to: receiver)
        let prefix = "received:1:"
        let accepted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@", prefix), object: receiver)
        XCTAssertEqual(XCTWaiter.wait(for: [accepted], timeout: 15), .completed, receiver.debugDescription)
        let value = try XCTUnwrap(receiver.value as? String)
        XCTAssertTrue(value.hasPrefix(prefix), value)
        guard value.hasPrefix(prefix) else { throw CocoaError(.fileReadUnknown) }
        let receipt = try JSONDecoder().decode(
            ClipboardDropReceipt.self, from: Data(value.dropFirst(prefix.count).utf8))
        XCTAssertEqual(receipt.count, 1)
        XCTAssertEqual(receipt.items.count, items.count)
        guard receipt.items.count == items.count else { throw CocoaError(.fileReadCorruptFile) }
        for (index, expected) in items.enumerated() {
            let actual = receipt.items[index]
            XCTAssertEqual(Set(actual.registeredTypes), Set(expected.keys), "Item \(index)")
            XCTAssertEqual(actual.registeredTypes.count, expected.count, "Item \(index)")
            XCTAssertNil(actual.name, "Data-only item \(index) has no original filename")
            XCTAssertEqual(Set(actual.representations.keys), Set(expected.keys), "Item \(index)")
            for (type, original) in expected {
                let loaded = try XCTUnwrap(actual.representations[type])
                XCTAssertEqual(loaded.type, type)
                let bytes: Data
                if let start = generatedHTMLSince, type == UTType.flatRTFD.identifier, original != loaded.data {
                    bytes = try generatedHTMLRTFD(original, received: loaded.data, since: start)
                } else {
                    bytes = original
                }
                XCTAssertEqual(loaded.data, bytes, "Item \(index), \(type)")
                XCTAssertEqual(loaded.bytes, bytes.count, "Item \(index), \(type)")
                XCTAssertEqual(
                    loaded.digest, SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
                    "Item \(index), \(type)")
            }
        }
        return receipt
    }

    private func verifyDirectClipboard(
        _ fixture: ClipboardFixture, from card: XCUIElement, pasteboardGeneration: Int
    ) throws {
        let field = app.textViews.firstMatch
        let receipt = try directClipboardReceipt(
            for: fixture.items, from: card, pasteboardGeneration: pasteboardGeneration)
        let rtfd = try XCTUnwrap(receipt.items[1].representations[UTType.flatRTFD.identifier]?.data)
        try verifyClipboardAttachment(rtfd, fixture: fixture)
        XCTAssertEqual(field.value as? String, "")
        XCTAssertEqual(UIPasteboard.general.changeCount, pasteboardGeneration)
    }

    func testInstalledFormattedPasteOfferDragsHTMLPlainTextAndCustomData() throws {
        try verifyInstalledHTMLDrag(materializeGeneratedTypes: false)
    }

    func testInstalledHTMLDragWithAllRepresentationsMaterialized() throws {
        try verifyInstalledHTMLDrag(materializeGeneratedTypes: true)
    }

    private func verifyInstalledHTMLDrag(materializeGeneratedTypes: Bool) throws {
        continueAfterFailure = false
        let sample = "Niv שלום " + UUID().uuidString
        let item = [
            UTType.utf8PlainText.identifier: Data(sample.utf8),
            UTType.html.identifier: Data(("<meta charset=\"utf-8\"><b>" + sample + "</b>").utf8),
            "com.niv.qa.mention": Data([0x00, 0xFF, 0x01]) + Data(sample.utf8),
        ]
        let start = UInt32(Date().timeIntervalSince1970)
        UIPasteboard.general.setItems([item.mapValues { $0 as Any }], options: [.localOnly: true])
        var generation = UIPasteboard.general.changeCount
        // UIKit can publish additional representations when HTML is written.
        // Check the original fixture independently, then require a byte-exact drop of every published type.
        let published = try XCTUnwrap(UIPasteboard.general.types(forItemSet: nil))
        XCTAssertEqual(published.count, 1)
        let types = try XCTUnwrap(published.first)
        print("Niv HTML fixture published types: \(types.sorted()) epoch: \(Int(Date().timeIntervalSince1970))")
        var source = [String: Data]()
        for type in types {
            source[type] = try XCTUnwrap(
                UIPasteboard.general.data(forPasteboardType: type, inItemSet: IndexSet(integer: 0))?.first)
        }
        XCTAssertEqual(source.count, types.count)
        for (type, bytes) in item {
            XCTAssertEqual(source[type], bytes, type)
        }
        XCTAssertEqual(UIPasteboard.general.changeCount, generation)
        if materializeGeneratedTypes {
            UIPasteboard.general.setItems([source.mapValues { $0 as Any }], options: [.localOnly: true])
            generation = UIPasteboard.general.changeCount
            for (type, bytes) in source {
                XCTAssertEqual(UIPasteboard.general.data(forPasteboardType: type), bytes, type)
            }
        }
        XCTAssertEqual(UIPasteboard.general.changeCount, generation)
        openKeyboard(extraArguments: ["-nivDirectClipboardDropProbe"])
        let offer = app.descendants(matching: .any).matching(identifier: "iikb.paste").firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 8) && offer.isHittable, app.debugDescription)
        shot("installed-formatted-paste-offer")
        let generated = !materializeGeneratedTypes && item[UTType.flatRTFD.identifier] == nil
        _ = try directClipboardReceipt(
            for: [source], from: offer, pasteboardGeneration: generation,
            generatedHTMLSince: generated ? start : nil)
        XCTAssertEqual(app.textViews.firstMatch.value as? String, "")
        XCTAssertEqual(UIPasteboard.general.changeCount, generation)
        for (type, bytes) in item {
            XCTAssertEqual(UIPasteboard.general.data(forPasteboardType: type), bytes, type)
        }
        shot("installed-formatted-paste-offer-originals-received")
    }

    func testDirectClipboardMultipleItemsPreserveHTMLAndRTFDRepresentations() throws {
        continueAfterFailure = false
        let fixture = try clipboardRichFixture()
        UIPasteboard.general.setItems(fixture.items.map { $0.mapValues { $0 as Any } }, options: [.localOnly: true])
        let generation = UIPasteboard.general.changeCount
        openKeyboard(extraArguments: ["-nivDirectClipboardDropProbe"])
        let card = clipboardCard(preview: fixture.preview)
        shot("direct-multi-clipboard-before-drag")
        try verifyDirectClipboard(fixture, from: card, pasteboardGeneration: generation)
        shot("direct-multi-clipboard-all-representations-received")
    }

    func testDirectClipboardRichHistorySurvivesReplacementAndRelaunchWithoutCopying() throws {
        continueAfterFailure = false
        let fixture = try clipboardRichFixture()
        UIPasteboard.general.setItems(fixture.items.map { $0.mapValues { $0 as Any } }, options: [.localOnly: true])
        openKeyboard(extraArguments: ["-nivDirectClipboardDropProbe"])
        _ = clipboardCard(preview: fixture.preview)
        app.terminate()
        let unrelated = "Unrelated clipboard " + UUID().uuidString
        UIPasteboard.general.string = unrelated
        let generation = UIPasteboard.general.changeCount
        openKeyboard(extraArguments: ["-nivDirectClipboardDropProbe"])
        let card = clipboardCard(preview: fixture.preview)
        XCTAssertEqual(UIPasteboard.general.string, unrelated)
        shot("direct-rich-history-after-clipboard-replacement")
        try verifyDirectClipboard(fixture, from: card, pasteboardGeneration: generation)
        XCTAssertEqual(UIPasteboard.general.string, unrelated)
        shot("direct-rich-history-original-representations-received")
    }
}
