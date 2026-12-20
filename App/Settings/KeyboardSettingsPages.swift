import KeyboardCore
import KeyboardStore
import KeyboardUI
import SwiftUI

/// iikb drawn as these settings make it on the screen the app is on, at the width it's offered.
struct KeyboardPreview: UIViewRepresentable {
    let settings: KeyboardSettings
    let screen: CGSize

    func makeUIView(context: Context) -> KeyboardPreviewView {
        let view = KeyboardPreviewView()
        view.layer.cornerRadius = 26
        view.layer.borderWidth = 1
        return view
    }

    func updateUIView(_ view: KeyboardPreviewView, context: Context) {
        view.show(
            settings, dark: context.environment.colorScheme == .dark, screen: screen,
            words: Self.openingWords(settings.languages[0].id))
        view.layer.borderColor = AppStyle.edge.resolvedColor(with: view.traitCollection).cgColor
    }

    private static var opening: [String: [String]] = [:]

    /// The words a language's keyboard offers before you type, its three commonest with the commonest in the middle;
    /// English's until the language's words are here.
    static func openingWords(_ id: String) -> [String] {
        let english = ["The", "I", "And"]
        guard id != Language.english.id, id == "he" || LanguageFiles.has(id) else { return english }
        let list = "\(id) \(LanguageFiles.installed(id) ?? "")"
        if let words = opening[list] { return words }
        guard let common = LanguageFiles.lexicon(id)?.mostFrequent(count: 3), common.count == 3 else { return english }
        let words = [common[1], common[0], common[2]].map { $0.prefix(1).uppercased() + $0.dropFirst() }
        opening[list] = words
        return words
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: KeyboardPreviewView, context: Context) -> CGSize? {
        let width = proposal.width ?? 390
        return CGSize(
            width: width, height: KeyboardPreviewView.height(forWidth: width, settings: settings, screen: screen))
    }
}

/// iikb as it will look, over a pill that brings up the real keyboard in a field, so a change can be tried at once.
struct TryPreview: View {
    @State private var trying = false
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.window) private var window
    @Environment(\.inPane) private var inPane
    private let model = SettingsModel.shared

    var body: some View {
        let screen = ThisDevice.screen
        VStack(spacing: 14) {
            if trying {
                TextField("Type to try Niv", text: $text, axis: .vertical)
                    .font(.title3)
                    .focused($focused)
                    .lineLimit(3...6)
                    .padding(18)
                    .background(Color.appCard, in: .rect(cornerRadius: AppStyle.cardRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppStyle.cardRadius, style: .continuous).strokeBorder(
                            Color.appEdge)
                    )
                    .onAppear { focused = true }
                    .onChange(of: focused) { _, focused in if !focused { withAnimation(.snappy) { trying = false } } }
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                KeyboardPreview(settings: model.settings, screen: screen)
                    .transition(.opacity)
                Button {
                    withAnimation(.snappy) { trying = true }
                } label: {
                    Text("Tap to try")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(Color.appCard, in: .capsule)
                        .overlay(Capsule().strokeBorder(Color.appEdge))
                }
                .buttonStyle(CardPress())
                .foregroundStyle(.primary)
            }
        }
        .frame(maxWidth: maxWidth(screen))
        .frame(maxWidth: .infinity)
    }

    /// Wide enough to read, short enough to leave the settings in view: at most two fifths of the window's height, three
    /// tenths in a window wider than tall, and alone in a column 520 at most, while in a pane as wide as the cards under it.
    private func maxWidth(_ screen: CGSize) -> CGFloat {
        min(
            inPane ? .infinity : 520,
            window.height * (window.width > window.height ? 0.3 : 0.4)
                / (KeyboardPreviewView.height(forWidth: 100, settings: model.settings, screen: screen) / 100))
    }
}

/// What the settings pages read and write: the keyboard's switches through `SettingsStore`, so the keyboard and
/// Settings › Apps › iikb see the same values, and the sources iikb tells what you type. What the keyboard's menu picks
/// shows at once, as on the open iPhone Duo, where the app sits beside the keys.
@Observable final class SettingsModel {
    static let shared = SettingsModel()

