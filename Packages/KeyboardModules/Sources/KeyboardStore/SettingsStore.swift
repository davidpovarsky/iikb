import Foundation
import KeyboardCore
import notify

/// Settings travel from the app to the keyboard through the App Group, but iOS deletes the group's container whenever
/// an install leaves no app claiming the group, and the keyboard can write it only with Full Access. So each side also
/// keeps its own copy of every value and takes the group's only when the group holds one it hasn't seen: a missing
/// value changes nothing, and a side that may write the group puts its copy back. The app tells a keyboard that's up
/// with a Darwin notification each time it keeps them, as on the open iPhone Duo, where the app sits beside the keys.
public enum SettingsStore {
    public static let toggles: [(key: String, path: WritableKeyPath<KeyboardSettings, Bool>)] = [
        ("autoCapitalization", \.autoCapitalization),
        ("autoCorrection", \.autoCorrection),
        ("capsLock", \.capsLock),
        ("smartPunctuation", \.smartPunctuation),
        ("periodShortcut", \.periodShortcut),
        ("predictiveText", \.predictiveText),
        ("cloudHebrewPrediction", \.cloudHebrewPrediction),
        ("sessionLog", \.sessionLog),
        ("slideToType", \.slideToType),
        ("sound", \.sound),
        ("emojiKey", \.emojiKey),
        ("micKey", \.micKey),
        ("numberRow", \.numberRow),
        ("numberHints", \.numberHints),
        ("split", \.split),
        ("compactPanels", \.compactPanels),
        ("dictationButton", \.dictationButton),
        ("periodKey", \.periodKey),
        ("snippetKey", \.snippetKey),
        // WHY: the key the action row was kept under, so whoever had it on keeps their actions, now in the bar.
        ("actionRow", \.actionsInBar),
    ]

    /// The settings with a value picked from a list, each kept as its raw value. Character Preview and Haptic Feedback
    /// were switches under their old keys, which stand in until a new value is kept.
    private static let hebrewPrediction = Choice(key: "hebrewPredictionMode", path: \.hebrewPredictionMode)
    private static let padKeyboardPresentation = Choice(key: "padKeyboardPresentation", path: \.padKeyboardPresentation)
    private static let theme = Choice(key: "theme", path: \.theme)
    private static let themeAppearance = Choice(key: "themeAppearance", path: \.themeAppearance)
    private static let stopAnimation = Choice(key: "stopAnimation", path: \.stopAnimation)
    private static let characterPreview = Choice(
        key: "characterPreviewStyle", path: \.characterPreview, switchKey: "characterPreview", on: .attached,
        off: CharacterPreview.none)
    private static let haptics = Choice(
        key: "hapticFeedback", path: \.haptics, switchKey: "haptics", on: .standard, off: .off)
    private static let keySpacing = Choice(key: "keySpacing", path: \.keySpacing)
    private static let keyRoundness = Choice(key: "keyRoundness", path: \.keyRoundness)
    private static let dictationStyle = Choice(key: "writingStyle", path: \.dictationStyle)
    private static let dictationEditing = Choice(
        key: "dictationEditing", path: \.dictationEditing, switchKey: "keepsUmAndUh", on: .asSaid, off: .light)
    private static let dictationLists = Choice(
        key: "spokenLists", path: \.dictationLists, switchKey: "dictationLists", on: .numbered, off: .off)
    /// WHY: a key of its own, not Keyboard Menu's, whose Hold 123 never hid the More button on iOS, so no one who picked
    /// it loses the menu.
    private static let leadingButton = Choice(key: "leadingButton", path: \.leadingButton)
    private static let actions = Order(key: "actionsV2", path: \.actions)
    private static let aroundSpace = Order(key: "aroundSpace", path: \.aroundSpace)
    private static let clipboardLength = Choice(key: "clipboardLength", path: \.clipboardLength)
    private static let currency = Choice(key: "currency", path: \.currency)
    private static let emojiGrid = Choice(key: "emojiGrid", path: \.emojiGrid)
    /// Globe Key was a switch, turned off to stop taps landing on the globe, which Spacer now does with the globe kept.
    private static let globeKey = Choice(
        key: "globe", path: \.globeKey, switchKey: "globeKey", on: .switches, off: .spacer)
    private static let snippetExpansion = Choice(key: "snippetExpansion", path: \.snippetExpansion)
    private static let choices: [any Picked] = [
        theme, themeAppearance, stopAnimation, characterPreview, haptics, keySpacing, keyRoundness, dictationStyle,
        dictationEditing, dictationLists, leadingButton, clipboardLength, globeKey, actions, aroundSpace,
        currency, emojiGrid, snippetExpansion, hebrewPrediction, padKeyboardPresentation,
    ]
    private static let skinToneKey = "skinTone"
    private static let customEmojiKey = "customEmoji"
    private static let appWritingStylesKey = "appWritingStyles"
    /// Text Mode, a setting of its own until the style took its words, now only words kept apart (`KeyboardSettings.fold`).
    private static let textModeKey = "textMode"

