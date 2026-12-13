import KeyboardCore
import KeyboardStore
import KeyboardUI
import SwiftUI
import UIKit

enum LaunchOptions {
    private static var defaults: UserDefaults { .standard }

    private static func integer(_ key: String) -> Int? {
        defaults.string(forKey: key).flatMap { Int($0) }
    }

    static var focus: Bool { defaults.bool(forKey: "iikbFocus") }
    /// `-iikbDictation listening`, `writing`, `loading` or `failed` shows the tab bar's `DictationBar` in that state, for
    /// screenshots, since a simulator's microphone can't be relied on to record.
    static var dictation: DictationBar.State? {
        switch defaults.string(forKey: "iikbDictation") {
        case "listening": .listening
        case "writing": .writing(waiting: nil)
        case "loading": .writing(waiting: "Model loading…")
        case "failed":
            .failed(
                title: LabL10n.text("Couldn’t listen"),
                reason: "iikb needs the microphone. Turn it on in Settings › Apps › iikb.")
        default: nil
        }
    }

    /// Seven seconds of a voice into the bar's waveform, for the listening screenshot.
    @MainActor static func speak(into bar: DictationBar) {
        bar.layoutIfNeeded()
        for step in 0..<82 {
            let wave = abs(sin(Double(step) * 0.55)) * (0.6 + 0.4 * abs(sin(Double(step) * 0.13)))
            bar.hear(Float(0.002 + 0.08 * wave * wave), recorded: Double(step + 1) * 0.085)
        }
    }
    /// `-iikbScrollToEnd YES` opens every page scrolled to its end, for screenshots of what sits above the tab bar.
    static var scrollsToEnd: Bool { defaults.bool(forKey: "iikbScrollToEnd") }
    /// The tab and page the app opens on: `-iikbTab transcripts`, `-iikbTaps YES` for Stats' Taps, `-iikbStats dictation`
    /// for another of its pills, `-iikbSettings typing` for a settings page (`YES` for the list), as `SettingsPage.Page`
    /// names them, or `-iikbLink niv://snippets/<id>` for a snippet's or quicklink's editor, as its `EditLink` opens it.
    static func route() {
        let router = Router.shared
        if let section = statsSection { return router.show(section) }
        if let link = defaults.string(forKey: "iikbLink").flatMap(URL.init(string:)).flatMap(EditLink.init) {
            return router.show(link)
        }
        if let page = defaults.string(forKey: "iikbSettings") {
            return router.show(.settings, settings: SettingsPage.Page(rawValue: page))
        }
        router.show(defaults.string(forKey: "iikbTab").flatMap(Router.Destination.init) ?? .home)
    }

    /// `-iikbTranscript YES` opens the newest transcript on its own page where it doesn't sit beside the list.
    static var opensTranscript: Bool { defaults.bool(forKey: "iikbTranscript") }

    static var statsSection: StatsPage.Section? {
        defaults.bool(forKey: "iikbTaps") ? .taps : defaults.string(forKey: "iikbStats").flatMap(StatsPage.Section.init)
    }
    /// `-iikbStatsComputer Mac` shows the computer you added by that name.
    static var statsComputer: String? { defaults.string(forKey: "iikbStatsComputer") }
    /// `-iikbAddComputer YES` opens Stats' Add Computer.
    static var addsComputer: Bool { defaults.bool(forKey: "iikbAddComputer") }