    private(set) var settings = SettingsStore.load()
    private(set) var sources = SourceStore.load()
    private(set) var chatAccounts = ChatAccountStore.load()
    private(set) var keepMicOn = SettingsStore.keepMicOn
    private(set) var snippets = SnippetStore.snippets()
    private(set) var quicklinks = SnippetStore.quicklinks()

    private init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { SettingsModel.shared.reload() }
        }
        _ = SettingsStore.observe { SettingsModel.shared.reload() }
    }

    func reload() {
        let loaded = SettingsStore.load()
        let languagesChanged = Set(loaded.languages) != Set(settings.languages)
        if loaded != settings { withAnimation(.snappy) { settings = loaded } }
        if languagesChanged { LanguageDownloads.shared.merge() }
        sources = SourceStore.load()
        chatAccounts = ChatAccountStore.load()
        keepMicOn = SettingsStore.keepMicOn
        snippets = SnippetStore.snippets()
        quicklinks = SnippetStore.quicklinks()
    }

    func update(_ change: (inout KeyboardSettings) -> Void) {
        let languages = Set(settings.languages)
        change(&settings)
        let finish = NivSupport.shared.beginStorage()
        SettingsStore.save(settings)
        finish?(SettingsStore.load() == settings)
        if Set(settings.languages) != languages { LanguageDownloads.shared.merge() }
    }

    func binding<Value>(_ path: WritableKeyPath<KeyboardSettings, Value>) -> Binding<Value> {
        Binding {
            self.settings[keyPath: path]
        } set: { value in
            self.update { $0[keyPath: path] = value }
        }
    }

    func keepMicOn(_ seconds: Int) {
        keepMicOn = seconds
        SettingsStore.keepMicOn = seconds
        Listener.shared.keepMicOn()
    }

    /// Adds a source, or puts `replacing` back with its new values.
    func save(_ source: Source, replacing old: Source?) {
        var sources = SourceStore.load()
        if let old, let index = sources.firstIndex(of: old) { sources[index] = source } else { sources.append(source) }
        SourceStore.save(sources)
        self.sources = sources
    }

    /// Adds a chat account, or puts `replacing` back with its new values.
    func save(_ added: ChatAccount, replacing old: ChatAccount?) {
        var accounts = ChatAccountStore.load()
        if let old, let index = accounts.firstIndex(of: old) {
            accounts[index] = added
        } else {
            accounts.append(added)
        }
        ChatAccountStore.save(accounts)
        chatAccounts = accounts
    }

    func delete(_ removed: ChatAccount) {
        chatAccounts.removeAll { $0 == removed }
        ChatAccountStore.save(chatAccounts)
    }

    func delete(_ offsets: IndexSet) {
        sources.remove(atOffsets: offsets)
        SourceStore.save(sources)
    }

    func move(_ offsets: IndexSet, to destination: Int) {
        sources.move(fromOffsets: offsets, toOffset: destination)
        SourceStore.save(sources)
    }

    func keep(_ snippet: Snippet) {
        let finish = NivSupport.shared.beginStorage()
        SnippetStore.keep(snippet)
        snippets = SnippetStore.snippets()
        finish?(snippets.contains(snippet))
    }

    func delete(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
        let finish = NivSupport.shared.beginStorage()
        SnippetStore.save(snippets)
        finish?(SnippetStore.snippets() == snippets)
    }

    func keep(_ link: Quicklink) {
        let finish = NivSupport.shared.beginStorage()
        SnippetStore.keep(link)
        quicklinks = SnippetStore.quicklinks()
        finish?(quicklinks.contains(link))
    }

    func delete(_ link: Quicklink) {
        quicklinks.removeAll { $0.id == link.id }
        let finish = NivSupport.shared.beginStorage()
        SnippetStore.save(quicklinks)
        finish?(SnippetStore.quicklinks() == quicklinks)
    }

    /// Changes what starts a keyword, and with it the keywords that start with the old one, but for one another
    /// snippet already has.
    func setSnippetPrefix(_ prefix: String) {
        let old = settings.snippetPrefix
        guard prefix != old else { return }
        update { $0.snippetPrefix = prefix }
        var taken = Set(snippets.map { $0.keyword.lowercased() })
        let moved = snippets.map { snippet in
            guard !old.isEmpty, snippet.keyword.hasPrefix(old) else { return snippet }
            let keyword = prefix + snippet.keyword.dropFirst(old.count)
            guard taken.insert(keyword.lowercased()).inserted else { return snippet }
            var moved = snippet
            moved.keyword = keyword
            return moved
        }
        guard moved != snippets else { return }
        snippets = moved
        SnippetStore.save(moved)
    }
}

