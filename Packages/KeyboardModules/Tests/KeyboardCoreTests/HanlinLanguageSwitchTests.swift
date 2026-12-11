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
}
