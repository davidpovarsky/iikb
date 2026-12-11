import KeyboardCore
import KeyboardStore
import KeyboardUI
import SwiftUI
import VoiceModels

/// Every setting in the app, in one list: the keyboard's, voice typing's, and iikb's own, a page each. Wide, the list
/// takes the first pane and the picked page the second; elsewhere a page opens on its own.
struct SettingsPage: View {
    enum Page: String, CaseIterable, Hashable {
        case appearance, customKeys, languages, typing, feedback, snippets, quicklinks, media, voice, writing,
            dictionary,
            chatAccounts, sources, access, tabBar, privacy, changelog, about

        static let sections: [(title: String, pages: [Page])] = [
            ("Navigation", [.tabBar]),
            ("Keyboard", [.appearance, .customKeys, .media, .languages, .typing, .feedback, .snippets, .quicklinks]),
            ("Voice Typing", [.voice, .writing, .dictionary]),
            ("Niv", [.chatAccounts, .sources, .access, .privacy, .changelog, .about]),
        ]

        var title: String {
            switch self {
            case .appearance: "Appearance"
            case .customKeys: "Custom Keys"
            case .media: "Media"
            case .languages: "Languages"
            case .typing: "Typing"
            case .feedback: ThisDevice.hasHaptics ? "Sound & Haptics" : "Sound"
            case .snippets: "Snippets"
            case .quicklinks: "Quicklinks"
            case .voice: "Voice"
            case .writing: "Writing Style"
            case .dictionary: "Dictation Dictionary"
            case .chatAccounts: "Extensions"
            case .sources: "Sources"
            case .access: "Keyboard Access"
            case .tabBar: "Tab Bar"
            case .privacy: "Privacy & Data"
            case .changelog: "Changelog"
            case .about: "About iikb"
            }
        }

        var glyph: (String, Color) {
            switch self {
            case .appearance: ("paintpalette.fill", .purple)
            case .customKeys: ("keyboard.fill", .mint)
            case .media: ("photo.on.rectangle", .blue)
            case .languages: ("globe", .blue)
            case .typing: ("character.cursor.ibeam", .cyan)
            case .feedback: (ThisDevice.hasHaptics ? "hand.tap.fill" : "speaker.wave.2.fill", .pink)
            case .snippets: ("text.quote", .blue)
            case .quicklinks: ("link", .green)
            case .voice: ("waveform", .red)
            case .writing: ("textformat", .orange)
            case .dictionary: ("character.book.closed.fill", .brown)
            case .chatAccounts: ("bubble.left.and.bubble.right.fill", .green)
            case .sources: ("antenna.radiowaves.left.and.right", .teal)
            case .access: ("switch.2", .indigo)
            case .tabBar: ("rectangle.split.3x1", .indigo)
            case .privacy: ("hand.raised.fill", .blue)
            case .changelog: ("clock.arrow.circlepath", .orange)
            case .about: ("info", .gray)
            }
        }

        /// What the page is set to, beside it in the list and on Home's card for it.
        @MainActor var value: String? {
            let model = SettingsModel.shared
            let settings = model.settings
            let words = VoiceVocabulary.shared.vocabulary.terms.count
            return switch self {
            case .appearance: settings.theme.title
            case .languages: settings.languages.map(\.name).joined(separator: ", ")
            case .typing: settings.autoCorrection ? "Auto-Correction On" : "Auto-Correction Off"
            case .customKeys, .media, .tabBar, .privacy, .changelog: nil
            case .feedback: ThisDevice.hasHaptics ? settings.haptics.title : settings.sound ? "On" : "Off"
            case .snippets: model.snippets.isEmpty ? "None" : model.snippets.count.formatted()
            case .quicklinks: model.quicklinks.isEmpty ? "None" : model.quicklinks.count.formatted()
            case .voice: VoiceModel.shared.model.title
            case .writing: settings.dictationStyle.title
            case .dictionary: words == 1 ? "1 " + LabL10n.text("word") : words.formatted() + " " + LabL10n.text("words")
            case .chatAccounts: model.chatAccounts.isEmpty ? "None" : model.chatAccounts.count.formatted()
            case .sources: model.sources.isEmpty ? "None" : model.sources.count.formatted()
            case .access: AppStatus.shared.isSetUp ? "All Set" : "Needs Setup"
            case .about: AboutPage.version
            }
        }

