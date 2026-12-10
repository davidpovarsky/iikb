import Testing

@testable import KeyboardCore

struct HebrewPadGlyphMetricsTests {
    @Test func hebrewFlickLettersMatchMeasuredPortraitTypography() {
        for (device, screen) in [
            (DeviceClass.pad, Size(width: 820, height: 1180)),
            (.compactPad, Size(width: 744, height: 1133)),
        ] {
            var context = LayoutContext(device: device, layer: .letters)
            context.letters = .hebrew
            context.languages = [.hebrew, .english]
            let metrics = KeyboardMetrics.for(context, screen: screen, window: screen.width, style: .ios27)
            let base = KeyboardMetrics.for(device, width: screen.width, height: screen.height, style: .ios27)
            #expect(abs(metrics.letterSize(for: "א") - 25) < 0.001)
            #expect(abs(metrics.letterSize(for: "ך") - 25) < 0.001)
            #expect(metrics.letterSize(for: ",") == base.letterSize)
            #expect(metrics.letterSize(for: ".") == base.letterSize)
            #expect(metrics.letterSize(for: "3") == base.letterSize)
            #expect(metrics.secondarySize == 13.5)
            #expect(metrics.secondaryCapTop == 10)
            #expect(metrics.letterBaselineInset == 9)
            #expect(metrics.grid.keyHeight == base.grid.keyHeight)
            #expect(metrics.pairSize == base.pairSize)
        }
    }

    @Test func landscapeScalesCalibrationWithoutChangingTouchGeometry() {
        for (device, screen) in [
            (DeviceClass.pad, Size(width: 1180, height: 820)),
            (.compactPad, Size(width: 1133, height: 744)),
        ] {
            var context = LayoutContext(device: device, layer: .letters, isLandscape: true)
            context.letters = .hebrew
            context.languages = [.hebrew]
            let geometry = KeyboardGeometry(context, screen: screen, style: .ios27)
            let base = KeyboardMetrics.for(device, width: screen.width, height: screen.height, style: .ios27)
            #expect(abs(geometry.metrics.letterSize(for: "ש") - 31) < 0.001)
            #expect(abs(geometry.metrics.secondarySize - 16.74) < 0.001)
            #expect(abs(geometry.metrics.letterBaselineInset - 14.36) < 0.001)
            #expect(abs(geometry.metrics.secondaryCapTop - 14.38) < 0.001)
            #expect(geometry.metrics.grid.keyHeight == base.grid.keyHeight)
            #expect(geometry.metrics.pairBaselineRatio == base.pairBaselineRatio)
            let typed = geometry.layout.rows.flatMap { $0 }.compactMap { item -> Key? in
                guard case .key(let key) = item else { return nil }
                return key
            }
            #expect(typed.first { $0.action == .character("ק") }?.text(shifted: false, flicked: true) == "3")
        }
    }

    @Test func otherLayoutsRetainExistingTypeMetrics() {
        for (device, screen) in [
            (DeviceClass.pad, Size(width: 820, height: 1180)),
            (.compactPad, Size(width: 744, height: 1133)),
            (.largePad, Size(width: 1032, height: 1376)),
            (.phone, Size(width: 402, height: 874)),
        ] {
            for layout in [LetterLayout.hebrew, .qwerty] {
                for layer in KeyboardLayer.allCases {
                    if (device == .pad || device == .compactPad), layout == .hebrew, layer == .letters {
                        continue
                    }
                    var context = LayoutContext(device: device, layer: layer)
                    context.letters = layout
                    context.languages = layout == .hebrew ? [.hebrew] : [.english]
                    let metrics = KeyboardMetrics.for(context, screen: screen, window: screen.width, style: .ios27)
                    let base = KeyboardMetrics.for(device, width: screen.width, height: screen.height, style: .ios27)
                    #expect(metrics.hebrewLetterScale == 1)
                    #expect(metrics.letterSize == base.letterSize)
                    #expect(metrics.secondarySize == base.secondarySize)
                    #expect(metrics.secondaryCapTop == base.secondaryCapTop)
                    #expect(metrics.letterBaselineInset == base.letterBaselineInset)
                }
            }
        }
    }
}
