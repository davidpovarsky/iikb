import XCTest

final class QuickTypeComparison: XCTestCase {
    func testApple() throws { try run("apple") }
    func testNiv() throws { try run("niv") }

    private func run(_ variant: String) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        let field = app.textViews["qa.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap()
        let niv = variant != "apple"
        func key(_ c: Character) -> XCUIElement {
            if niv { return app.keys.matching(identifier: "iikb." + (c == " " ? "space" : String(c))).firstMatch }
            if c == " " {
                return app.keys.matching(NSPredicate(format: "label == %@ OR label == %@", "space", " ")).firstMatch
            }
            return app.keys.matching(NSPredicate(format: "label == %@", String(c))).firstMatch
        }
        let language = app.keys.matching(identifier: "iikb.language").firstMatch
        if niv {
            if !language.waitForExistence(timeout: 4) {
                for _ in 0..<4 {
                    let globe = app.buttons.matching(identifier: "emoji").firstMatch
                    if !globe.exists { break }
                    print("GLOBE|\(variant)|\(globe.label)|\(globe.value ?? "")")
                    globe.tap()
                    if language.waitForExistence(timeout: 4) { break }
                }
            }
            XCTAssertTrue(language.waitForExistence(timeout: 10), app.debugDescription)
            if !key("ש").exists { language.tap() }
        }
        XCTAssertTrue(key("ש").waitForExistence(timeout: 12), app.debugDescription)
        if !niv {
            XCTAssertFalse(app.keys.matching(identifier: "iikb.ש").firstMatch.exists, "Niv instead of Apple")
        }
        if niv {
            let mode = app.descendants(matching: .any).matching(identifier: "iikb.hebrewPrediction").firstMatch
            XCTAssertTrue(mode.waitForExistence(timeout: 8), app.debugDescription)
            mode.tap()
            // The combined mode is the middle one of the three.
            let mixed = app.descendants(matching: .any).matching(identifier: "niv.mode.choices").firstMatch
            XCTAssertTrue(mixed.waitForExistence(timeout: 8), app.debugDescription)
            mixed.tap()
            print("MODE|niv|\(mode.value ?? "")")
            XCTAssertTrue(mixed.waitForNonExistence(timeout: 4))
        }
        func capture(_ sample: Sample, _ stage: String) {
            Thread.sleep(forTimeInterval: 0.25)
            let tree = app.debugDescription
            if stage == "typed"
                && (sample.id == "prefix-want" || sample.id == "next-morning" || sample.id == "typo-final"
                    || sample.id == "sentence2")
            {
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "\(variant)-\(sample.id)-\(stage)"
                shot.lifetime = .keepAlways
                add(shot)
            }
            print("BENCH_BEGIN|\(variant)|\(sample.id)|\(stage)|\(field.value ?? "")")
            for line in tree.split(separator: "\n") {
                if line.contains("Button,") || line.contains("iikb.suggestion.") || line.contains("Prediction")
                    || line.contains("prediction") || line.contains("Candidate") || line.contains("candidate")
                    || line.contains("TextView,")
                {
                    print(line)
                }
            }
            print("BENCH_END|\(variant)|\(sample.id)|\(stage)")
        }
        // Cache the actual letter-key centers from this installed keyboard, not assumed coordinates.
        let bounds = app.frame
        var points: [Character: XCUICoordinate] = [:]
        for c in Set(samples.flatMap { Array($0.typed) } + [" "]) {
            let k = key(c)
            XCTAssertTrue(k.exists, "missing initial key \(c)")
            let f = k.frame
            XCTAssertTrue(f.width > 0 && f.height > 0, "empty key \(c)")
            points[c] = app.coordinate(
                withNormalizedOffset: CGVector(
                    dx: (f.midX - bounds.minX) / bounds.width, dy: (f.midY - bounds.minY) / bounds.height))
        }
        for (i, sample) in samples.enumerated() {
            if i > 0 { app.buttons["qa.next"].tap() }
            if niv && !key("ש").waitForExistence(timeout: 3) {
                print("BENCH_INTERRUPTION|niv|\(sample.id)|keyboard_missing")
                for _ in 0..<5 where !key("ש").exists {
                    let globe = app.buttons.matching(identifier: "emoji").firstMatch
                    if globe.exists && globe.isHittable { globe.tap() }
                    if language.exists && !key("ש").exists { language.tap() }
                    _ = key("ש").waitForExistence(timeout: 3)
                }
                if key("ש").exists { print("BENCH_RECOVERED|niv|\(sample.id)") }
            }
            XCTAssertTrue(key("ש").waitForExistence(timeout: 8), app.debugDescription)
            XCTAssertEqual(field.value as? String ?? "", sample.context, "context \(sample.id)")
            for c in sample.typed {
                try XCTUnwrap(points[c]).tap()
            }
            capture(sample, "typed")
            if sample.kind == "typo" {
                try XCTUnwrap(points[" "]).tap()
                capture(sample, "committed")
            }
        }
        print("BENCH_PASS|\(variant)|\(samples.count)")
    }
}
