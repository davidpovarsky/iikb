import UIKit
import XCTest

final class NivActionOrderPhoneTests: XCTestCase {
    private let app = XCUIApplication()

    @MainActor
    func testFilesMovesAbovePhotosAndPersists() {
        continueAfterFailure = false
        XCTAssertEqual(UIDevice.current.userInterfaceIdiom, .phone)
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        defer { app.terminate() }

        openActions()
        checkOrder(["GIFs", "Transcripts", "Clipboard", "Photos", "Files"])
        let files = action("Files")
        let photos = action("Photos")
        let viewport = actionsScroll
        centerRows(files, photos, in: viewport)
        let cardInset: CGFloat = 16
        let rowPadding: CGFloat = 20
        let handleRadius: CGFloat = 11
        let leading = viewport.coordinate(withNormalizedOffset: .zero)
        let handleX = cardInset + rowPadding + handleRadius
        let source = leading.withOffset(CGVector(dx: handleX, dy: files.frame.midY - viewport.frame.minY))
        let target = leading.withOffset(CGVector(dx: handleX, dy: photos.frame.midY - viewport.frame.minY))
        capture("actions-before-files-drag")
        for (row, point) in [(files, source.screenPoint), (photos, target.screenPoint)] {
            XCTAssertEqual(row.frame.minX, viewport.frame.minX + cardInset, accuracy: 2)
            XCTAssertTrue(viewport.frame.contains(point) && row.frame.contains(point))
            XCTAssertLessThan(point.x + handleRadius, row.frame.midX)
        }
        let velocity = XCUIGestureVelocity(rawValue: 80)
        source.press(forDuration: 0.2, thenDragTo: target, withVelocity: velocity, thenHoldForDuration: 0.5)
        capture("actions-after-files-drag")

        let reordered = ["GIFs", "Transcripts", "Clipboard", "Files", "Photos"]
        checkOrder(reordered)
        app.terminate()
        openActions()
        checkOrder(reordered)
    }

    private func centerRows(_ files: XCUIElement, _ photos: XCUIElement, in scroll: XCUIElement) {
        let middle = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let viewport = scroll.frame.intersection(app.frame)
        let center = viewport.insetBy(dx: 0, dy: viewport.height / 4)
        let tabs = app.tabBars.element
        for step in 0...3 {
            let rows = files.frame.union(photos.frame)
            if center.contains(rows) && !tabs.frame.intersects(rows) && files.isHittable && photos.isHittable {
                return
            }
            let distance = min(viewport.height / 5, rows.midY - center.midY)
            guard step < 3, distance > 0 else { break }
            let end = middle.withOffset(CGVector(dx: 0, dy: -distance))
            middle.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        capture("actions-rows-obscured")
        XCTFail("Photos and Files must be fully visible in the center, clear of the tab bar")
    }

    private var actionsScroll: XCUIElement {
        app.scrollViews.containing(NSPredicate(format: "label == %@", "GIFs")).element
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func action(_ name: String) -> XCUIElement {
        app.switches.matching(NSPredicate(format: "label == %@", name)).element
    }

    private func openActions() {
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10) && settings.isHittable)
        settings.tap()
        let customKeys = app.buttons.matching(identifier: "customKeys").element
        XCTAssertTrue(customKeys.waitForExistence(timeout: 5) && customKeys.isHittable)
        customKeys.tap()
        let first = action("GIFs")
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let scroll = actionsScroll
        let middle = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let step = CGVector(dx: 0, dy: -scroll.frame.height / 5)
        for _ in 0..<6 where !action("Files").isHittable || !action("Photos").isHittable {
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(step))
        }
    }

    private func checkOrder(_ names: [String]) {
        let rows = names.map(action)
        for row in rows {
            XCTAssertTrue(row.isHittable, row.label)
            XCTAssertEqual(row.value as? String, "1", row.label)
        }
        for (upper, lower) in zip(rows, rows.dropFirst()) {
            XCTAssertLessThan(upper.frame.midY, lower.frame.midY, "\(upper.label) before \(lower.label)")
        }
    }
}
