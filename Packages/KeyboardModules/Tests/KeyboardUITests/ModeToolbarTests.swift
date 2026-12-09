import Testing
import UIKit

@testable import KeyboardCore
@testable import KeyboardUI

@MainActor
struct ModeToolbarTests {
    @Test func compactToolbarHasOneDirectRecoveryButtonAndDismissiblePrediction() throws {
        let bar = SuggestionBar(frame: CGRect(x: 0, y: 0, width: 744, height: 36))
        bar.toolbar = Toolbar(top: 0, bar: 36, results: 46, field: 34, slot: 154.5)
        bar.keys = (0..<12).map { index in
            (minX: 8 + Double(index) * 60, maxX: 64 + Double(index) * 60)
        }
        bar.update(more: false)
        bar.update(presentation: .suggestionsOnly, prediction: .mixed, theme: .lightCurrent, compact: true)
        bar.update([], emoji: [], enabled: false, theme: .lightCurrent)
        bar.setNeedsLayout()
        bar.layoutIfNeeded()

        let expand = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.expandKeys" } as? UIButton)
        let more = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.more" } as? UIButton)
        let prediction = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.hebrewPrediction" } as? UIButton)
        #expect(more.isHidden)
        #expect(!bar.subviews.contains { $0.accessibilityIdentifier == "iikb.keyboardPresentation" && !$0.isHidden })
        for control in [expand, prediction] {
            #expect(!control.isHidden)
            #expect(control.frame.width > 0)
            #expect(bar.bounds.contains(control.frame))
        }
        #expect(!expand.frame.intersects(prediction.frame))
        #expect(expand.menu == nil && prediction.menu == nil)
        var presentations: [PadKeyboardPresentation] = []
        var modes: [HebrewPredictionMode] = []
        bar.onPresentation = { presentations.append($0) }
        bar.onPrediction = { modes.append($0) }
        expand.sendActions(for: .touchUpInside)
        #expect(presentations == [.full])
        #expect(!bar.hasOpenModeMenu)
        prediction.sendActions(for: .touchUpInside)
        bar.layoutIfNeeded()
        #expect(bar.hasOpenModeMenu)
        let choices = try #require(bar.subviews.first { $0.accessibilityIdentifier == "niv.mode.choices" } as? UIStackView)
        #expect(!choices.isHidden)
        #expect(choices.arrangedSubviews.count == 3)
        #expect(choices.arrangedSubviews.filter { $0.accessibilityTraits.contains(.selected) }.count == 1)
        bar.dismissModeMenus(unlessInside: CGPoint(x: choices.frame.midX, y: choices.frame.midY))
        #expect(bar.hasOpenModeMenu)
        bar.dismissModeMenus(unlessInside: CGPoint(x: 5, y: 110))
        #expect(!bar.hasOpenModeMenu && choices.isHidden)
        prediction.sendActions(for: .touchUpInside)
        let sacred = try #require(choices.arrangedSubviews.first { $0.accessibilityIdentifier == "niv.mode.prediction.sacred" } as? UIButton)
        sacred.sendActions(for: .touchUpInside)
        #expect(modes == [.sacred])
        #expect(!bar.hasOpenModeMenu)
        bar.update(presentation: .full, prediction: .mixed, theme: .darkCurrent)
        bar.update(more: true)
        bar.layoutIfNeeded()
        #expect(expand.accessibilityIdentifier == "iikb.keyboardPresentation")
        #expect(!more.isHidden)
        expand.sendActions(for: .touchUpInside)
        #expect(bar.hasOpenModeMenu)
        let automatic = try #require(choices.arrangedSubviews.first { $0.accessibilityIdentifier == "niv.mode.presentation.automatic" } as? UIButton)
        automatic.sendActions(for: .touchUpInside)
        #expect(presentations == [.full, .automatic])
        #expect(!bar.hasOpenModeMenu)
    }
}
