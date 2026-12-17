import SwiftUI

/// Presents selected actions in their stored order, followed by the remaining available actions.
/// The host supplies action identity, storage, glyphs, localized labels, and row appearance.
public struct ActionSelectionRows<Item: Hashable, Label: View, RowStyle: ViewModifier>: View {
    @Binding private var selected: [Item]
    private let available: [Item]
    private let rowStyle: RowStyle
    private let rowBackground: Color
    private let handleColor: Color
    private let tint: Color
    private let moveUpLabel: Text
    private let moveDownLabel: Text
    private let label: (Item) -> Label

    public init(
        available: [Item],
        selected: Binding<[Item]>,
        rowStyle: RowStyle,
        rowBackground: Color,
        handleColor: Color,
        tint: Color,
        moveUpLabel: Text,
        moveDownLabel: Text,
        @ViewBuilder label: @escaping (Item) -> Label
    ) {
        self.available = available
        _selected = selected
        self.rowStyle = rowStyle
        self.rowBackground = rowBackground
        self.handleColor = handleColor
        self.tint = tint
        self.moveUpLabel = moveUpLabel
        self.moveDownLabel = moveDownLabel
        self.label = label
    }

    public var body: some View {
        OrderRows(
            items: listed, moves: selected.contains, rowStyle: rowStyle, rowBackground: rowBackground,
            handleColor: handleColor, moveUpLabel: moveUpLabel, moveDownLabel: moveDownLabel
        ) { item in
            ActionSettingsToggle(isOn: chosen(item), tint: tint) {
                label(item)
            }
        }
    }

    private var listed: Binding<[Item]> {
        Binding {
            selected + available.filter { !selected.contains($0) }
        } set: { order in
            selected = order.filter(selected.contains)
        }
    }

    private func chosen(_ item: Item) -> Binding<Bool> {
        Binding {
            selected.contains(item)
        } set: { enabled in
            withAnimation(.snappy) {
                var updated = selected
                updated.removeAll { $0 == item }
                if enabled { updated.append(item) }
                selected = updated
            }
        }
    }
}

/// The native toggle used by action rows and the host's standalone settings rows.
public struct ActionSettingsToggle<Label: View>: View {
    @Binding private var isOn: Bool
    private let tint: Color
    private let label: () -> Label

    public init(isOn: Binding<Bool>, tint: Color, @ViewBuilder label: @escaping () -> Label) {
        _isOn = isOn
        self.tint = tint
        self.label = label
    }

    public var body: some View {
        Toggle(isOn: $isOn, label: label)
            .tint(tint)
    }
}
