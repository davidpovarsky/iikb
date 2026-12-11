import Testing

@testable import KeyboardCore

/// The bar on every screen iikb knows, on the Duo's four screens, one-handed, and with each number of tools.
struct BarLayoutTests {
    private struct Screen {
        var name: String
        var device: DeviceClass
        var width, height: Double
        /// The keyboard's window, where iOS gives it less than the screen.
        var window: Double
        var oneHanded = OneHanded.off
        var split = false
        /// The open Duo in landscape, whose bar has the Split/Full button.
        var splits: Bool { device == .phone && width == 951 }
    }

    private static let screens: [Screen] = [
        Screen(name: "Duo folded, portrait", device: .phone, width: 466, height: 678, window: 452),
        Screen(name: "Duo folded, landscape", device: .phone, width: 678, height: 466, window: 528),
        Screen(name: "Duo open, portrait", device: .phone, width: 669, height: 951, window: 669),
        Screen(name: "Duo open, landscape", device: .phone, width: 951, height: 669, window: 801),
        Screen(name: "Duo open, landscape, split", device: .phone, width: 951, height: 669, window: 801, split: true),
        Screen(name: "iPhone 17", device: .phone, width: 402, height: 874, window: 402),
        Screen(name: "iPhone 17 Pro Max", device: .phone, width: 440, height: 956, window: 440),
        Screen(name: "iPhone 17 landscape", device: .phone, width: 874, height: 402, window: 874),
        Screen(name: "iPhone 17 left hand", device: .phone, width: 402, height: 874, window: 402, oneHanded: .left),
        Screen(name: "iPhone 17 right hand", device: .phone, width: 402, height: 874, window: 402, oneHanded: .right),
        Screen(name: "iPad mini", device: .compactPad, width: 744, height: 1133, window: 744),
        Screen(name: "iPad Pro 11", device: .pad, width: 834, height: 1210, window: 834),
        Screen(name: "iPad Pro 13", device: .largePad, width: 1032, height: 1376, window: 1032),
    ]

