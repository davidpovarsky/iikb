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
        let handleRadius: CGFloat = 11
        let gap: CGFloat = 12
        let leading = files.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        let handle = leading.withOffset(CGVector(dx: -(gap + handleRadius), dy: 0))
        let cardInset: CGFloat = 16
        let rowPadding: CGFloat = 20
        XCTAssertEqual(handle.screenPoint.x, app.frame.minX + cardInset + rowPadding + handleRadius, accuracy: 2)
        XCTAssertEqual(files.frame.minX, photos.frame.minX, accuracy: 2)
        let distance = photos.frame.midY - files.frame.midY
        handle.press(forDuration: 0.2, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: distance)))

        let reordered = ["GIFs", "Transcripts", "Clipboard", "Files", "Photos"]
        checkOrder(reordered)
        app.terminate()
        openActions()
        checkOrder(reordered)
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
        let scroll = app.scrollViews.containing(NSPredicate(format: "label == %@", "GIFs")).element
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
