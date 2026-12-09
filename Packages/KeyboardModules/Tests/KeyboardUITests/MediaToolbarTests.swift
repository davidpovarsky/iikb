import Testing
import UIKit

@testable import KeyboardCore
@testable import KeyboardUI

@MainActor
struct MediaToolbarTests {
    @Test(arguments: [320, 390, 500, 744, 1194])
    func mediaButtonsAndThreeSuggestionsFit(_ width: Int) throws {
        let w = CGFloat(width)
        let bar = SuggestionBar(frame: CGRect(x: 0, y: 0, width: w, height: 42))
        bar.toolbar = Toolbar(top: 0, bar: 36, results: 46, field: 34, slot: 154.5)
        let count = 12
        let pitch = (Double(width) - 16) / Double(count)
        bar.keys = (0..<count).map { index in
            (minX: 8 + Double(index) * pitch, maxX: 8 + Double(index + 1) * pitch - 4)
        }
        bar.update(more: true)
        bar.update(tools: [.emoji, .gif, .transcripts, .clipboard], theme: .lightCurrent)
        if width >= 500 {
            bar.update(presentation: .automatic, prediction: .mixed, theme: .lightCurrent)
        }
        bar.update(media: true, active: .photos, theme: .lightCurrent)
        bar.update([Suggestion("שלום", .candidate), Suggestion("אני", .candidate), Suggestion("של", .candidate)],
            emoji: [], enabled: true, theme: .lightCurrent)
        bar.setNeedsLayout()
        bar.layoutIfNeeded()
        let photos = try #require(bar.subviews.first { $0.accessibilityIdentifier == "niv.media.photos" } as? UIButton)
        let files = try #require(bar.subviews.first { $0.accessibilityIdentifier == "niv.media.files" } as? UIButton)
        let suggestions = (0..<3).compactMap { index in
            bar.subviews.first { $0.accessibilityIdentifier == "iikb.suggestion.\(index)" }
        }
        #expect(suggestions.count == 3)
        for control in [photos, files] {
            #expect(!control.isHidden && bar.bounds.contains(control.frame))
            #expect(control.menu == nil)
            for slot in suggestions { #expect(!control.frame.intersects(slot.frame)) }
        }
        #expect(!photos.frame.intersects(files.frame))
        for slot in suggestions {
            #expect(!slot.isHidden && slot.frame.width > 25)
            #expect(bar.bounds.contains(slot.frame))
        }
        #expect(photos.accessibilityTraits.contains(.selected))
        var tapped: [MediaToolbarMode] = []
        bar.onMedia = { tapped.append($0) }
        photos.sendActions(for: .touchUpInside)
        files.sendActions(for: .touchUpInside)
        #expect(tapped == [.photos, .files])
        bar.update(media: false, active: nil, theme: .darkCurrent)
        bar.layoutIfNeeded()
        #expect(photos.isHidden && files.isHidden)
    }
}
