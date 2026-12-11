import Testing
import UIKit

@testable import KeyboardCore
@testable import KeyboardUI

@MainActor
struct ModeToolbarTests {
    @Test(arguments: [390, 744, 1194])
    func sameMoreButtonReturnsToKeyboardAndHasNoPresentationPicker(_ width: Int) throws {
        let bar = SuggestionBar(frame: CGRect(x: 0, y: 0, width: CGFloat(width), height: 42))
        bar.toolbar = Toolbar(top: 0, bar: 36, results: 46, field: 34, slot: 154.5)
        let pitch = (Double(width) - 16) / 12
        bar.keys = (0..<12).map { (minX: 8 + Double($0) * pitch, maxX: 8 + Double($0 + 1) * pitch - 4) }
        bar.update(more: true)
        bar.update(prediction: width >= 500 ? .mixed : nil, theme: .lightCurrent)
        bar.update([], emoji: [], enabled: true, theme: .lightCurrent)
        bar.layoutIfNeeded()
        let more = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.more" } as? UIButton)
        let originalLabel = more.accessibilityLabel
        let icon = try #require(more.subviews.compactMap { $0 as? UIImageView }.first)
        let menuGlyph = try #require(icon.image?.pngData())
        #expect(!more.isHidden)
        #expect(bar.bounds.contains(more.frame))
        #expect(
            !bar.subviews.contains {
                ["iikb.keyboardPresentation", "iikb.expandKeys"].contains($0.accessibilityIdentifier ?? "")
            })
        var actions = 0
        bar.onMore = { actions += 1 }
        more.sendActions(for: .touchUpInside)
        #expect(actions == 1)
        bar.update(more: true, on: true, returnsToKeyboard: true)
        bar.layoutIfNeeded()
        let keyboardGlyph = try #require(icon.image?.pngData())
        #expect(keyboardGlyph != menuGlyph)
        #expect(more.accessibilityLabel != originalLabel)
        #expect(more.accessibilityIdentifier == "iikb.more")
        #expect(bar.subviews.filter { $0.accessibilityIdentifier == "iikb.more" }.count == 1)
        more.sendActions(for: .touchUpInside)
        #expect(actions == 2)
        bar.update(more: true)
        bar.layoutIfNeeded()
        #expect(icon.image?.pngData() == menuGlyph)
        #expect(more.accessibilityLabel == originalLabel)
    }

    @Test func predictionMenuRemainsDismissible() throws {
        let bar = SuggestionBar(frame: CGRect(x: 0, y: 0, width: 744, height: 36))
        bar.toolbar = Toolbar(top: 0, bar: 36, results: 46, field: 34, slot: 154.5)
        bar.keys = (0..<12).map { (minX: 8 + Double($0) * 60, maxX: 64 + Double($0) * 60) }
        bar.update(more: true)
        bar.update(prediction: .mixed, theme: .lightCurrent)
        bar.update([], emoji: [], enabled: false, theme: .lightCurrent)
        bar.layoutIfNeeded()
        let prediction = try #require(
            bar.subviews.first { $0.accessibilityIdentifier == "iikb.hebrewPrediction" } as? UIButton)
        #expect(!prediction.isHidden)
        var modes: [HebrewPredictionMode] = []
        bar.onPrediction = { modes.append($0) }
        prediction.sendActions(for: .touchUpInside)
        bar.layoutIfNeeded()
        #expect(bar.hasOpenModeMenu)
        let choices = try #require(
            bar.subviews.first { $0.accessibilityIdentifier == "niv.mode.choices" } as? UIStackView)
        #expect(choices.arrangedSubviews.count == 3)
        #expect(choices.arrangedSubviews.filter { $0.accessibilityTraits.contains(.selected) }.count == 1)
        bar.dismissModeMenus(unlessInside: CGPoint(x: choices.frame.midX, y: choices.frame.midY))
        #expect(bar.hasOpenModeMenu)
        bar.dismissModeMenus(unlessInside: CGPoint(x: 5, y: 110))
        #expect(!bar.hasOpenModeMenu && choices.isHidden)
        prediction.sendActions(for: .touchUpInside)
        let sacred = try #require(
            choices.arrangedSubviews.first { $0.accessibilityIdentifier == "niv.mode.prediction.sacred" } as? UIButton)
        sacred.sendActions(for: .touchUpInside)
        #expect(modes == [.sacred])
        #expect(!bar.hasOpenModeMenu)
    }
}
