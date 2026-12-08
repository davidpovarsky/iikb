import Testing
@testable import KeyboardCore

struct NivPadParityTests {
    @Test func padLanguageLayersAndDictation() {
        for (device, width, height) in [(DeviceClass.compactPad, 744.0, 1133.0), (.pad, 820, 1180), (.largePad, 1024, 1366)] {
            for (w, h) in [(width, height), (height, width)] {
                for language in [Language.hebrew, .english] {
                    for layer in KeyboardLayer.allCases {
                        for enabled in [true, false] {
                            var settings = KeyboardSettings()
                            settings.languages = [language]
                            settings.dictationButton = enabled
                            var context = LayoutContext(device: device, layer: layer, showsGlobe: true,
                                screen: Size(width: w, height: h), settings: settings)
                            context.showsLanguageSwitch = true
                            let geometry = KeyboardGeometry(context, screen: Size(width: w, height: h), window: w, style: .ios27)
                            let keys = geometry.layout.keys
                            let row = geometry.grid.rows.last!
                            let actions = row.map { $0.key.action }
                            #expect(keys.filter { $0.action == .switchLanguage }.count == (layer == .letters ? 1 : 0))
                            #expect(keys.filter { $0.action == .nextKeyboard }.count == 1)
                            #expect(keys.filter { $0.action == .dictate }.count == (enabled ? 1 : 0))
                            if enabled, let space = actions.firstIndex(of: .space), space > 0 {
                                #expect(actions[space - 1] == .dictate)
                            }
                            #expect(actions.contains(.space))
                            #expect(actions.contains(.dismiss))
                            if layer != .letters {
                                #expect(actions.filter { $0 == .layer(.letters) }.count == 2)
                            }
                            for key in row {
                                #expect(key.frame.width > 0)
                                #expect(key.frame.x >= 0)
                                #expect(key.frame.x + key.frame.width <= w + 0.5)
                            }
                            for (a, b) in zip(row, row.dropFirst()) {
                                #expect(a.frame.x + a.frame.width <= b.frame.x + 0.5)
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func padDefaultArrowFacesFollowTypingLanguage() {
        for language in [Language.english, .hebrew] {
            var face = KeyFaceContext(device: .pad, layer: .letters, kind: .text, shift: .off,
                returnKind: .default, returnEnabled: true)
            face.language = language
            #expect(KeyFace(Key(.tab), trailing: false, context: face).content ==
                .symbol(language == .hebrew ? "arrow.left.to.line" : "arrow.right.to.line"))
            #expect(KeyFace(Key(.return), trailing: true, context: face).content ==
                .symbol(language == .hebrew ? "return.right" : "return.left"))
            #expect(KeyFace(Key(.dictate), trailing: false, context: face).content == .symbol("mic"))
        }
    }
}
