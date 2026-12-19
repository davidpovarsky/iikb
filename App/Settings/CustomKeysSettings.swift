import KeyboardCore
import KeyboardUI
import NivActionSettingsUI
import SwiftUI

/// Raycast's Custom Keys: the keys and buttons around the letters (docs/design.md, "Custom Keys").
struct CustomKeysSettings: View {
    private let model = SettingsModel.shared

    var body: some View {
        let here = KeysHere()
        Box(
            header: LabL10n.text("Top Row"),
            footer: here.leadingButton
                ? "Hidden gives the menu button’s room to the suggestions. To still reach your actions, show them in the bar or turn off Predictive Text."
                : nil
        ) {
            if here.leadingButton {
                MenuRow(
                    title: LabL10n.text("Leading Button"), selection: model.binding(\.leadingButton),
                    choices: LeadingButton.allCases
                ) { $0.title }
            }
            ToggleRow(title: LabL10n.text("Dictation Button"), isOn: model.binding(\.dictationButton))
        }
        ActionSettings()
        BottomRowSettings(here: here)
    }
}

private struct ActionSettings: View {
    private let model = SettingsModel.shared

    var body: some View {
        Box(
            header: LabL10n.text("Actions"),
            footer: model.settings.actionsInBar
                ? nil : "With Predictive Text off, selected actions appear in the bar anyway."
        ) {
            ToggleRow(
                title: "Show Other Actions in Bar",
                detail:
                    "Photos and Files stay visible when enabled below. Other selected actions appear beside the suggestions.",
                isOn: model.binding(\.actionsInBar))
        }
        Box(footer: LabL10n.text("Drag a chosen action to reorder it.")) {
            ActionSelectionRows(
                available: Panel.tools, selected: model.binding(\.actions), rowStyle: RowFrame(),
                rowBackground: Color.appCard, handleColor: Color.appSecondary, tint: .blue,
                moveUpLabel: Text("Move Up"), moveDownLabel: Text("Move Down")
            ) { panel in
                HStack(spacing: 14) {
                    ToolGlyph(panel: panel)
                    Text(LabL10n.text(panel.title)).foregroundStyle(.primary)
                }
            }
        }
    }
}

private struct BottomRowSettings: View {
    let here: KeysHere
    private let model = SettingsModel.shared

    var body: some View {
        let settings = model.settings
        if here.arrangesBottomRow {
            Box(
                header: LabL10n.text("Bottom Row"),
                footer:
                    "Hold Period for more punctuation. The Snippet key types \(settings.snippetPrefix), the prefix your keywords start with. Drag to set the keys around the space bar in any order."
            ) {
                OrderRows(
                    items: arranged, rowStyle: RowFrame(), rowBackground: Color.appCard,
                    handleColor: Color.appSecondary, moveUpLabel: Text("Move Up"), moveDownLabel: Text("Move Down")
                ) { key in
                    if let shown = shown(key) {
                        Toggle(isOn: shown) { Text(Self.title(of: key)).foregroundStyle(.primary) }.tint(.blue)
                    } else {
                        Text(Self.title(of: key)).foregroundStyle(.primary).frame(
                            maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        } else if here.emojiKey {
            Box {
                ToggleRow(
                    title: LabL10n.text("Emoji Key"),
                    detail:
                        "Every emoji, from beside the space bar. Without it, a word’s emoji still show in the suggestions.",
                    isOn: model.binding(\.emojiKey))
            }
        }
        if here.recordKey && settings.dictationButton {
            Box {
                ToggleRow(
                    title: LabL10n.text("Record Key"),
                    detail:
                        "The record button left of 123, in the globe’s place, instead of at the right of the bar. The globe goes to the keyboard’s menu.",
                    isOn: model.binding(\.micKey))
            }
        }
        if here.globeKey {
            Box(
                header: LabL10n.text("Globe Key"),
                footer:
                    "At the far left of the bottom row, on iPhones with no globe under the keyboard, like the Duo. As a spacer it keeps 123 away from the corner and does nothing when tapped. As a spacer or hidden, Next Keyboard is in the keyboard’s menu."
            ) {
                ForEach(GlobeKey.allCases, id: \.self) { globe in
                    ChoiceRow(title: globe.title, picked: settings.globeKey == globe) {
                        model.update { $0.globeKey = globe }
                    }
                }
            }
        }
    }

    private var arranged: Binding<[BottomKey]> {
        Binding {
            BottomKey.arranged(model.settings.aroundSpace)
        } set: { order in
            model.update { $0.aroundSpace = order }
        }
    }

    private func shown(_ key: BottomKey) -> Binding<Bool>? {
        switch key {
        case .emoji: model.binding(\.emojiKey)
        case .period: model.binding(\.periodKey)
        case .snippet: model.binding(\.snippetKey)
        case .space: nil
        }
    }

    static func title(of key: BottomKey) -> String {
        switch key {
        case .emoji: "Emoji Key"
        case .space: "Space Bar"
        case .period: "Period Key"
        case .snippet: "Snippet Key"
        }
    }
}

/// An action's glyph on its colored square, in its shelf's color in the menu, 28 tall so its row is as tall as the
/// page's others.
private struct ToolGlyph: View {
    let panel: Panel

    var body: some View {
        Glyph(
            image: panel.icon(15).map(Image.init(uiImage:)) ?? Image(systemName: "square"),
            color: Color(uiColor: panel.color), size: 28)
    }
}
