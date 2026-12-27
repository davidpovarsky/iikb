import KeyboardCore
import KeyboardStore
import SwiftUI
import VoiceModels

struct ExtensionsPage: View {
    @Environment(\.arrangement) private var arrangement
    private static let switches: [(id: ExtensionID, detail: String)] = [
        (.voice, "Dictate and open recent transcripts on the keyboard."),
        (.chats, "Read and reply to chats from the keyboard menu."),
    ]

    static var summary: String {
        let enabled = SettingsModel.shared.settings.extensions
        let titles = switches.filter { enabled.contains($0.id) }.map { LabL10n.text($0.id.title) }
        return titles.isEmpty ? "Off" : titles.joined(separator: ", ")
    }

    var body: some View {
        Box(header: "On the Keyboard") {
            ForEach(Self.switches, id: \.id) { item in
                ToggleRow(
                    title: item.id.title, detail: item.detail,
                    isOn: SettingsModel.shared.binding(\.extensions[enabled: item.id]))
                if item.id == .voice && SettingsModel.shared.settings.extensions.contains(.voice) {
                    Button {
                        if arrangement == .side {
                            Router.shared.settingsPath = [.voice]
                        } else {
                            Router.shared.settingsPath.append(.voice)
                        }
                    } label: {
                        HStack {
                            Text(LabL10n.text("Voice Model"))
                            Spacer(minLength: 8)
                            Text(VoiceModel.shared.model.title).foregroundStyle(Color.appSecondary)
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.appSecondary)
                        }
                        .row()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        ServicesPage<ChatAccount>()
    }
}

extension Set<ExtensionID> {
    fileprivate subscript(enabled id: ExtensionID) -> Bool {
        get { contains(id) }
        set {
            if newValue { insert(id) } else { remove(id) }
        }
    }
}

/// What Sources and Extensions share: a service you run, with a name, an address and an optional token, added in
/// Settings or from its link.
protocol Service: Hashable, Identifiable {
    var name: String { get }
    var url: URL { get }
    var token: String? { get }
    init(name: String, url: URL, token: String?)
    static var noun: String { get }
    static var about: String { get }
    @MainActor static var saved: [Self] { get }
    @MainActor static func save(_ service: Self, replacing old: Self?)
    @MainActor static func delete(_ service: Self)
}

extension Source: Service {
    static let noun = "Source"
    static let about =
        "A source is a service you run that Niv tells what you type. With Full Access on, each one gets the app’s bundle ID and the text of the field you’re typing in, never passwords or codes, and can answer with a hint above the keys. Tap a hint to hide it."
    static var saved: [Source] { SettingsModel.shared.sources }
    static func save(_ service: Source, replacing old: Source?) { SettingsModel.shared.save(service, replacing: old) }
    static func delete(_ service: Source) {
        if let index = saved.firstIndex(of: service) { SettingsModel.shared.delete([index]) }
    }
}

extension ChatAccount: Service {
    static let noun = "Chat Account"
    static let about =
        "Add a service you run to open its chats on the keyboard. With Full Access, Niv gets your chats from that service and sends it only the messages and photos you share there."
    static var saved: [ChatAccount] { SettingsModel.shared.chatAccounts }
    static func save(_ service: ChatAccount, replacing old: ChatAccount?) {
        SettingsModel.shared.save(service, replacing: old)
    }
    static func delete(_ service: ChatAccount) { SettingsModel.shared.delete(service) }
}

struct ServicesPage<Item: Service>: View {
    @State private var editing: Item?
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if !Item.saved.isEmpty {
                Box(header: "Your \(Item.noun)s") {
                    ForEach(Item.saved) { service in
                        Button {
                            editing = service
                        } label: {
                            HStack {
                                RowText(
                                    verbatim: service.name, detail: service.url.host() ?? service.url.absoluteString)
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.appSecondary)
                            }
                            .row()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Box(footer: Item.about) {
                ActionRow(title: "Add \(Item.noun)", symbol: "plus") { adding = true }
            }
        }
        .sheet(isPresented: $adding) { ServiceForm<Item>(service: nil) }
        .sheet(item: $editing) { ServiceForm(service: $0) }
    }
}

/// A service's name, address and token, checked before it's saved.
private struct ServiceForm<Item: Service>: View {
    let service: Item?
    @State private var name: String
    @State private var address: String
    @State private var token: String
    @Environment(\.dismiss) private var dismiss

    init(service: Item?) {
        self.service = service
        _name = State(initialValue: service?.name ?? "")
        _address = State(initialValue: service?.url.absoluteString ?? "https://")
        _token = State(initialValue: service?.token ?? "")
    }

    private var url: URL? {
        URL(string: address.trimmingCharacters(in: .whitespaces)).flatMap {
            Source.allows($0) && $0.host() != nil ? $0 : nil
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    private var problem: String? {
        if trimmedName.isEmpty { return nil }
        if Item.saved.contains(where: { $0.name == trimmedName && $0 != service }) {
            return "“\(trimmedName)” is already one of your \(Item.noun.lowercased())s."
        }
        if url == nil, address.count > "https://".count { return "The address needs to start with https://." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Column {
                Box(
                    footer: problem
                        ?? "Niv sends the token with each request so the service can tell it’s you."
                ) {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                        .row()
                    TextField("https://", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .row()
                    SecureField("Token (optional)", text: $token)
                        .textInputAutocapitalization(.never)
                        .row()
                }
                if let service {
                    Box {
                        ActionRow(title: "Delete \(Item.noun)", role: .destructive) {
                            Item.delete(service)
                            dismiss()
                        }
                    }
                }
            }
            .pushedPage(service == nil ? "Add \(Item.noun)" : "Edit \(Item.noun)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let url else { return }
                        Item.save(
                            Item(name: trimmedName, url: url, token: token.isEmpty ? nil : token), replacing: service)
                        dismiss()
                    }
                    .disabled(url == nil || trimmedName.isEmpty || problem != nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.appPage)
    }
}

/// The switches iOS keeps for iikb, each checked when iikb can tell.
struct SetupSteps: View {
    private let status = AppStatus.shared

    var body: some View {
        SetupStep(
            id: "added", done: status.isAdded, title: LabL10n.text("Add Niv"),
            detail: LabL10n.text(
                status.keyboardRegistered
                    ? "Keyboard detected on this device."
                    : status.keyboardObserved
                        ? "Keyboard detected during last use."
                        : "Keyboard not yet verified. Add it in Settings and open it once."))
        SetupStep(
            id: "full-access", done: status.fullAccess, title: LabL10n.text("Allow Full Access"),
            detail: LabL10n.text(
                status.accessObserved
                    ? (status.fullAccess
                        ? "Full Access observed in the keyboard."
                        : "Full Access was off when the keyboard was last opened.")
                    : "Full Access not yet verified. Open the keyboard after changing Settings."))
        SetupStep(
            id: "paste", done: status.pasteAllowed, title: LabL10n.text("Paste from Other Apps"),
            detail: LabL10n.text(
                status.pasteAllowed
                    ? "A clipboard read succeeded in the keyboard."
                    : "Paste permission not yet verified. Try pasting copied text in the keyboard.")
        ) { AppStatus.openPasteSetting() }
        if !status.groupAvailable {
            RowText(
                title: LabL10n.text("Shared data unavailable"),
                detail: LabL10n.text(
                    "The App Group cannot be reached. Check that signing preserves the same App Group for the app and extensions."
                )
            )
            .row()
            .accessibilityIdentifier("iikb.setup.shared-unavailable")
        }
    }
}

private struct SetupStep: View {
    let id: String
    let done: Bool
    let title: String
    let detail: String
    var open: @MainActor () -> Void = AppStatus.openSettings

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(done ? Color.green : Color.appSecondary)
                    .accessibilityHidden(true)
                RowText(title: title, detail: detail)
                Image(systemName: "arrow.up.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appSecondary)
                    .accessibilityHidden(true)
            }
            .row()
        }
        .buttonStyle(.plain)
        .accessibilityValue(LabL10n.text(done ? "Done" : "Not done"))
        .accessibilityIdentifier("iikb.setup." + id)
    }
}

struct SetupPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Box(
                footer:
                    LabL10n.text(
                        "iOS permission status reflects the last keyboard observation. Reopen the keyboard after changing Settings."
                    )
            ) {
                SetupSteps()
            }
            Box {
                ActionRow(title: LabL10n.text("Open Niv in Settings"), symbol: "arrow.up.forward") {
                    AppStatus.openSettings()
                }
            }
        }
    }
}

struct PrivacyPage: View {
    @State private var confirmsReset = false
    @State private var confirmsDelete = false
    @State private var confirmsDeleteTyping = false
    @State private var confirmsClearClipboard = false
    @State private var backup: Backup.Outcome?
    @State private var clipboard = ClipboardStore()
    @State private var unpinned = 0
    private let transcripts = Transcripts.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Box(header: String(format: LabL10n.text("What Leaves This %@"), ThisDevice.name)) {
                Label(
                    LabL10n.text(
                        Backup.isBuiltIn
                            ? "Learned words, app-specific language and emoji choices, typing counts, dictations and clipboard history stay here and on your backup server."
                            : "Learned words, app-specific language and emoji choices, typing counts, dictations and clipboard history stay here."
                    ),
                    systemImage: ThisDevice.symbol
                ).labelStyle(.aligned).row()
                Label(
                    LabL10n.text(
                        "Niv goes online to download its voice model, search GIFs, ask the App Store the names of apps you type in, and send the field’s text and app ID to sources you add."
                    ),
                    systemImage: "network"
                ).labelStyle(.aligned).row()
            }
            if Backup.isBuiltIn {
                Box(
                    header: LabL10n.text("Backup"),
                    footer:
                        String(
                            format: LabL10n.text(
                                "Niv sends what it keeps to your server each time it changes, and the server keeps every version, so a lost %@, a reinstall or a bug can’t take it."
                            ), ThisDevice.name
                        )
                ) {
                    switch backup {
                    case nil: RowText(title: LabL10n.text("Checking your server…")).row()
                    case .upToDate:
                        RowText(
                            title: LabL10n.text("Up to date"),
                            detail:
                                "Your dictations, Dictionary, clipboard and taps are there. The keyboard sends what it learns each time it closes."
                        ).row()
                    case .unreachable:
                        RowText(
                            title: LabL10n.text("Can’t reach your server"),
                            detail: "Niv sends what changed the next time it can."
                        ).row()
                    }
                }
                .task { backup = await Backup.sendApp() }
            }
            TypingLogBox()
            Box(
                footer:
                    LabL10n.text(
                        "Niv forgets the words it learned across apps and within each app, and where your thumbs land on each key. Your Dictionary stays."
                    )
            ) {
                ActionRow(title: LabL10n.text("Reset Learned Words and Taps"), role: .destructive) {
                    confirmsReset = true
                }
            }
            Box(
                footer:
                    String(
                        format: LabL10n.text(
                            "Deletes the counts Stats keeps of your typing on this %@: never what you typed, only how much, how fast and in which app."
                        ), ThisDevice.name
                    )
            ) {
                ActionRow(title: LabL10n.text("Delete Typing Stats"), role: .destructive) {
                    confirmsDeleteTyping = true
                }
            }
            Box(
                footer: transcripts.all.isEmpty
                    ? LabL10n.text("You haven’t dictated anything yet.")
                    : String(
                        format: LabL10n.text("Deletes all %1$@ transcripts and their sound from this %2$@."),
                        transcripts.all.count.formatted(), ThisDevice.name
                    )
            ) {
                ActionRow(title: LabL10n.text("Delete All Transcripts"), role: .destructive) { confirmsDelete = true }
                    .disabled(transcripts.all.isEmpty)
            }
            Box(
                footer: unpinned == 0
                    ? LabL10n.text("Your clipboard history has nothing to clear.")
                    : unpinned == 1
                        ? LabL10n.text("Deletes 1 item from your clipboard history. Pinned items stay.")
                        : String(
                            format: LabL10n.text(
                                "Deletes %@ items from your clipboard history. Pinned items stay."
                            ), unpinned.formatted()
                        )
            ) {
                ActionRow(title: LabL10n.text("Clear Clipboard History"), role: .destructive) {
                    confirmsClearClipboard = true
                }
                .disabled(unpinned == 0)
            }
        }
        .onAppear {
            clipboard.onChange = { unpinned = clipboard.history.items.filter { !$0.pinned }.count }
            clipboard.reload()
        }
        .confirmationDialog(
            LabL10n.text("Niv will forget the words it learned and everything it learned about your taps."),
            isPresented: $confirmsReset, titleVisibility: .visible
        ) {
            Button(LabL10n.text("Reset"), role: .destructive) { MemoryStore.reset() }
        }
        .confirmationDialog(
            String(format: LabL10n.text("Delete your typing stats from this %@?"), ThisDevice.name),
            isPresented: $confirmsDeleteTyping,
            titleVisibility: .visible
        ) {
            Button(LabL10n.text("Delete"), role: .destructive) { TypingStats.delete() }
        }
        .confirmationDialog(
            String(
                format: LabL10n.text("Delete all %1$@ transcripts from this %2$@?"),
                transcripts.all.count.formatted(), ThisDevice.name
            ),
            isPresented: $confirmsDelete, titleVisibility: .visible
        ) {
            Button(LabL10n.text("Delete All"), role: .destructive) { transcripts.deleteAll() }
        }
        .confirmationDialog(
            LabL10n.text("Clear your clipboard history?"), isPresented: $confirmsClearClipboard,
            titleVisibility: .visible
        ) {
            Button(LabL10n.text("Clear History"), role: .destructive) {
                clipboard.removeUnpinned()
            }
        }
    }
}

struct AboutPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 16) {
                Mark(size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Niv").font(.display(28)).tracking(-0.045 * 28)
                    Text(Self.version).foregroundStyle(Color.appSecondary)
                }
            }
            .padding(.horizontal, 4)
            #if canImport(FeedbackUI)
                ProblemReportBox()
            #endif
            Box(
                footer:
                    LabL10n.text(
                        "Niv is open source. Its own code is MIT-licensed; third-party libraries and data have separate licenses."
                    )
            ) {
                Link(destination: URL(string: "https://github.com/davidpovarsky/iikb/tree/niv-source-20261211-b27")!) {
                    HStack {
                        Text("Source Code").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(
                            Color.appSecondary)
                    }
                    .row()
                }
            }
            Box(
                footer: LabL10n.text(
                    "KenLM is licensed under LGPL-2.1-or-later. Source and rebuilding instructions are available for this version."
                )
            ) {
                Link(
                    destination: URL(
                        string:
                            "https://github.com/davidpovarsky/iikb/blob/niv-source-20261211-b27/docs/niv-source-and-licenses.md"
                    )!
                ) {
                    HStack {
                        Text(LabL10n.text("Source and Third-Party Licenses")).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(
                            Color.appSecondary)
                    }.row()
                }
                Link(
                    destination: URL(
                        string:
                            "https://github.com/davidpovarsky/iikb/blob/niv-source-20261211-b27/Packages/KeyboardModules/Vendor/NivKenLM/COPYING"
                    )!
                ) {
                    HStack {
                        Text("KenLM — LGPL 2.1").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(
                            Color.appSecondary)
                    }.row()
                }
                Link(
                    destination: URL(
                        string:
                            "https://github.com/davidpovarsky/iikb/blob/niv-source-20261211-b27/Packages/KeyboardModules/Vendor/NivSymSpellSwift/LICENSE"
                    )!
                ) {
                    HStack {
                        Text("SymSpellSwift — MIT").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(
                            Color.appSecondary)
                    }.row()
                }
            }
            Box(
                footer: LabL10n.text(
                    "Hebrew dictionary data adapted from the original sources. Dicta data is for non-commercial use only."
                )
            ) {
                Link(
                    destination: URL(
                        string: "https://android.googlesource.com/platform/packages/inputmethods/LatinIME/")!
                ) {
                    HStack {
                        Text("Android LatinIME — Apache 2.0")
                        Spacer()
                        Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(
                            Color.appSecondary)
                    }.row()
                }
                if LanguageFiles.includesDictaWordlist {
                    Link(destination: URL(string: "https://huggingface.co/datasets/dicta-il/wordlist")!) {
                        HStack {
                            Text("Dicta Wordlist — CC BY-NC 4.0")
                            Spacer()
                            Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(
                                Color.appSecondary)
                        }.row()
                    }
                }
            }
            Box {
                Link(
                    destination: URL(
                        string:
                            "https://github.com/AVGVSTVS96/iikb/blob/main/Packages/KeyboardModules/Sources/KeyboardEnglish/Resources/SWIPE-LICENSE"
                    )!
                ) {
                    HStack {
                        Text("Swipe typing powered by FUTO Swipe").foregroundStyle(.primary).multilineTextAlignment(
                            .leading)
                        Spacer()
                        Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(
                            Color.appSecondary)
                    }
                    .row()
                }
            }
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        return String(
            format: LabL10n.text("Version %@ (%@)"), info?["CFBundleShortVersionString"] as? String ?? "",
            info?["CFBundleVersion"] as? String ?? "")
    }
}

/// A label whose icon takes a fixed width, so the text of labels stacked in one card starts at the same place.
private struct AlignedLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            configuration.icon.frame(width: 24)
            configuration.title
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension LabelStyle where Self == AlignedLabel {
    fileprivate static var aligned: AlignedLabel { AlignedLabel() }
}

/// The app's navigation, separate from the keyboard's Appearance and Custom Keys.
struct TabBarSettings: View {
    @State private var restored = false

    var body: some View {
        Box(
            footer: restored
                ? "All tabs restored. Your data and keyboard settings are unchanged."
                : "Restore the original tab order and show every tab. Home and Settings are always available. This does not change your data or keyboard settings."
        ) {
            ActionRow(title: "Restore All Tabs", symbol: restored ? "checkmark" : "arrow.counterclockwise") {
                restored = Router.shared.restoreAllTabs()
            }
            .accessibilityIdentifier("niv.restoreTabs")
        }
    }
}
