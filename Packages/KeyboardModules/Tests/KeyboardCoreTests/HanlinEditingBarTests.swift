import Testing
@testable import KeyboardCore

struct HanlinEditingBarTests {
    @Test func wideEditingKeepsAllSuggestionsAndButtonsSeparate() {
        let toolbar = KeyboardMetrics.phone(width: 834).toolbar
        for width in [744.0, 834.0, 1032.0] {
            let keys = (0..<10).map { i in
                (minX: Double(i) * width / 10, maxX: Double(i + 1) * width / 10 - 4)
            }
            let bar = BarLayout(toolbar, keys: keys, tools: 1, more: true, editing: 5)
            #expect(bar.editing.count == 5)
            #expect(bar.slots.count == 3)
            #expect(bar.slots.allSatisfy { $0.width >= 72 })
            #expect(bar.editing.last!.x + bar.editing.last!.width <= bar.slots[0].x)
            #expect(bar.tools.last!.x + bar.tools.last!.width <= bar.editing[0].x)
        }
    }

    @Test func narrowBarKeepsOriginalLayout() {
        let toolbar = KeyboardMetrics.phone(width: 390).toolbar
        let keys = (0..<10).map { i in (minX: Double(i) * 39, maxX: Double(i + 1) * 39 - 4) }
        let original = BarLayout(toolbar, keys: keys, tools: 1, more: true)
        let requested = BarLayout(toolbar, keys: keys, tools: 1, more: true, editing: 5)
        #expect(requested.editing.isEmpty)
        #expect(original == requested)
    }
}