    private static let oneHandedKey = "oneHanded"
    private static let languagesKey = "languages"
    /// The one language picked, as builds before several kept it.
    private static let languageKey = "language"
    private static let snippetPrefixKey = "snippetPrefix"
    private static let layoutKey = "layout"
    private static let keepMicOnKey = "keepMicOn"
    private static let microphoneKey = "microphone"
    private static let voiceModelKey = "voiceModel"
    private static let enabledExtensionsKey = "enabledExtensions"
    private static let voiceSessionKey = "voiceSession"

    public static var voiceSession: String? { value(forKey: voiceSessionKey, sharing: true) as? String }

    public static var voiceEnabled: Bool { isEnabled(.voice) }

    public static func isEnabled(_ id: ExtensionID) -> Bool {
        let ids = value(forKey: enabledExtensionsKey, sharing: true) as? [String]
        return ids?.contains(id.rawValue) ?? KeyboardSettings.initial.extensions.contains(id)
    }

    private static var group: UserDefaults { UserDefaults(suiteName: AppGroup.id) ?? .standard }
    private static var own: UserDefaults { .standard }
    private static let localLogKey = "sessionLog.localOnly"

    public static func load(sharing: Bool = true) -> KeyboardSettings {
        var settings = KeyboardSettings.initial
        for (key, path) in toggles {
            if path == \.sessionLog {
                settings.sessionLog = sharing ? sessionLogStatus().generation != nil : own.bool(forKey: localLogKey)
            } else if let value = value(forKey: key, sharing: sharing) as? Bool {
                settings[keyPath: path] = value
            }
        }
        settings.oneHanded = (value(forKey: oneHandedKey, sharing: sharing) as? String).flatMap(OneHanded.init) ?? .off
        let ids =
            value(forKey: languagesKey, sharing: sharing) as? [String]
            ?? (value(forKey: languageKey, sharing: sharing) as? String).map { [$0] } ?? []
        let languages = ids.compactMap { id in Language.all.first { $0.id == id } }
        settings.languages = languages.isEmpty ? [.hebrew] : languages
        if let prefix = value(forKey: snippetPrefixKey, sharing: sharing) as? String { settings.snippetPrefix = prefix }
        settings.layout = (value(forKey: layoutKey, sharing: sharing) as? String).flatMap { $0.isEmpty ? nil : $0 }
        if value(forKey: actions.key, sharing: sharing) == nil {
            let old =
                (value(forKey: "actions", sharing: sharing) as? [String])?.compactMap(Panel.init(rawValue:))
                ?? Panel.standardActions
            let migrated = KeyboardSettings.migratedMediaActions(old)
            set(migrated.map(\.rawValue), forKey: actions.key, sharing: sharing)
        }
        for choice in choices { choice.load(into: &settings, sharing: sharing) }
        settings.skinTone = (value(forKey: skinToneKey, sharing: sharing) as? String).flatMap(SkinTone.init)
        settings.customEmoji = value(forKey: customEmojiKey, sharing: sharing) as? [String] ?? []
        settings.appDictationStyles = (value(forKey: appWritingStylesKey, sharing: sharing) as? [String: String] ?? [:])
            .compactMapValues(DictationStyle.init)
        if let words = (value(forKey: textModeKey, sharing: sharing) as? String).flatMap(DictationTextMode.init) {
            settings.fold(words)
            if settings.dictationWords == nil {
                set(settings.dictationStyle.rawValue, forKey: dictationStyle.key, sharing: sharing)
                forget(textModeKey, sharing: sharing)
            }
        }
        if let raw = value(forKey: enabledExtensionsKey, sharing: sharing) as? [String] {
            settings.extensions = Set(raw.compactMap(ExtensionID.init))
        }
        return settings
    }

    /// Typing log consent changes only through an explicit choice, never from a settings snapshot.
    public static func save(_ settings: KeyboardSettings) {
        defer { notify_post(changed) }
        for (key, path) in toggles where path != \.sessionLog { set(settings[keyPath: path], forKey: key) }
        set(settings.oneHanded)
        set(settings.languages.map(\.id), forKey: languagesKey)
        set(settings.snippetPrefix, forKey: snippetPrefixKey)
        set(settings.layout ?? "", forKey: layoutKey)
        for choice in choices { choice.save(settings) }
        set(settings.skinTone?.rawValue ?? "", forKey: skinToneKey)
        set(settings.customEmoji, forKey: customEmojiKey)
        set(settings.appDictationStyles.mapValues(\.rawValue), forKey: appWritingStylesKey)
        if let words = settings.dictationWords {
            set(words.rawValue, forKey: textModeKey)
        } else {
            forget(textModeKey, sharing: true)
        }
        if !settings.extensions.contains(.voice), voiceEnabled {
            set(UUID().uuidString, forKey: voiceSessionKey)
        }
        set(settings.extensions.map(\.rawValue).sorted(), forKey: enabledExtensionsKey)
    }

