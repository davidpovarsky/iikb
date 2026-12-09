import Testing
import UIKit

@testable import KeyboardCore
@testable import KeyboardUI

@MainActor
struct ModeToolbarTests {
    @Test func recoveryAndModeMenusRemainAvailableWithoutPredictions() throws {
        let bar = SuggestionBar(frame: CGRect(x: 0, y: 0, width: 744, height: 36))
        bar.toolbar = Toolbar(top: 0, bar: 36, results: 46, field: 34, slot: 154.5)
        bar.keys = (0..<12).map { index in
            (minX: 8 + Double(index) * 60, maxX: 64 + Double(index) * 60)
        }
        bar.update(more: true, expandsKeys: true)
        bar.update(presentation: .suggestionsOnly, prediction: .mixed, theme: .lightCurrent)
        bar.update([], emoji: [], enabled: false, theme: .lightCurrent)
        bar.setNeedsLayout()
        bar.layoutIfNeeded()

        let expand = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.expandKeys" } as? UIButton)
        let presentation = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.keyboardPresentation" } as? UIButton)
        let prediction = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.hebrewPrediction" } as? UIButton)
        for control in [expand, presentation, prediction] {
            #expect(!control.isHidden)
            #expect(control.frame.width > 0)
            #expect(bar.bounds.contains(control.frame))
        }
        #expect(!expand.frame.intersects(presentation.frame))
        #expect(!presentation.frame.intersects(prediction.frame))
        #expect(presentation.menu?.children.count == 3)
        #expect(prediction.menu?.children.count == 3)
        #expect(presentation.menu?.children.compactMap { $0 as? UIAction }.filter { $0.state == .on }.count == 1)
        #expect(prediction.menu?.children.compactMap { $0 as? UIAction }.filter { $0.state == .on }.count == 1)

        bar.update(presentation: .full, prediction: nil, theme: .darkCurrent)
        bar.update(more: true, expandsKeys: false)
        bar.layoutIfNeeded()
        #expect(prediction.isHidden)
        #expect(expand.accessibilityIdentifier == "iikb.more")
        #expect(presentation.accessibilityValue == KeyboardL10n.text("Full Keyboard"))
    }
}
