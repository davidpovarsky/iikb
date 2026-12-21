package struct SuggestionDrag {
    private let startX: Double
    private let startY: Double
    package private(set) var isDragging = false

    package init(x: Double, y: Double) {
        startX = x
        startY = y
    }

    package mutating func move(toX x: Double, y: Double) {
        let dx = x - startX
        let dy = y - startY
        let tapRadius = 10.0
        isDragging = isDragging || dx * dx + dy * dy > tapRadius * tapRadius
    }
}