    static let changed = "com.itorah.niv.settings"

    /// Calls `handler` on the main queue each time the app keeps the settings, until the token is cancelled with
    /// `Dictation.stopObserving`.
    public static func observe(_ handler: @escaping @MainActor @Sendable () -> Void) -> Int32 {
        var token: Int32 = 0
        notify_register_dispatch(changed, &token, .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
        return token
    }

    private static let startLogMaintenance: Void = {
        MemoryStore.queue.async {
            SessionLogs.store.maintain()
        }
    }()

    private static func sessionLogStatus() -> SessionLogs.Status {
        if Bundle.main.bundleURL.pathExtension == "app" { _ = startLogMaintenance }
        guard let enabled = SessionLogs.legacyOptIn, let shared = UserDefaults(suiteName: AppGroup.id) else {
            return SessionLogs.status
        }
        return SessionLogs.store.status(legacyOptIn: enabled) {
            publishSessionLog(enabled, shared: shared)
        }
    }

    private static func publishSessionLog(_ enabled: Bool, shared: UserDefaults) {
        SessionLogs.publishLegacy(enabled, shared: shared)
        notify_post(changed)
    }

    @discardableResult public static func setSessionLog(_ enabled: Bool) -> Bool {
        guard let shared = UserDefaults(suiteName: AppGroup.id) else { return false }
        if enabled {
            switch sessionLogStatus() {
            case .unavailable, .pendingDeletion: return false
            case .off, .enabled: break
            }
        }
        return SessionLogs.store.change(enabled) {
            publishSessionLog(enabled, shared: shared)
        }
    }

    public static func deleteSessionLogs() -> Bool {
        guard let shared = UserDefaults(suiteName: AppGroup.id) else { return false }
        return SessionLogs.store.deleteAll(
            legacyOptIn: { SessionLogs.legacyOptIn },
            publish: { publishSessionLog($0, shared: shared) })
    }

    public static func set(_ value: Bool, for path: WritableKeyPath<KeyboardSettings, Bool>, sharing: Bool = true) {
        if path == \.sessionLog {
            if sharing {
                setSessionLog(value)
            } else {
                own.set(value, forKey: localLogKey)
            }
            return
        }
        guard let key = toggles.first(where: { $0.path == path })?.key else { return }
        set(value, forKey: key, sharing: sharing)
    }

    /// Keeps one value picked from a list, as the keyboard's menu picks a theme, and tells the app and every keyboard
    /// that's up, as `save` does.
    public static func set<Value: RawRepresentable<String>>(
        _ value: Value, for path: WritableKeyPath<KeyboardSettings, Value>, sharing: Bool
    ) {
        guard let choice = choices.first(where: { $0.keyPath == path }) else { return }
        set(value.rawValue, forKey: choice.key, sharing: sharing)
        notify_post(changed)
    }

    /// Keeps the writing style picked in the keyboard's bar for `app`, the app it's in, or nil to have it follow the
    /// default again. Tells the app and every keyboard that's up, as `save` does.
    public static func set(_ style: DictationStyle?, in app: String, sharing: Bool) {
        var styles = load(sharing: sharing).appDictationStyles
        styles[app] = style
        set(styles.mapValues(\.rawValue), forKey: appWritingStylesKey, sharing: sharing)
        notify_post(changed)
    }

    public static func set(_ oneHanded: OneHanded, sharing: Bool = true) {
        set(oneHanded.rawValue, forKey: oneHandedKey, sharing: sharing)
    }

    /// Seconds the app keeps the microphone on after you dictate (`Dictation.micChoices`). Only the app reads it.
    public static var keepMicOn: Int {
        get { value(forKey: keepMicOnKey, sharing: true) as? Int ?? Dictation.micDefault }
        set { set(newValue, forKey: keepMicOnKey) }
    }

    /// The microphone picked to dictate with, nil to leave it to iikb's automatic choice. The keyboard asks WebKit for it
    /// by name when it dictates itself.
    public static var microphone: PickedMicrophone? {
        get { (value(forKey: microphoneKey, sharing: true) as? [String: String]).flatMap(PickedMicrophone.init) }
        set { set(newValue?.stored ?? [:], forKey: microphoneKey) }
    }

    /// The voice model picked in Settings › Voice, as VoiceCore's `SpeechModel` names it: the app writes with it, and so
    /// does the keyboard when it writes a dictation down itself.
    public static var voiceModel: String? {
        get { value(forKey: voiceModelKey, sharing: true) as? String }
        set {
            set(newValue ?? "", forKey: voiceModelKey)
            notify_post(changed)
        }
    }

    /// The keyboard itself can switch its two built-in languages without Full Access.
    public static func selectBuiltInLanguage(_ language: Language, sharing: Bool) {
        guard language == .hebrew || language == .english else { return }
        let selected = load(sharing: sharing).languages
        let ids = selected.count > 1 ? [language.id] + selected.filter { $0 != language }.map(\.id) : [language.id]
        set(ids, forKey: languagesKey, sharing: sharing)
        set("", forKey: layoutKey, sharing: sharing)
        if sharing { notify_post(changed) }
    }

    public static func reset(to settings: KeyboardSettings = .initial) {
        setSessionLog(settings.sessionLog)
        save(settings)
        keepMicOn = Dictation.micDefault
        microphone = nil
    }

    package static func value(forKey key: String, sharing: Bool) -> Any? {
        let seen = "seen." + key
        if sharing, let shared = group.object(forKey: key) as? NSObject {
            if !shared.isEqual(own.object(forKey: seen)) {
                own.set(shared, forKey: seen)
                own.set(shared, forKey: key)
            }
        } else if sharing, let mine = own.object(forKey: key) {
            group.set(mine, forKey: key)
            own.set(mine, forKey: seen)
        }
        return own.object(forKey: key)
    }

    private static func forget(_ key: String, sharing: Bool) {
        own.removeObject(forKey: key)
        own.removeObject(forKey: "seen." + key)
        if sharing { group.removeObject(forKey: key) }
    }

    package static func set(_ value: Any, forKey key: String, sharing: Bool = true) {
        own.set(value, forKey: key)
        guard sharing else { return }
        group.set(value, forKey: key)
        own.set(value, forKey: "seen." + key)
    }
}

private protocol Picked: Sendable {
    var key: String { get }
    var keyPath: PartialKeyPath<KeyboardSettings> { get }
    func load(into settings: inout KeyboardSettings, sharing: Bool)
    func save(_ settings: KeyboardSettings)
}

private struct Choice<Value: RawRepresentable<String>>: Picked {
    let key: String
    let path: WritableKeyPath<KeyboardSettings, Value>
    var switchKey: String?
    var on, off: Value?

