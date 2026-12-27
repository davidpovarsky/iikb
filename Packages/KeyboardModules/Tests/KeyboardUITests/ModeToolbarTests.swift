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

    private func hebrewBar(width: CGFloat = 744) -> SuggestionBar {
        let bar = SuggestionBar(frame: CGRect(x: 0, y: 0, width: width, height: 36))
        bar.semanticContentAttribute = .forceRightToLeft
        bar.toolbar = Toolbar(top: 0, bar: 36, results: 46, field: 34, slot: 154.5)
        let pitch = (Double(width) - 16) / 12
        bar.keys = (0..<12).map { (minX: 8 + Double($0) * pitch, maxX: 8 + Double($0 + 1) * pitch - 4) }
        bar.update(more: true)
        bar.update(prediction: .mixed, theme: .lightCurrent)
        bar.update([], emoji: [], enabled: true, theme: .lightCurrent)
        bar.layoutIfNeeded()
        return bar
    }

    private func part<Part: UIView>(_ id: String, of bar: SuggestionBar) throws -> Part {
        try #require(bar.subviews.first { $0.accessibilityIdentifier == id } as? Part)
    }

    @Test func aLoneLongSuggestionTakesTheEmptyRoomBesideIt() throws {
        let bar = hebrewBar(width: 390)
        let first: UIControl = try part("iikb.suggestion.0", of: bar)
        let last: UIControl = try part("iikb.suggestion.2", of: bar)
        let slot = first.frame
        let end = last.frame.maxX
        func show(_ words: [String]) throws -> UILabel {
            bar.update(words.map { Suggestion($0, .revert) }, emoji: [], enabled: true, theme: .lightCurrent)
            bar.layoutIfNeeded()
            return try #require(first.subviews.compactMap { $0 as? UILabel }.first)
        }

        #expect(try show(["כן"]).layer.mask == nil)
        #expect(first.frame == slot)

        let long = "אנירוצהללכתהביתה"
        #expect(try show([long]).layer.mask == nil)
        #expect(first.frame.minX == slot.minX && first.frame.width > slot.width && first.frame.maxX <= end)
        let edge = CGPoint(x: first.frame.maxX - 1, y: first.frame.midY)
        #expect(bar.hitTest(edge, with: nil) === first)

        #expect(try show([long, "אני"]).layer.mask != nil)
        #expect(first.frame == slot)
    }

    @Test func predictionMenuRemainsDismissible() throws {
        let bar = hebrewBar()
        let prediction: UIButton = try part("iikb.hebrewPrediction", of: bar)
        let choices: StylePicker = try part("niv.mode.choices", of: bar)
        #expect(!prediction.isHidden)
        #expect(choices.alpha == 0)
        prediction.sendActions(for: .touchUpInside)
        bar.layoutIfNeeded()
        #expect(bar.hasOpenModeMenu && choices.alpha == 1)
        #expect(choices.accessibilityValue == KeyboardL10n.text(HebrewPredictionMode.mixed.title))
        bar.dismissModeMenus(unlessInside: CGPoint(x: choices.frame.midX, y: choices.frame.midY))
        #expect(bar.hasOpenModeMenu)
        bar.dismissModeMenus(unlessInside: CGPoint(x: 5, y: 110))
        bar.layoutIfNeeded()
        #expect(!bar.hasOpenModeMenu && choices.alpha == 0)
        var modes: [HebrewPredictionMode] = []
        bar.onPrediction = { modes.append($0) }
        // Right to left, the first mode is the rightmost, so stepping back from the middle is the last one.
        choices.accessibilityDecrement()
        choices.accessibilityIncrement()
        choices.accessibilityIncrement()
        #expect(modes == [.sacred, .mixed, .modern])
    }

    /// The modes once opened over Cut, Copy and Paste, which showed through them.
    @Test(arguments: [500, 744, 1194])
    func predictionModesTakeThePlaceOfTheMenusEdits(_ width: Int) throws {
        let bar = hebrewBar(width: CGFloat(width))
        bar.update(edits: .init(cut: true, copy: true, paste: true), theme: .lightCurrent)
        bar.layoutIfNeeded()
        let edits: [UIView] = try ["cut", "copy", "paste"].map { try part("iikb.edit.\($0)", of: bar) }
        let prediction: UIButton = try part("iikb.hebrewPrediction", of: bar)
        let choices: StylePicker = try part("niv.mode.choices", of: bar)
        #expect(edits.allSatisfy { $0.alpha == 1 })
        prediction.sendActions(for: .touchUpInside)
        bar.layoutIfNeeded()
        #expect(choices.alpha == 1)
        #expect(choices.frame.minX >= prediction.frame.maxX && choices.frame.maxX <= bar.bounds.maxX)
        #expect(edits.allSatisfy { $0.alpha == 0 && !$0.isUserInteractionEnabled })
        prediction.sendActions(for: .touchUpInside)
        bar.layoutIfNeeded()
        #expect(choices.alpha == 0)
        #expect(edits.allSatisfy { $0.alpha == 1 && $0.isUserInteractionEnabled })
        // Leaving the menu folds the modes too.
        prediction.sendActions(for: .touchUpInside)
        bar.update(edits: nil, theme: .lightCurrent)
        #expect(!bar.hasOpenModeMenu)
    }
}