        /// The keyboard's pages show iikb drawn as their settings make it, with a field to try it.
        var showsKeyboard: Bool { [.appearance, .customKeys, .languages, .typing, .feedback].contains(self) }

        /// Whether the page opens on a box's header, which beside the list sits level with the list's first header.
        @MainActor var opensOnHeader: Bool {
            switch self {
            case .voice, .privacy, .changelog: true
            case .sources: !SettingsModel.shared.sources.isEmpty
            case .chatAccounts: !SettingsModel.shared.chatAccounts.isEmpty
            default: false
            }
        }
    }

    @Bindable private var router = Router.shared
    @Environment(\.arrangement) private var arrangement
    private let model = SettingsModel.shared

    private var beside: Bool { arrangement == .side }

    /// How far a box's first row sits under the top of its header, so a page without one starts level with the list's
    /// first box.
    private static var header: CGFloat { UIFont.preferredFont(forTextStyle: .subheadline).lineHeight.rounded(.up) + 8 }

    var body: some View {
        NavigationStack(path: beside ? .constant([]) : $router.settingsPath) {
            Group {
                if beside {
                    let picked = router.settingsPath.last ?? .appearance
                    Panes(list: true) {
                        SettingsList(picked: picked) { router.settingsPath = [$0] }
                    } second: {
                        SettingsContent(page: picked, top: picked.opensOnHeader ? 4 : 4 + Self.header).id(picked)
                    }
                } else {
                    SettingsList(picked: nil) { router.settingsPath = [$0] }
                        .navigationDestination(for: Page.self) { page in
                            SettingsContent(page: page, top: 8).pushedPage(LabL10n.text(page.title)).backInSideBar(
                                LabL10n.text(page.title))
                        }
                }
            }
            .appPage()
            .navigationTitle("Settings")
            .toolbarTitleDisplayMode(.inlineLarge)
        }
        .onAppear { model.reload() }
        .sheet(item: $router.editor) { $0.view }
    }
}

/// The settings' pages under their sections, each with what it's set to; wide, the picked one is filled.
private struct SettingsList: View {
    typealias Page = SettingsPage.Page

    let picked: Page?
    let open: (Page) -> Void

    var body: some View {
        Column(top: 4) {
            ForEach(Page.sections, id: \.title) { section in
                Box(header: section.title) {
                    ForEach(section.pages, id: \.self) { page in
                        Button {
                            open(page)
                        } label: {
                            row(page)
                        }
                        .buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .background(page == picked ? Color.appPicked : .clear)
                        .accessibilityIdentifier(page.rawValue)
                        .accessibilityAddTraits(page == picked ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func row(_ page: Page) -> some View {
        HStack(spacing: 14) {
            Glyph(symbol: page.glyph.0, color: page.glyph.1)
            Text(LabL10n.text(page.title)).foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let value = page.value {
                Text(LabL10n.text(value))
                    .foregroundStyle(Color.appSecondary)
                    .lineLimit(1)
            }
            if picked == nil {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}

/// One settings page, on its own or in the second pane.
struct SettingsContent: View {
    let page: SettingsPage.Page
    var top: CGFloat = 8

    var body: some View {
        Column(top: top) {
            if page.showsKeyboard { TryPreview() }
            switch page {
            case .appearance: AppearanceSettings()
            case .customKeys: CustomKeysSettings()
            case .media: KeyboardMediaSettings()
            case .languages: LanguageSettings()
            case .typing: TypingSettings()
            case .feedback: FeedbackSettings()
            case .snippets: SnippetsPage()
            case .quicklinks: QuicklinksPage()
            case .voice: VoiceSettings()
            case .writing: WritingSettings()
            case .dictionary: VocabularyView()
            case .chatAccounts: ServicesPage<ChatAccount>()
            case .sources: ServicesPage<Source>()
            case .access: SetupPage()
            case .tabBar: TabBarSettings()
            case .privacy: PrivacyPage()
            case .changelog: ChangelogPage()
            case .about: AboutPage()
            }
        }
    }
}