    init(
        key: String, path: WritableKeyPath<KeyboardSettings, Value>, switchKey: String? = nil, on: Value? = nil,
        off: Value? = nil
    ) {
        self.key = key
        self.path = path
        self.switchKey = switchKey
        self.on = on
        self.off = off
    }

    var keyPath: PartialKeyPath<KeyboardSettings> { path }

    func load(into settings: inout KeyboardSettings, sharing: Bool) {
        if let raw = SettingsStore.value(forKey: key, sharing: sharing) as? String {
            if let value = Value(rawValue: raw) { settings[keyPath: path] = value }
        } else if let switchKey, let old = SettingsStore.value(forKey: switchKey, sharing: sharing) as? Bool,
            let value = old ? on : off
        {
            settings[keyPath: path] = value
        }
    }

    func save(_ settings: KeyboardSettings) {
        SettingsStore.set(settings[keyPath: path].rawValue, forKey: key)
    }
}

/// A list of values picked and put in order, as Customize Actions keeps the actions, each kept as its raw value.
private struct Order<Value: RawRepresentable<String>>: Picked {
    let key: String
    let path: WritableKeyPath<KeyboardSettings, [Value]>

    var keyPath: PartialKeyPath<KeyboardSettings> { path }

    func load(into settings: inout KeyboardSettings, sharing: Bool) {
        guard let raw = SettingsStore.value(forKey: key, sharing: sharing) as? [String] else { return }
        settings[keyPath: path] = raw.compactMap { Value(rawValue: $0) }
    }

    func save(_ settings: KeyboardSettings) {
        SettingsStore.set(settings[keyPath: path].map(\.rawValue), forKey: key)
    }
}

/// A microphone picked in the app, kept by its port's UID and the name it had, so it stays picked while it's away.
public struct PickedMicrophone: Hashable, Sendable {
    public enum Kind: String, Sendable { case iPhone, bluetooth, other }

    public let uid: String
    public let name: String
    public let kind: Kind

    public init(uid: String, name: String, kind: Kind) {
        self.uid = uid
        self.name = name
        self.kind = kind
    }

    init?(_ stored: [String: String]) {
        guard let uid = stored["uid"], let name = stored["name"] else { return nil }
        self.init(uid: uid, name: name, kind: stored["kind"].flatMap(Kind.init) ?? .other)
    }

    var stored: [String: String] { ["uid": uid, "name": name, "kind": kind.rawValue] }
}
