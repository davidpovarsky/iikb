import Testing

@testable import KeyboardCore

struct SuggestionDragTests {
    @Test func smallMovementKeepsTheTappedSuggestion() {
        var rightEdge = SuggestionDrag(x: 95, y: 32)
        #expect(!rightEdge.isDragging)
        rightEdge.move(toX: 100, y: 38)
        #expect(!rightEdge.isDragging)
        rightEdge.move(toX: 101, y: 40)
        #expect(!rightEdge.isDragging)

        var leftEdge = SuggestionDrag(x: 5, y: 32)
        leftEdge.move(toX: 0, y: 38)
        #expect(!leftEdge.isDragging)
    }

    @Test func aReleaseCanStartRetargetingWithoutMoveSamples() {
        var drag = SuggestionDrag(x: 50, y: 24)
        drag.move(toX: 150, y: 24)
        #expect(drag.isDragging)
    }

    @Test func deliberateMovementKeepsRetargetingOnTheWayBack() {
        var drag = SuggestionDrag(x: 98, y: 32)
        drag.move(toX: 104, y: 32)
        #expect(!drag.isDragging)
        drag.move(toX: 110, y: 32)
        #expect(drag.isDragging)
        drag.move(toX: 103, y: 32)
        #expect(drag.isDragging)
        drag.move(toX: 98, y: 32)
        #expect(drag.isDragging)
    }
}