/// Everything about how the keyboard looks, on one page: its theme, what a pressed key shows, and how its keys are laid out.
struct AppearanceSettings: View {
    var body: some View {
        ThemeSettings()
        if KeysHere().characterPreview { CharacterPreviewPicker() }
        StopAnimationPicker()
        LayoutSettings()
    }
}

private struct ThemeSettings: View {
    private let model = SettingsModel.shared

    var body: some View {
        Box(
            header: LabL10n.text("Theme"),
            footer: model.settings.theme.hasAppearance
                ? "Automatic follows the app you’re typing in, light or dark." : nil
        ) {
            ForEach(ThemeName.allCases, id: \.self) { theme in
                let picked = model.settings.theme == theme
                ChoiceRow(title: theme.title, detail: Self.detail(of: theme), picked: picked) {
                    withAnimation(.snappy) { model.update { $0.theme = theme } }
                }
                if picked, theme.hasAppearance {
                    HStack(spacing: 0) {
                        ForEach(ThemeAppearance.allCases, id: \.self) { appearance in
                            Button {
                                model.update { $0.themeAppearance = appearance }
                            } label: {
                                VStack(spacing: 8) {
                                    Swatch(theme: theme, appearance: appearance)
                                    Text(LabL10n.text(appearance.title)).font(.subheadline)
                                    Radio(picked: model.settings.themeAppearance == appearance)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(LabL10n.text(appearance.title))
                            .accessibilityAddTraits(
                                model.settings.themeAppearance == appearance ? [.isSelected, .isButton] : .isButton)
                        }
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 8)
                }
            }
        }
    }

    static func detail(of theme: ThemeName) -> String {
        switch theme {
        case .apple: "System-inspired keys that adapt to light and dark appearance."
        case .standard: "Niv’s own keys, flat, as iOS 27 draws them."
        case .clear: "Only the letters, no keys around them."
        case .physical: "Solid keys, dark or light."
        case .mechanical: "Raised keycaps you can almost press."
        case .classic: "The glossy keyboard of 2011."
        }
    }
}

/// Raycast's A and B keycaps, as a theme draws them in light, dark, or (for Automatic) one of each.
private struct Swatch: UIViewRepresentable {
    let theme: ThemeName
    let appearance: ThemeAppearance

    func makeUIView(context: Context) -> KeycapSwatchView { KeycapSwatchView() }

    func updateUIView(_ view: KeycapSwatchView, context: Context) {
        view.show(theme, appearance: appearance, dark: context.environment.colorScheme == .dark)
    }
}

struct TypingSettings: View {
    private let model = SettingsModel.shared

    var body: some View {
        Box(
            footer:
                "Predictive Text shows three suggestions above the keys, and the next word before you type it. With it off, GIFs, Transcripts and Clipboard take their place. Slide to Type types a word as you swipe across its letters."
        ) {
            ToggleRow(title: LabL10n.text("Auto-Capitalization"), isOn: model.binding(\.autoCapitalization))
            ToggleRow(title: LabL10n.text("Auto-Correction"), isOn: model.binding(\.autoCorrection))
            ToggleRow(title: LabL10n.text("Predictive Text"), isOn: model.binding(\.predictiveText))
            MenuRow(
                title: LabL10n.text("Hebrew Prediction Mode"),
                selection: model.binding(\.hebrewPredictionMode), choices: HebrewPredictionMode.allCases
            ) {
                LabL10n.text($0.title)
            }
            ToggleRow(title: LabL10n.text("Slide to Type"), isOn: model.binding(\.slideToType))
        }
        if ThisDevice.isPad {
            Box(
                footer: LabL10n.text(
                    "Show only the suggestions bar while using a physical keyboard."
                )
            ) {
                ToggleRow(
                    title: LabL10n.text("Suggestions with Physical Keyboard"),
                    isOn: model.binding(\.showSuggestionsWithHardwareKeyboard)
                )
                .accessibilityIdentifier("niv.hardwareSuggestions")
            }
        }
        NivCloudPredictionSettings()
        Box(footer: LabL10n.text("Smart Punctuation curls quotes and turns two hyphens into a dash.")) {
            ToggleRow(title: LabL10n.text("Smart Punctuation"), isOn: model.binding(\.smartPunctuation))
            ToggleRow(
                title: LabL10n.text("Enable Caps Lock"), detail: "Double-tap shift.", isOn: model.binding(\.capsLock))
            ToggleRow(
                title: LabL10n.text("“.” Shortcut"), detail: "Double-tap space for a period and a space.",
                isOn: model.binding(\.periodShortcut))
        }
        if KeysHere().currency {
            Box(
                footer:
                    LabL10n.text(
                        "The sign on the currency key of the 123 keys. Automatic shows your region’s, as Apple’s keyboard does."
                    )
            ) {
                MenuRow(
                    title: LabL10n.text("Currency Symbol"), selection: model.binding(\.currency),
                    choices: Currency.allCases
                ) { $0 == .automatic ? "\(LabL10n.text("Automatic")) (\($0.symbol(in: .current)))" : $0.title }
            }
        }
        Box(header: LabL10n.text("Text Replacements")) {
            Button {
                AppStatus.openSettings()
            } label: {
                HStack {
                    RowText(
                        title: LabL10n.text("Open Settings"),
                        detail:
                            "Niv uses replacements from Settings › General › Keyboard › Text Replacement. This opens Niv’s app settings."
                    )
                    Image(systemName: "arrow.up.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.appSecondary)
                }
                .row()
            }
            .buttonStyle(.plain)
        }
    }
}

private struct LayoutSettings: View {
    private let model = SettingsModel.shared

    var body: some View {
        let here = KeysHere()
        Box(
            header: LabL10n.text("Size and Shape"),
            footer: LabL10n.text("Less space between the keys makes them bigger. The keyboard stays the same size.")
        ) {
            StopSlider(
                title: LabL10n.text("Space Between Keys"), label: "Key Spacing", level: model.binding(\.keySpacing),
                levels: KeySpacing.allCases, name: \.title, ends: ("Bigger Keys", "More Space"))
            StopSlider(
                title: LabL10n.text("Corners"), label: "Key Roundness", level: model.binding(\.keyRoundness),
                levels: KeyRoundness.allCases, name: \.title, ends: ("Sharper", "Rounder"))
        }
        if here.numberRow {
            Box(header: LabL10n.text("Keys")) {
                ToggleRow(
                    title: LabL10n.text("Number Row"), detail: "1 to 0 above the letters. The keyboard grows upward.",
                    isOn: model.binding(\.numberRow))
                if !model.settings.numberRow {
                    ToggleRow(
                        title: LabL10n.text("Number Hints"),
                        detail: "Digits in the corners of the top letters. Hold a letter to type its digit.",
                        isOn: model.binding(\.numberHints))
                }
            }
        }
        Box(header: LabL10n.text("Emoji, GIFs and Clipboard")) {
            MenuRow(
                title: LabL10n.text("Skin Tone"), selection: model.binding(\.skinTone),
                choices: [nil] + SkinTone.allCases.map(Optional.some)
            ) { tone in
                "✋\(tone.map { String($0.modifier) } ?? "") \(LabL10n.text(tone?.title ?? "Default"))"
            }
            if here.largePanels {
                ToggleRow(
                    title: LabL10n.text("Compact GIFs"),
                    detail:
                        "One row that scrolls sideways, as in landscape, so the keyboard stays short in portrait too.",
                    isOn: model.binding(\.compactPanels))
            }
            if here.emojiKey {
                MenuRow(
                    title: LabL10n.text("Hold Emoji Key"), selection: model.binding(\.emojiGrid),
                    choices: EmojiGrid.allCases
                ) {
                    $0.title
                }
                if model.settings.emojiGrid == .custom {
                    TextField("Up to \(EmojiGrid.most) emoji", text: customEmoji)
                        .row()
                }
            }
            MenuRow(
                title: LabL10n.text("Clipboard Length"), selection: model.binding(\.clipboardLength),
                choices: ClipboardLength.allCases
            ) { $0.title }
        }
        if here.split || here.oneHanded {
            Box(
                header: LabL10n.text("Split and One-Handed"),
                footer:
                    "Split puts half the keys under each thumb on the open iPhone Duo in landscape. One-Handed moves them toward one thumb on an iPhone in portrait, on the Duo only folded. The keyboard’s menu has both too."
            ) {
                if here.split { ToggleRow(title: LabL10n.text("Split Keyboard"), isOn: model.binding(\.split)) }
                if here.oneHanded {
                    MenuRow(
                        title: LabL10n.text("One-Handed Keyboard"), selection: model.binding(\.oneHanded),
                        choices: OneHanded.allCases, label: Self.title(of:))
                }
            }
        }
    }

    /// The custom emoji as one line, keeping only the first `EmojiGrid.most` emoji typed into it.
    private var customEmoji: Binding<String> {
        Binding {
            model.settings.customEmoji.joined()
        } set: { text in
            let emoji = text.filter {
                $0.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
            }
            model.update { $0.customEmoji = emoji.prefix(EmojiGrid.most).map(String.init) }
        }
    }

    static func title(of hand: OneHanded) -> String {
        switch hand {
        case .off: "Off"
        case .left: "Left"
        case .right: "Right"
        }
    }
}

/// Which layout settings change iikb's keys on this device, as KeyboardCore lays them out, so Appearance and Custom Keys
/// show only those: an iPad's keyboard keeps its own globe, menu button and one-row panels, with none of an iPhone's
/// extra keys, rows or layouts.
struct KeysHere {
    let numberRow, emojiKey, recordKey, globeKey, leadingButton, arrangesBottomRow: Bool
    let split, oneHanded, largePanels, characterPreview, currency: Bool

    @MainActor init() {
        let screen = ThisDevice.screen
        let device = ThisDevice.keyboard
        characterPreview = device == .phone
        currency = device == .phone
        let all = LayoutContext(
            device: device, layer: .letters, showsGlobe: true, showsEmoji: true, showsGlobeKey: true,
            showsNumberRow: true, leadingButton: .hidden)
        numberRow = all.showsNumberRow
        emojiKey = all.showsEmoji
        globeKey = all.showsGlobeKey
        leadingButton = all.leadingButton == .hidden
        arrangesBottomRow = device == .phone
        recordKey = LayoutContext(device: device, layer: .letters, showsGlobe: true, showsMicKey: true).showsMicKey
        split = LayoutContext(device: device, layer: .letters, isLandscape: true, isOpen: true).allowsSplit
        oneHanded = LayoutContext(device: device, layer: .letters).allowsOneHanded
        let upright = Size(width: min(screen.width, screen.height), height: max(screen.width, screen.height))
        largePanels = !KeyboardGeometry(
            LayoutContext(device: device, layer: .letters), screen: upright, style: .current
        ).metrics.toolbar.isCompact
    }
}

/// What shows above a key as you press it, each choice drawn.
private struct StopAnimationPicker: View {
    private let model = SettingsModel.shared

    var body: some View {
        Box(
            header: LabL10n.text("Stop Animation"),
            footer: LabL10n.text("How the recording goes back into the mic when you stop dictating.")
        ) {
            ForEach(StopAnimation.allCases, id: \.self) { animation in
                ChoiceRow(
                    title: animation.title, detail: Self.detail(of: animation),
                    picked: model.settings.stopAnimation == animation
                ) {
                    model.update { $0.stopAnimation = animation }
                }
            }
        }
    }

    static func detail(of animation: StopAnimation) -> String {
        switch animation {
        case .squeeze: "The bars rush into the mic, which circles while it writes."
        case .drain: "The red drains into the mic, which glows while it writes."
        case .card: "The recording folds into a card and lifts away."
        }
    }
}

private struct CharacterPreviewPicker: View {
    private let model = SettingsModel.shared

    var body: some View {
        Box(header: LabL10n.text("Character Preview")) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(CharacterPreview.allCases, id: \.self) { preview in
                    Button {
                        model.update { $0.characterPreview = preview }
                    } label: {
                        VStack(spacing: 10) {
                            PreviewDrawing(preview: preview)
                            Text(LabL10n.text(preview.title)).font(.subheadline)
                            Radio(picked: model.settings.characterPreview == preview)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(LabL10n.text(preview.title))
                    .accessibilityAddTraits(
                        model.settings.characterPreview == preview ? [.isSelected, .isButton] : .isButton)
                }
            }
            .padding(.vertical, 18)
            .padding(.horizontal, 8)
        }
    }
}

/// A key and what pressing it shows above it, drawn small, as Raycast's picker draws them.
private struct PreviewDrawing: View {
    let preview: CharacterPreview

    var body: some View {
        let key = Color.appSecondary.opacity(0.45)
        let bubble = Color.appSecondary.opacity(0.7)
        ZStack(alignment: .bottom) {
            switch preview {
            case .none:
                letter.frame(width: 38, height: 40).background(key, in: .rect(cornerRadius: 7))
            case .detached:
                VStack(spacing: 5) {
                    letter.font(.title3).frame(width: 52, height: 42).background(bubble, in: .rect(cornerRadius: 9))
                    letter.frame(width: 38, height: 40).background(key, in: .rect(cornerRadius: 7))
                }
            case .attached:
                UnevenRoundedRectangle(
                    topLeadingRadius: 9, bottomLeadingRadius: 7, bottomTrailingRadius: 7, topTrailingRadius: 9
                )
                .fill(bubble)
                .frame(width: 52, height: 88)
                .mask {
                    VStack(spacing: 0) {
                        Rectangle().frame(width: 52, height: 48)
                        Rectangle().frame(width: 38, height: 40)
                    }
                }
                .overlay(alignment: .top) { letter.font(.title3).padding(.top, 10) }
            }
        }
        .frame(height: 90, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private var letter: some View { Text("q").foregroundStyle(.primary) }
}

/// Levels as stops on one track, Standard in the middle, named at its ends.
struct StopSlider<Level: Hashable>: View {
    let title: String
    let label: String
    @Binding var level: Level
    let levels: [Level]
    let name: (Level) -> String
    let ends: (low: String, high: String)
    var picked: (Level) -> Void = { _ in }
    private let thumb: CGFloat = 28

    private var index: Int { levels.firstIndex(of: level) ?? levels.count / 2 }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(LabL10n.text(title)).foregroundStyle(.primary)
                Spacer()
                Text(LabL10n.text(name(level))).foregroundStyle(Color.appSecondary)
            }
            GeometryReader { geometry in
                let step = (geometry.size.width - thumb) / CGFloat(levels.count - 1)
                let x = thumb / 2 + CGFloat(index) * step
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.appDivider).frame(height: 4)
                    Capsule().fill(Color.blue).frame(width: x, height: 4)
                    ForEach(levels.indices, id: \.self) { stop in
                        Circle()
                            .fill(stop <= index ? Color.blue : Color.appSecondary.opacity(0.45))
                            .frame(width: 8, height: 8)
                            .position(x: thumb / 2 + CGFloat(stop) * step, y: thumb / 2)
                    }
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .frame(width: thumb, height: thumb)
                        .position(x: x, y: thumb / 2)
                }
                .frame(height: thumb)
                .contentShape(.rect)
                .onTapGesture { location in pick(stop(at: location.x, step: step)) }
                .gesture(
                    DragGesture(minimumDistance: 8).onChanged { drag in
                        guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                        pick(stop(at: drag.location.x, step: step))
                    }
                )
                .animation(.snappy(duration: 0.18), value: index)
            }
            .frame(height: thumb)
            HStack {
                Text(LabL10n.text(ends.low))
                Spacer()
                Text(LabL10n.text(ends.high))
            }
            .overlay { Text("Standard") }
            .font(.footnote)
            .foregroundStyle(Color.appSecondary)
        }
        .row()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LabL10n.text(label))
        .accessibilityValue(LabL10n.text(name(level)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: pick(index + 1)
            case .decrement: pick(index - 1)
            @unknown default: break
            }
        }
    }

    private func stop(at x: CGFloat, step: CGFloat) -> Int {
        Int(((x - thumb / 2) / step).rounded())
    }

    private func pick(_ stop: Int) {
        let next = levels[min(max(stop, 0), levels.count - 1)]
        guard next != level else { return }
        level = next
        picked(next)
    }
}

