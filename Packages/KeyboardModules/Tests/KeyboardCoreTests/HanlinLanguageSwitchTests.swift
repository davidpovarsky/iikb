import Testing

@testable import KeyboardCore

struct HanlinLanguageSwitchTests {
    @Test func distinctLanguageAndSystemKeys() {
        for device in DeviceClass.allCases {
            for language in [Language.english, .hebrew] {
                for layer in KeyboardLayer.allCases {
                    var settings = KeyboardSettings()
                    settings.languages = [language]
                    var context = LayoutContext(
                        device: device, layer: layer, showsGlobe: true,
                        screen: Size(width: device == .phone ? 390 : 834, height: 1194), settings: settings)
                    context.showsLanguageSwitch = true
                    let layout = Layouts.layout(for: context)
                    let keys = layout.keys.filter { $0.action == .switchLanguage }
                    #expect(keys.count == (layer == .letters ? 1 : 0))
                    #expect(layout.keys.filter { $0.action == .nextKeyboard }.count <= 1)
                    if let key = keys.first {
                        var faces = KeyFaceContext(
                            device: device, layer: layer, kind: .text,
                            shift: .off, returnKind: .default, returnEnabled: true)
                        faces.language = language
                        #expect(
                            KeyFace(key, trailing: false, context: faces).content
                                == .text(language == .hebrew ? (device == .phone ? "ABC" : "abc") : "אבג"))
                        #expect(key.text(shifted: false) == nil)
                    }
                }
            }
        }
    }

    /// An iPad's floating keyboard is 320 wide, where the iPhone's language key is too narrow for `ABC`.
    @Test func onlyTheFloatingKeyboardWidensTheLanguageKeyAndLimitsItsWords() {
        for language in [Language.english, .hebrew] {
            for (width, height, floats) in [
                (320.0, 1180.0, true), (375, 812, false), (402, 874, false), (440, 956, false), (874, 402, false),
            ] {
                var settings = KeyboardSettings()
                settings.languages = [language]
                let screen = Size(width: width, height: height)
                var context = LayoutContext(device: .phone, layer: .letters, screen: screen, settings: settings)
                context.showsLanguageSwitch = true
                let geometry = KeyboardGeometry(context, screen: screen, style: .ios27)
                let key = geometry.layout.keys.first { $0.action == .switchLanguage }
                #expect(key?.width == .pitch(floats ? 1.25 : 1.05), "\(width)")
                #expect(geometry.metrics.wordSizeLimit == (floats ? 15 : nil), "\(width)")
                #expect(geometry.metrics.labelSize == (width > height ? 15.5 : 18), "\(width)")
            }
        }
    }
}