    private func layouts(_ screen: Screen) -> [(
        metrics: KeyboardMetrics, layout: BarLayout, keys: [(minX: Double, maxX: Double)], label: String
    )] {
        var metrics = KeyboardMetrics.for(
            screen.device, width: screen.width, height: screen.height, oneHanded: screen.oneHanded, split: screen.split)
        metrics = metrics.fitted(screen: screen.width, window: screen.window)
        let context = LayoutContext(
            device: screen.device, layer: .letters, isLandscape: screen.width > screen.height, isOpen: screen.split,
            oneHanded: screen.oneHanded, isSplit: screen.split)
        let grid = KeyGrid(Layouts.layout(for: context), width: screen.window, metrics: metrics.grid)
        #expect(
            grid.barRow.map(\.frame) == grid.rows[0].map(\.frame), "\(screen.name): QWERTY's bar follows its top row")
        let keys = grid.barRow.map { (minX: $0.frame.x, maxX: $0.frame.x + $0.frame.width) }
        // An iPhone's emoji open from the key beside space, so its bar has two tools at most.
        return Array(0...(screen.device == .phone ? 2 : 3)).flatMap { tools in
            [false, true].flatMap { more in
                [false, true].map { update in
                    let layout = BarLayout(
                        metrics.toolbar, keys: keys, tools: tools, more: more, split: screen.splits, update: update,
                        maximumSlot: screen.device == .phone ? .infinity : 154.5)
                    return (
                        metrics, layout, keys,
                        "\(screen.name), \(update ? "the update, " : "")\(tools) tools\(more ? " and More" : "")"
                    )
                }
            }
        }
    }

    @Test func ipadModeControlsReserveSpaceWithoutCoveringSuggestionsOrMic() {
        for width in [500.0, 744, 834, 1032, 1180, 1376] {
            let toolbar = Toolbar(top: 0, bar: 36, results: 46, field: 34, slot: 154.5)
            let keyWidth = (width - 20) / 12
            let keys = (0..<12).map { index in
                (minX: 10 + Double(index) * keyWidth, maxX: 10 + Double(index + 1) * keyWidth - 4)
            }
            for count in 1...2 {
                for tools in 0...3 {
                    let layout = BarLayout(
                        toolbar, keys: keys, tools: tools, more: true, mic: true,
                        update: true, maximumSlot: toolbar.slot, modeControls: count)
                    #expect(layout.modeControls.count == count)
                    let leading =
                        (layout.more.map { [$0] } ?? []) + layout.tools + layout.modeControls
                        + (layout.update.map { [$0] } ?? [])
                    for (before, after) in zip(leading, leading.dropFirst()) {
                        #expect(before.x + before.width <= after.x)
                    }
                    #expect(layout.slots.allSatisfy { $0.width > 0 })
                    if let last = leading.last, let first = layout.slots.first {
                        #expect(last.x + last.width <= first.x)
                    }
                    if let mic = layout.mic, let last = layout.slots.last {
                        #expect(last.x + last.width <= mic.x)
                    }
                    #expect(layout.recording.width > 0)
                }
            }
        }
    }

    private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }

    /// Every button is the same circle, centered in the bar and in proportion with it, with as much room on its sides as
    /// above and below where the keys are wider than the bar is tall: the More button and the tools from the first key's
    /// left edge, one pitch apart, and the mic as far in from the last key's right edge.
    @Test func theButtonsAreOneSizeEvenlySpaced() {
        for screen in Self.screens {
            for (metrics, layout, keys, label) in layouts(screen) {
                let toolbar = metrics.toolbar
                let leading =
                    (layout.more.map { [$0] } ?? []) + (layout.split.map { [$0] } ?? []) + layout.tools
                    + (layout.update.map { [$0] } ?? [])
                #expect((layout.split != nil) == screen.splits, "\(label): Split/Full where the keys can split")
                for button in leading + [layout.cancel] + (layout.mic.map { [$0] } ?? []) {
                    #expect(button.width == toolbar.button && button.height == toolbar.button, "\(label): one size")
                    #expect(near(button.midY, toolbar.top + toolbar.bar / 2), "\(label): centered in the bar")
                }
                #expect(
                    toolbar.glyph < toolbar.button && toolbar.button < toolbar.bar,
                    "\(label): glyphs inside the buttons, the buttons inside the bar")
                #expect(
                    toolbar.button / toolbar.bar > 0.65 && toolbar.button / toolbar.bar < 0.8,
                    "\(label): the buttons in proportion with the bar")
                let key = keys[0].maxX - keys[0].minX
                let side = (min(max(key, toolbar.button), toolbar.bar) - toolbar.button) / 2
                #expect(
                    side >= 0 && leading.first.map { near($0.x - keys[0].minX, side) } != false,
                    "\(label): the first button as far from the first key's edge as from the bar's (\(side))")
                for (before, after) in zip(leading, leading.dropFirst()) {
                    #expect(near(after.midX - before.midX, layout.pitch), "\(label): one pitch apart")
                }
                guard let mic = layout.mic else {
                    Issue.record("\(label): no mic")
                    continue
                }
                #expect(
                    near(keys[keys.count - 1].maxX - (mic.x + mic.width), side),
                    "\(label): the mic as far in from the last key's edge")
            }
        }
    }

    /// Folded, as in Bassim's photo, the mic sits evenly in its corner: as far from the screen's edge as from the top of
    /// the keyboard's backdrop.
    @Test func theMicSitsEvenlyInItsCorner() {
        for screen in [Self.screens[0]] {
            for (metrics, layout, _, label) in layouts(screen) {
                guard let mic = layout.mic else { continue }
                let right = (screen.width - screen.window) / 2 + screen.window - (mic.x + mic.width)
                let above = Toolbar.backdropAbove + mic.y
                #expect(abs(right - above) <= 1, "\(label): \(right) to the edge, \(above) to the top")
            }
        }
    }

    /// The buttons keep their size and spacing whatever the keys' width, so on the open Duo's wide keys the tools never
    /// spread out with them.
    @Test func theButtonsKeepTheirRhythmOnWideKeys() {
        let folded = layouts(Self.screens[0]).first { $0.label.hasSuffix("2 tools and More") }!
        let open = layouts(Self.screens[2]).first { $0.label.hasSuffix("2 tools and More") }!
        #expect(folded.metrics.toolbar == open.metrics.toolbar && near(folded.layout.pitch, open.layout.pitch))
        #expect(open.layout.pitch < open.keys[1].minX - open.keys[0].minX - 20, "closer than the open Duo's keys")
    }

    /// Tools, suggestions and mic sit in order, apart, inside the bar; while you dictate, cancel, then the
    /// recording to the mic's edge.
    @Test func nothingOverlaps() {
        for screen in Self.screens {
            for (_, layout, keys, label) in layouts(screen) {
                let held = (layout.more.map { [$0] } ?? []) + (layout.split.map { [$0] } ?? []) + layout.tools
                let cells = held + (layout.update.map { [$0] } ?? [])
                let edge = cells.last.map { $0.x + $0.width } ?? keys[0].minX
                let toolsEdge = held.last.map { $0.x + $0.width } ?? keys[0].minX
                #expect(layout.minX >= edge - 0.001, "\(label)")
                for slot in layout.slots {
                    #expect(slot.x >= layout.minX - 0.001 && slot.x + slot.width <= layout.maxX + 0.001, "\(label)")
                    #expect(
                        slot.width >= (screen.oneHanded == .off ? 64 : 48),
                        "\(label): a suggestion has room (\(slot.width))")
                }
                #expect(
                    layout.emoji.x >= layout.minX - 0.001 && layout.emoji.x + layout.emoji.width <= layout.maxX + 0.001,
                    "\(label)")
                guard let mic = layout.mic else { continue }
                #expect(layout.maxX + BarLayout.gap <= mic.x && mic.x + mic.width <= screen.window + 0.001, "\(label)")
                #expect(
                    near(layout.recording.x - layout.cancel.x, layout.pitch)
                        && near(layout.recording.x + layout.recording.width, mic.x + mic.width),
                    "\(label): cancel, then the recording to the mic's edge")
                #expect(
                    layout.recording.height == mic.height && near(layout.recording.midY, mic.midY),
                    "\(label): the recording is the mic grown")
                #expect(
                    layout.recording.width >= 150 && layout.recording.width <= BarLayout.recordingWidth + 0.001,
                    "\(label): the recording has room, and no more (\(layout.recording.width))")
                #expect(
                    layout.cancel.x >= toolsEdge + layout.pitch - layout.cancel.width - 0.001,
                    "\(label): cancel after the tools, the recording over the update's button")
            }
        }
    }

    /// With the mic in the bottom row, the bar has no mic, and the suggestions and the recording run to the last key.
    @Test func withoutTheMicTheBarRunsToTheLastKey() {
        for (metrics, _, keys, label) in layouts(Self.screens[0]) {
            let layout = BarLayout(metrics.toolbar, keys: keys, tools: 2, more: true, mic: false)
            #expect(
                layout.mic == nil && near(layout.maxX, keys[keys.count - 1].maxX),
                "\(label): the suggestions run to the last key")
            #expect(
                near(layout.recording.x + layout.recording.width, keys[keys.count - 1].maxX),
                "\(label): and so does the recording")
        }
    }

    /// On a phone the three suggestions share all the room between the buttons and the mic, however wide the bar, with
    /// no empty stretch beside them, and the word's emoji take the third one's place (Bassim, Nov 18: "ensure the
    /// suggestions take all available space").
    @Test func theSuggestionsFillTheBar() {
        for screen in Self.screens where screen.device == .phone {
            for (_, layout, _, label) in layouts(screen) {
                #expect(near(layout.slots[0].x, layout.minX), "\(label): from the buttons")
                #expect(near(layout.slots[2].x + layout.slots[2].width, layout.maxX), "\(label): to the mic")
                #expect(layout.emoji == layout.slots[2], "\(label): the emoji in the third one's place")
            }
        }
    }

    /// Where the bar has room for the writing style beside three suggestions `slotWidth` wide, the style sits before the
    /// mic and the suggestions share the rest: on the open Duo, not folded in portrait, and never unasked.
    @Test func wideBarsHoldTheWritingStyle() {
        func layout(_ index: Int, style: Bool = true) -> BarLayout {
            let (metrics, _, keys, _) = layouts(Self.screens[index]).first { $0.label.hasSuffix("0 tools and More") }!
            return BarLayout(metrics.toolbar, keys: keys, tools: 0, more: true, style: style)
        }
        #expect(layout(0).style == nil && layout(2, style: false).style == nil)
        for index in [2, 3, 7] {
            let bar = layout(index)
            guard let style = bar.style else {
                Issue.record("\(Self.screens[index].name): the style has room")
                continue
            }
            #expect(near(style.x + style.width, bar.maxX) && near(style.width, BarLayout.styleWidth))
            #expect(near(bar.slots[2].x + bar.slots[2].width, style.x - BarLayout.gap), "the suggestions run to it")
            #expect(bar.slots.allSatisfy { $0.width >= BarLayout.slotWidth }, "\(Self.screens[index].name)")
        }
    }

    /// Split, as Raycast's, the buttons stay over the left half and the suggestions sit over the right half, between
    /// its first key and the mic.
    @Test func splitPutsTheSuggestionsOverTheRightHalf() {
        let screen = Self.screens.first { $0.split }!
        for (_, layout, keys, label) in layouts(screen) {
            let gap = zip(keys, keys.dropFirst()).max { $0.1.minX - $0.0.maxX < $1.1.minX - $1.0.maxX }!
            let leading = (layout.more.map { [$0] } ?? []) + (layout.split.map { [$0] } ?? []) + layout.tools
            #expect(leading.allSatisfy { $0.x + $0.width <= gap.0.maxX }, "\(label): the buttons on the left half")
            #expect(near(layout.minX, gap.1.minX), "\(label): the suggestions start over the right half")
        }
    }
}
