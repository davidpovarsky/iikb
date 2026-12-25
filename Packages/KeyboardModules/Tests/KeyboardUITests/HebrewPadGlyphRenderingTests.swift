import Testing
import UIKit

@testable import KeyboardCore
@testable import KeyboardUI

@MainActor
struct HebrewPadGlyphRenderingTests {
    @Test func keyFrameRoundingPreservesCoordinatesWithoutADisplayScale() {
        let frame = CGRect(x: 6.25, y: 8, width: 54.375, height: 55.5)
        for scale in [CGFloat.zero, -1, .nan, .infinity] {
            #expect(frame.rounded(scale: scale) == frame)
        }
        #expect(frame.rounded(scale: 2) == CGRect(x: 6.5, y: 8, width: 54, height: 55.5))
    }

    @Test func hebrewLettersAndFlickHintsUseCalibratedFontsAndBaselines() throws {
        let screen = Size(width: 820, height: 1180)
        var context = LayoutContext(device: .pad, layer: .letters)
        context.letters = .hebrew
        context.languages = [.hebrew]
        let metrics = KeyboardMetrics.for(context, screen: screen, window: screen.width, style: .ios27)
        for dark in [true, false] {
            let view = KeyView(key: .character("ק", secondary: "3"))
            view.frame = CGRect(x: 0, y: 0, width: 55, height: 55)
            view.theme = KeyboardTheme.named(.apple, appearance: .automatic, dark: dark, style: .ios27)
            view.configure(KeyFace(content: .letter("ק"), secondary: "3"), metrics: metrics)
            view.layoutIfNeeded()
            let labels = view.subviews.compactMap { $0 as? UILabel }
            let primary = try #require(labels.first { $0.text == "ק" })
            let hint = try #require(labels.first { $0.text == "3" })
            #expect(abs(primary.font.pointSize - 22) < 0.01)
            #expect(abs(hint.font.pointSize - 13.5) < 0.01)
            #expect(abs(primary.frame.minY + primary.font.ascender - 45.5) <= 0.5)
            #expect(abs(hint.frame.minY + hint.font.ascender - hint.font.capHeight - 9.5) <= 0.5)
            #expect(abs(primary.frame.midX - 27.5) <= 1)
            #expect(abs(hint.frame.midX - 27.5) <= 1)
            view.isFlicked = true
            view.layoutIfNeeded()
            #expect(primary.text == "3")
            #expect(hint.isHidden)
            #expect(abs(primary.font.pointSize - 22) < 0.01)
            view.isFlicked = false
            view.layoutIfNeeded()
            #expect(primary.text == "ק")
            #expect(!hint.isHidden)
            #expect(abs(primary.font.pointSize - 22) < 0.01)
        }
    }

    @Test func nativeHebrewPadMicUsesSameIconPlacementAsOtherCornerKeys() throws {
        let button = MicButton()
        button.frame = CGRect(x: 0, y: 0, width: 58, height: 55)
        button.usesMicrophoneGlyph = true
        button.corner = 9.5
        button.padGlyphPlacement = .init(symbolSize: 23, edgeInset: CGSize(width: 4, height: 3), trailing: false)
        button.show(.off, theme: KeyboardTheme.named(.apple, appearance: .automatic, dark: true, style: .ios27))
        button.layoutIfNeeded()
        let glyph = try #require(button.subviews.compactMap { $0 as? UIImageView }.first)
        let expected = try #require(KeyView.symbol("mic", size: 23))
        #expect(glyph.image?.size == expected.size)
        #expect(abs(glyph.frame.minX - 4) <= 1)
        #expect(abs(glyph.frame.maxY - 52) <= 1)
        #expect(button.point(inside: CGPoint(x: 29, y: 27.5), with: nil))
        #expect(!button.point(inside: CGPoint(x: -1, y: 27.5), with: nil))
        button.show(.listening, theme: .dark(.ios27))
        #expect(button.phase == .listening)
        button.show(.off, theme: .dark(.ios27))
        #expect(button.phase == .off)
        button.padGlyphPlacement = nil
        button.layoutIfNeeded()
        #expect(abs(glyph.frame.midX - 29) <= 1)
    }
}