/// The key haptics' strengths, each stop tapping at its strength as it's picked, so the levels can be felt apart.
struct HapticSlider: View {
    @Binding var level: HapticFeedback
    @State private var haptics = KeyHaptics()

    var body: some View {
        StopSlider(
            title: LabL10n.text("Strength"), label: "Haptic Strength", level: $level, levels: HapticFeedback.levels,
            name: \.title,
            ends: ("Lighter", "Stronger")
        ) { picked in
            haptics.strength = Float(picked.strength)
            haptics.play(.input)
        }
    }
}

/// A row whose value opens a menu of the others, as Raycast's pop-up rows do.
struct MenuRow<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let choices: [Value]
    let label: (Value) -> String

    var body: some View {
        Menu {
            Picker(LabL10n.text(title), selection: $selection) {
                ForEach(choices, id: \.self) { Text(LabL10n.text(label($0))).tag($0) }
            }
        } label: {
            HStack {
                Text(LabL10n.text(title)).foregroundStyle(.primary)
                Spacer()
                Text(LabL10n.text(label(selection))).foregroundStyle(Color.appSecondary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appSecondary)
            }
            .row()
        }
        .buttonStyle(.plain)
    }
}

struct FeedbackSettings: View {
    private let model = SettingsModel.shared
    private let status = AppStatus.shared
    @AppStorage("hapticsBeforeOff") private var lastLevel = HapticFeedback.standard

    private var hapticsOn: Binding<Bool> {
        Binding {
            model.settings.haptics != .off
        } set: { on in
            if !on { lastLevel = model.settings.haptics }
            withAnimation(.snappy) { model.update { $0.haptics = on ? lastLevel : .off } }
        }
    }

    var body: some View {
        if ThisDevice.hasHaptics {
            Box(
                header: LabL10n.text("Haptics"),
                footer: status.fullAccess
                    ? "Standard is Apple’s keyboard’s own tap. Each step taps as you pick it."
                    : "Haptics need Allow Full Access."
            ) {
                ToggleRow(title: LabL10n.text("Key Haptics"), isOn: hapticsOn)
                if model.settings.haptics != .off {
                    HapticSlider(level: model.binding(\.haptics))
                }
                if !status.fullAccess {
                    ActionRow(title: LabL10n.text("Allow Full Access"), symbol: "arrow.up.forward") {
                        AppStatus.openSettings()
                    }
                }
            }
        }
        Box {
            ToggleRow(
                title: LabL10n.text("Sound"),
                detail: "Apple’s key sounds, while Sound is on in iOS Settings › Sounds & Haptics › Keyboard Feedback.",
                isOn: model.binding(\.sound))
        }
    }
}