    static var tapsMode: TapMapView.Mode? {
        switch defaults.string(forKey: "iikbTapsMode") {
        case "heat": .heat
        case "aim": .aim
        case "accuracy": .accuracy
        default: nil
        }
    }
    static var tapsScroll: String? { defaults.string(forKey: "iikbTapsScroll") }
    static var tapsKey: String? { defaults.string(forKey: "iikbTapsKey") }
    /// `-iikbAppearance light` or `dark` draws the app, and the keyboard on its field, that way whatever the phone's set to.
    static var appearance: UIUserInterfaceStyle? {
        switch defaults.string(forKey: "iikbAppearance") {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
    static var orientation: UIInterfaceOrientationMask? {
        switch defaults.string(forKey: "iikbOrientation") {
        case "landscape": .landscapeRight
        case "portrait": .portrait
        default: nil
        }
    }

    /// `-iikbResetSettings YES` puts back Apple's keyboard settings, which the UI tests are written against, and forgets
    /// what iikb learned.
    static func resetSettingsIfAsked() {
        #if STAGE
            if defaults.string(forKey: "iikbResetSettings") == "demo" { return SettingsStore.reset() }
        #endif
        guard defaults.bool(forKey: "iikbResetSettings") else { return }
        SettingsStore.reset(to: KeyboardSettings())
        MemoryStore.reset()
    }

    /// `-iikbSnippets '{"snippets": [...], "quicklinks": [...]}'` keeps these in place of your snippets and quicklinks,
    /// for screenshots of made-up ones (shots/demo/make.py).
    static func applySnippets() {
        struct Kept: Decodable {
            var snippets: [Snippet]
            var quicklinks: [Quicklink]
        }
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: "-iikbSnippets"), at + 1 < arguments.count,
            let kept = try? JSONDecoder().decode(Kept.self, from: Data(arguments[at + 1].utf8))
        else { return }
        SnippetStore.save(kept.snippets)
        SnippetStore.save(kept.quicklinks)
    }

    /// `-iikbLanguage sv`, `-iikbOneHanded left` and `-iikbCompactPanels YES`, `-iikbAutoCapitalization YES`, `-iikbAutoCorrection YES`,
    /// `-iikbMicKey YES`, `-iikbPredictiveText NO`, `-iikbNumberHints YES` or Custom Keys' switches (`-iikbActionsInBar YES`,
    /// `-iikbPeriodKey YES`) or `-iikbSessionLog YES` set those settings for a test.
    static func applySettings() {
        if let hand = defaults.string(forKey: "iikbOneHanded").flatMap(OneHanded.init) { SettingsStore.set(hand) }
        if let language = defaults.string(forKey: "iikbLanguage") {
            var settings = SettingsStore.load()
            settings.languages = [.named(language)]
            settings.layout = nil
            SettingsStore.save(settings)
        }
        let toggles: [(String, WritableKeyPath<KeyboardSettings, Bool>)] = [
            ("iikbCompactPanels", \.compactPanels), ("iikbAutoCapitalization", \.autoCapitalization),
            ("iikbAutoCorrection", \.autoCorrection), ("iikbMicKey", \.micKey),
            ("iikbPredictiveText", \.predictiveText), ("iikbNumberHints", \.numberHints),
            ("iikbActionsInBar", \.actionsInBar),
            ("iikbPeriodKey", \.periodKey), ("iikbSnippetKey", \.snippetKey),
            ("iikbDictationButton", \.dictationButton), ("iikbSplit", \.split), ("iikbSessionLog", \.sessionLog),
        ]
        for (key, path) in toggles where defaults.object(forKey: key) != nil {
            SettingsStore.set(defaults.bool(forKey: key), for: path)
        }
    }

    /// `-iikbTheme mechanical -iikbThemeAppearance dark -iikbCharacterPreview detached -iikbNumberRow YES -iikbSkinTone medium
    /// -iikbKeySpacing tighter -iikbKeyRoundness rounder -iikbStopAnimation drain -iikbLanguage de -iikbLayout qwertz
    /// -iikbLeadingButton hidden -iikbAroundSpace period,space,emoji -iikbCurrency euro` set the
    /// keyboard's look for screenshots.
    static func applyLook() {
        var settings = SettingsStore.load()
        if let theme = defaults.string(forKey: "iikbTheme").flatMap(ThemeName.init) { settings.theme = theme }
        if let appearance = defaults.string(forKey: "iikbThemeAppearance").flatMap(ThemeAppearance.init) {
            settings.themeAppearance = appearance
        }
        if let stop = defaults.string(forKey: "iikbStopAnimation").flatMap(StopAnimation.init) {
            settings.stopAnimation = stop
        }
        if let preview = defaults.string(forKey: "iikbCharacterPreview").flatMap(CharacterPreview.init) {
            settings.characterPreview = preview
        }
        if defaults.object(forKey: "iikbNumberRow") != nil {
            settings.numberRow = defaults.bool(forKey: "iikbNumberRow")
        }
        if let tone = defaults.string(forKey: "iikbSkinTone") { settings.skinTone = SkinTone(rawValue: tone) }
        if let spacing = defaults.string(forKey: "iikbKeySpacing").flatMap(KeySpacing.init) {
            settings.keySpacing = spacing
        }
        if let roundness = defaults.string(forKey: "iikbKeyRoundness").flatMap(KeyRoundness.init) {
            settings.keyRoundness = roundness
        }
        if let language = defaults.string(forKey: "iikbLanguage") { settings.languages = [.named(language)] }
        if let layout = defaults.string(forKey: "iikbLayout") { settings.layout = layout.isEmpty ? nil : layout }
        if let button = defaults.string(forKey: "iikbLeadingButton").flatMap(LeadingButton.init) {
            settings.leadingButton = button
        }
        if let order = defaults.string(forKey: "iikbAroundSpace") {
            settings.aroundSpace = order.split(separator: ",").compactMap { BottomKey(rawValue: String($0)) }
        }
        if let currency = defaults.string(forKey: "iikbCurrency").flatMap(Currency.init) {
            settings.currency = currency
        }
        if settings != SettingsStore.load() { SettingsStore.save(settings) }
    }

    static func configure(_ field: UITextView) {
        if let value = integer("FullKeyboardType").flatMap(UIKeyboardType.init) { field.keyboardType = value }
        if let value = integer("iikbReturnKey").flatMap(UIReturnKeyType.init) { field.returnKeyType = value }
        if let value = integer("iikbKeyboardAppearance").flatMap(UIKeyboardAppearance.init) {
            field.keyboardAppearance = value
        }
        if let text = defaults.string(forKey: "iikbText") { field.text = text }
        if defaults.bool(forKey: "iikbSends") { sends(field) }
    }

    /// `-iikbSends YES`: return sends, emptying the field wherever the caret is, as a messaging app does, for
    /// scripts/edittest.
    private static func sends(_ field: UITextView) {
        field.returnKeyType = .send
        field.delegate = sender
    }

    @MainActor private static let sender = Sender()

    private final class Sender: NSObject, UITextViewDelegate {
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n" else { return true }
            textView.text = ""
            return false
        }
    }
}
