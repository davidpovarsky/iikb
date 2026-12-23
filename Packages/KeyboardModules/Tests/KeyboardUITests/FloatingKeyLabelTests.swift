import Testing
import UIKit

@testable import KeyboardCore
@testable import KeyboardUI

/// An iPad's floating keyboard lays out an iPhone's keys 320 wide, where `ABC` at Apple's 18pt ran past its key.
@MainActor
struct FloatingKeyLabelTests {
    private func geometry(_ width: Double, _ language: Language, _ layer: KeyboardLayer) -> KeyboardGeometry {
        var settings = KeyboardSettings()
        settings.languages = [language]
        let screen = Size(width: width, height: 1180)
        var context = LayoutContext(device: .phone, layer: layer, showsGlobe: true, screen: screen, settings: settings)
        context.showsLanguageSwitch = true
        return KeyboardGeometry(context, screen: screen, window: width, style: .ios27)
    }

    @Test func layerAndLanguageLabelsFitTheirKeysAtOneSize() throws {
        for theme in [ThemeName.apple, .standard] {
            for language in [Language.hebrew, .english] {
                for layer in KeyboardLayer.allCases {
                    let geometry = geometry(320, language, layer)
                    var faces = KeyFaceContext(
                        device: .phone, layer: layer, kind: .text, shift: .off, returnKind: .default,
                        returnEnabled: true)
                    faces.language = language
                    var sizes: Set<CGFloat> = []
                    for cell in geometry.grid.rows.joined() {
                        switch cell.key.action {
                        case .layer, .switchLanguage: break
                        default: continue
                        }
                        let face = KeyFace(cell.key, trailing: false, context: faces)
                        let view = KeyView(key: cell.key)
                        view.frame = CGRect(x: 0, y: 0, width: cell.frame.width, height: cell.frame.height)
                        view.theme = .named(theme, appearance: .automatic, dark: false, style: .ios27)
                        view.configure(face, metrics: geometry.metrics)
                        view.layoutIfNeeded()
                        let label = try #require(view.subviews.compactMap { $0 as? UILabel }.first { $0.text != nil })
                        #expect(label.frame.minX >= 2, "\(label.text ?? "") on \(theme) \(layer)")
                        #expect(label.frame.maxX <= view.bounds.width - 2, "\(label.text ?? "") on \(theme) \(layer)")
                        if layer == .letters { sizes.insert(label.font.pointSize) }
                    }
                    #expect(sizes.count == (layer == .letters ? 1 : 0))
                }
            }
        }
    }

    /// The language key of every upright iPhone width, whose `ABC` at 18 touched both of its edges.
    @Test func theLanguageKeyFitsItsWordOnEveryIPhone() throws {
        for width in [375.0, 393, 402, 440] {
            for theme in [ThemeName.apple, .standard] {
                for language in [Language.hebrew, .english] {
                    let geometry = geometry(width, language, .letters)
                    var faces = KeyFaceContext(
                        device: .phone, layer: .letters, kind: .text, shift: .off, returnKind: .default,
                        returnEnabled: true)
                    faces.language = language
                    let cell = try #require(
                        geometry.grid.rows.joined().first { $0.key.action == .switchLanguage })
                    let view = KeyView(key: cell.key)
                    view.frame = CGRect(x: 0, y: 0, width: cell.frame.width, height: cell.frame.height)
                    view.theme = .named(theme, appearance: .automatic, dark: false, style: .ios27)
                    view.configure(KeyFace(cell.key, trailing: false, context: faces), metrics: geometry.metrics)
                    view.layoutIfNeeded()
                    let label = try #require(view.subviews.compactMap { $0 as? UILabel }.first { $0.text != nil })
                    // Exactly 2 on the narrowest iPhone, which centering brings to 1.9999999999999982.
                    #expect(label.frame.minX >= 1.99, "\(label.text ?? "") on \(theme) \(width)")
                    #expect(label.frame.maxX <= view.bounds.width - 1.99, "\(label.text ?? "") on \(theme) \(width)")
                }
            }
        }
    }
}
