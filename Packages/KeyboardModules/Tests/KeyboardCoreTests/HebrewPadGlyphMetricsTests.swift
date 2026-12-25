import Testing

@testable import KeyboardCore

/// Apple's Hebrew keys, measured in the iOS 27.2 simulator. The 25pt this held before matched photos of an iPad only
/// because the letters drew in Arial Hebrew, which is smaller for its size than Apple's SF Hebrew.
struct HebrewPadGlyphMetricsTests {
    @Test func hebrewLettersAreApplesSizeOnEveryDevice() {
        let sizes: [(DeviceClass, Double, Double, Double)] = [
            (.phone, 320, 1180, 22), (.phone, 402, 874, 22), (.phone, 440, 956, 22), (.phone, 874, 402, 20),
            (.compactPad, 744, 1133, 22), (.compactPad, 1133, 744, 27), (.pad, 820, 1180, 22), (.pad, 1180, 820, 27),
            (.largePad, 1032, 1376, 22), (.largePad, 1376, 1032, 27),
        ]
        for (device, width, height, size) in sizes {
            let metrics = KeyboardMetrics.for(device, width: width, height: height, style: .ios27)
            for glyph in ["א", "ך", "׳"] {
                #expect(abs(metrics.letterSize(for: glyph) - size) < 0.001, "\(device) \(width)")
            }
            #expect(metrics.letterSize(for: "a") == metrics.letterSize)
        }
    }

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
            #expect(abs(metrics.letterSize(for: "א") - 22) < 0.001)
            #expect(abs(metrics.letterSize(for: "ך") - 22) < 0.001)
            #expect(metrics.letterSize(for: ",") == base.letterSize)
            #expect(metrics.letterSize(for: ".") == base.letterSize)
            #expect(metrics.letterSize(for: "3") == base.letterSize)
            #expect(metrics.secondarySize == 13.5)
            #expect(metrics.secondaryCapTop == (device == .pad ? 9.5 : 9))
            #expect(metrics.letterBaselineInset == 9.5)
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
            #expect(abs(geometry.metrics.letterSize(for: "ש") - 27) < 0.001)
            #expect(abs(geometry.metrics.secondarySize - 16.74) < 0.001)
            #expect(geometry.metrics.letterBaselineInset == (device == .pad ? 13.5 : 14))
            #expect(geometry.metrics.secondaryCapTop == (device == .pad ? 12 : 13.5))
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
                    if device == .pad || device == .compactPad, layout == .hebrew, layer == .letters {
                        continue
                    }
                    var context = LayoutContext(device: device, layer: layer)
                    context.letters = layout
                    context.languages = layout == .hebrew ? [.hebrew] : [.english]
                    let metrics = KeyboardMetrics.for(context, screen: screen, window: screen.width, style: .ios27)
                    let base = KeyboardMetrics.for(device, width: screen.width, height: screen.height, style: .ios27)
                    #expect(metrics.hebrewLetterScale == base.hebrewLetterScale)
                    #expect(metrics.letterSize == base.letterSize)
                    #expect(metrics.secondarySize == base.secondarySize)
                    #expect(metrics.secondaryCapTop == base.secondaryCapTop)
                    #expect(metrics.letterBaselineInset == base.letterBaselineInset)
                }
            }
        }
    }
}
