import GameController
import KeyboardCore
import KeyboardEnglish
import KeyboardStore
import KeyboardUI
import OSLog
import UIKit

@MainActor
struct PasteOfferProviders {
    let generation = UUID()
    private(set) var items: [NSItemProvider]
    private(set) var pending: UUID?

    init(_ items: [NSItemProvider] = []) {
        self.items = items
    }

    mutating func begin() -> UUID? {
        guard pending == nil, items.isEmpty else { return nil }
        let request = UUID()
        pending = request
        return request
    }

    mutating func finish(_ request: UUID, with providers: [NSItemProvider]) -> Bool {
        guard pending == request else { return false }
        pending = nil
        items = providers
        return true
    }
}

open class FullKeyboardViewController: UIInputViewController {
    open var hapticsEnabled: Bool { hasFullAccess && engine.settings.haptics != .off }

    private let keyboardView = KeyboardView()
    private var observers: [Int32] = []
    private var pasteboardObservers: [NSObjectProtocol] = []
    // Production uses the system clipboard. In-process tests use a private named pasteboard.
    var clipboardBoard: UIPasteboard { .general }
    private var offeredClipboardChange: Int?
    private var pasteThumbnail: UIImage?
    private(set) var pasteProviders = PasteOfferProviders()
    private var explicitMedia: (change: Int, offer: Copied)?
    /// Who this keyboard is to the app, new each time it appears: dictations you stop here are typed here.
    private var keyboard = UInt64.random(in: 1 ... .max)
    /// What the app told you about a dictation, or why copy or paste couldn't, until you tap it or a key.
    var notice: String?
    /// The menu is in the keys' place (docs/design.md, "The menu"), until something in it is used or the More button is
    /// tapped again.
    private var menuOpen = false
    private var clipboardDragVisible = false
    private var mediaMode: MediaToolbarMode?
    private lazy var mediaPanel: MediaPanel = {
        let panel = MediaPanel()
        panel.fullAccess = { [weak self] in self?.hasFullAccess == true }
        panel.canDragContent = { [weak self] in self?.allowsContentDrag == true }
        panel.onTurnOn = { [weak self] in self?.open(AppLink.settings) }
        panel.onAllowPhotos = { [weak self] in
            guard let self else { return }
            self.updateHost()
            // Use the containing app's existing explicit PhotoKit authorization flow.
            self.open(AppLink.Photos(back: self.hostApp).url)
        }
        panel.onImportFiles = { [weak self] in self?.open(AppLink.media) }
        panel.onCopied = { [weak self] count, offer, thumbnail, provider in
            guard let self, self.isShown, self.hasFullAccess, !self.hostField.isPrivate,
                self.clipboardBoard.changeCount == count
            else { return }
            self.clipboard.skip(changeCount: count)
            self.explicitMedia = (count, offer)
            self.offeredClipboardChange = count
            self.pasteThumbnail = thumbnail
            self.pasteProviders = PasteOfferProviders([provider])
            self.engine.copied = offer
            self.closeMedia()
            self.notice =
                self.pasteOffer == nil
                ? KeyboardL10n.text("Copied. Use the app’s Paste menu or ⌘V.") : nil
            self.render()
        }
        return panel
    }()
    private var physicalKeyboardConnected = false
    private var hardwareDismissalRequested = false
    private var hardwareCanDismiss = false
    private var hardwarePresentation: HardwareKeyboardPresentation {
        engine.settings.hardwareKeyboardPresentation(connected: physicalKeyboardConnected)
    }
    private var compactKeysAvailable: Bool { traitCollection.userInterfaceIdiom == .pad && view.bounds.width >= 500 }
    private var compactKeys: Bool {
        hardwarePresentation == .suggestions
            && !panelOpen && !menuOpen && !picking && mediaMode == nil
    }
    /// A newer build is on the install link (`InstallLink`), as last read when the keyboard appeared.
    private var updateOffered = false
    private let suggestionBar = SuggestionBar()
    /// The keyboard's in-process features, built on it through `KeyboardSurface`, told of its life in this order.
    private lazy var extensions: [KeyboardExtension] = [VoiceExtension(surface: self)]
    /// The record button in the bottom row, where Settings › Layout › Record Key puts it in the globe's place.
    private let keyMic = MicButton()
    /// The active extension input control (such as voice), when enabled in settings.
    private var input: InputControl? {
        extensions.first(where: { engine.settings.extensions.contains(type(of: $0).id) && $0.input != nil })?.input
    }
    /// Whether the keys' layout has the Record Key. While the keys are out of sight (a chat with the keys down, the
    /// menu, a panel in their place) the mic is the bar's, so there's always the one mic to tap.
    private var keyed = false
    private let panelView = PanelView()
    private let menuView = MenuView()
    private lazy var mediaShortcuts: [Panel: MediaShortcutShelf] = [Panel.photos, .files].reduce(into: [:]) {
        result, panel in
        let shortcut = MediaShortcutShelf(panel: panel)
        shortcut.onOpen = { [weak self] in self?.open(panel) }
        result[panel] = shortcut
    }
    private let toolbarView = UIView()
    private var toolbar = KeyboardMetrics.phone(width: 390).toolbar
    private lazy var emojiPanel: EmojiPanel = {
        let panel = EmojiPanel()
        panel.onPick = { [unowned self] emoji, base in
            feedback(.input)
            handle(.emoji(emoji, base: base))
        }
        panel.history = { [unowned self] in engine.emojiHistory }
        panel.onKey = { [unowned self] in handle($0) }
        panel.onLetters = { [unowned self] in
            feedback(.other)
            handle(.panel(nil))
        }
        panel.onCategory = { [unowned self] in feedback(.other) }
        return panel
    }()
    private lazy var gifPanel: GifPanel? = Klipy.shared.map { klipy in
        let panel = GifPanel(klipy: klipy)
        panel.fullAccess = { [unowned self] in hasFullAccess }
        panel.canDragContent = { [weak self] in self?.allowsContentDrag == true }
        panel.app = { [unowned self] in hostApp }
        panel.onCopied = { [unowned self] in clipboard.skip(changeCount: $0) }
        panel.onTurnOn = { [unowned self] in open(AppLink.settings) }
        panel.changed = { [unowned self, unowned panel] in noticed(panel.notice) }
        panel.clearSearch = { [unowned self] in handle(.panel(.gif)) }
        return panel
    }
    private lazy var clipboardPanel: ClipboardPanel = {
        let panel = ClipboardPanel(store: clipboard)
        panel.fullAccess = { [unowned self] in hasFullAccess && isShown && !hostField.isPrivate }
        panel.canDragContent = { [weak self] in self?.allowsContentDrag == true }
        panel.onPaste = { [unowned self] text in
            guard hasFullAccess, isShown, !hostField.isPrivate else { return }
            paste(text)
        }
        panel.onRestored = { [unowned self] in
            guard hasFullAccess, isShown, !hostField.isPrivate else { return }
            menuOpen = false
            closePanel()
            refreshPasteOffer()
            notice = KeyboardL10n.text("Copied. Use the app’s Paste menu or ⌘V.")
            render()
        }
        panel.onTurnOn = { [unowned self] in open(AppLink.settings) }
        panel.changed = { [unowned self, unowned panel] in noticed(panel.notice) }
        panel.length = { [unowned self] in engine.settings.clipboardLength }
        return panel
    }()
    /// Your quicklinks, read with the settings.
    private var quicklinks: [Quicklink] = []
    private lazy var snippetsPanel: SnippetsPanel = {
        let panel = SnippetsPanel(.snippets)
        panel.items = { [unowned self] in engine.snippets.map { SnippetsPanel.Item($0) } }
        panel.fullAccess = { [unowned self] in hasFullAccess }
        panel.canDragContent = { [weak self] in self?.allowsContentDrag == true }
        panel.onPick = { [unowned self] id in
            guard let snippet = engine.snippets.first(where: { $0.id == id }) else { return }
            insert(.snippet(snippet))
        }
        panel.onEdit = { [unowned self] in open(AppLink.snippets($0)) }
        panel.onCreate = { [unowned self] in
            guard hasFullAccess else { return .fullAccess }
            feedback(.other)
            handle(.createSnippet)
            return engine.fill == nil ? .empty : nil
        }
        panel.onTurnOn = { [unowned self] in open(AppLink.settings) }
        return panel
    }()
    private lazy var quicklinksPanel: SnippetsPanel = {
        let panel = SnippetsPanel(.quicklinks)
        panel.items = { [unowned self] in quicklinks.map { SnippetsPanel.Item($0) } }
        panel.fullAccess = { [unowned self] in hasFullAccess }
        panel.canDragContent = { [weak self] in self?.allowsContentDrag == true }
        panel.onPick = { [unowned self] id in
            guard let link = quicklinks.first(where: { $0.id == id }) else { return }
            insert(.quicklink(link, opening: false))
        }
        panel.onOpen = { [unowned self] id in
            guard let link = quicklinks.first(where: { $0.id == id }) else { return }
            feedback(.other)
            handle(.quicklink(link, opening: true))
        }
        panel.onEdit = { [unowned self] in open(AppLink.quicklinks($0)) }
        panel.onTurnOn = { [unowned self] in open(AppLink.settings) }
        return panel
    }()
    private lazy var formPanel: FormPanel = {
        let panel = FormPanel()
        panel.fill = { [unowned self] in engine.fill }
        panel.focuses = { [unowned self] in hasFullAccess }
        panel.canDragContent = { [weak self] in self?.allowsContentDrag == true }
        panel.onField = { [unowned self] in
            feedback(.other)
            handle(.field($0))
        }
        panel.onNext = { [unowned self] in
            feedback(.other)
            guard let fill = engine.fill else { return }
            handle(fill.isLast ? .submit : .field(fill.at + 1))
        }
        return panel
    }()
    private lazy var textStylesPanel = rewritePanel(.textStyles, placeholder: KeyboardL10n.text("Search styles"))
    private lazy var changeCasePanel = rewritePanel(.changeCase, placeholder: KeyboardL10n.text("Search cases"))
    /// The built-in panels this keyboard owns before merging extension-contributed panels. GIFs need a KLIPY key.
    private lazy var builtInPanels: [Panel: PanelContent] = [
        .emoji: emojiPanel, .gif: gifPanel, .clipboard: clipboardPanel,
        .snippets: snippetsPanel, .quicklinks: quicklinksPanel, .form: formPanel,
        .textStyles: textStylesPanel, .changeCase: changeCasePanel,
    ].compactMapValues { $0 }
    /// All panels currently available, combining built-in panels and enabled extensions' contributed panels.
    private var panels: [Panel: PanelContent] {
        var all = builtInPanels
        for ext in extensions where engine.settings.extensions.contains(type(of: ext).id) {
            for (panel, content) in ext.panels {
                if let transcripts = content as? TranscriptsPanel {
                    transcripts.canDragContent = { [weak self] in self?.allowsContentDrag == true }
                }
                all[panel] = content
            }
        }
        return all
    }
    private lazy var hostDocument = ProxyDocument { [unowned self] in textDocumentProxy }
    /// The chats panel's message line while it's open, which the keys type into in place of the app's field.
    private var line: LineDocument?
    private var document: any TextDocument { line ?? hostDocument }
    /// What you'd begun in each chat you switched away from, by chat id.
    private var drafts: [String: String] = [:]
    private let chats = Chats()
    private let seen = ChatSeen()
    private lazy var chatShelf: ChatShelf = {
        let shelf = ChatShelf(chats: chats)
        shelf.fullAccess = { [unowned self] in hasFullAccess }
        shelf.onTurnOn = { [unowned self] in open(AppLink.settings) }
        shelf.onPick = { [unowned self] chat in
            feedback(.other)
            openChat(at: chat.id)
        }
        return shelf
    }()
    /// A panel fills the keys' place until you tap its field, which brings the keys up with the panel above them
    /// (docs/design.md, "Panels"): the emoji keyboard's search, a menu panel's.
    private var keysUp = false
    /// Where the open panel sits, so moving it lays the view out again even when no height changes, as when a panel opens
    /// from the menu in the keys' place.
    private var placed: (chat: Bool, inPlace: Bool)?
    private var panelOpen: Bool { line != nil || engine.panel != nil }
    /// A chat grows the keyboard, to all of the screen but this much left for the app (docs/extensions.md),
    /// and a chat keeps that height while you read, dictate and type. On the Duo it clears the clock, battery and
    /// Wi-Fi iOS stacks at the screen's top right, which reach 167 down (measured on the phone, Nov 8).
    private var roomForApp: Double { Duo.isDuo(short: min(screenSize.width, screenSize.height)) ? 172 : 140 }
    /// What iOS keeps under the keyboard, below the bar and the keys. The keyboard can't see it: its window is exactly
    /// its own size, at its own origin, and no keyboard notification reaches it (probed on the iPhone 17 simulator,
    /// Nov 9). Measured on screen instead: 44 on the Duo, a strip over the home indicator (on the phone, Nov 8), and 91
    /// on the other Face ID iPhones, iOS's globe-and-dictation bar (iPhone 17).
    private var beneath: Double {
        guard device == .phone else { return 0 }
        if Duo.isDuo(short: min(screenSize.width, screenSize.height)) { return 44 }
        return needsInputModeSwitchKey ? 0 : 91
    }
    /// A form needs the keys to fill it in, so it always sits above them.
    private var panelInKeysPlace: Bool { panelOpen && !keysUp && engine.panel != .form }
    /// The emoji keyboard in the keys' place, its search field over it in the bar's.
    private var emojiKeyboard: Bool { panelInKeysPlace && line == nil && engine.panel == .emoji }
    /// The photos attached to the open chat's next message, and the grid they're picked in.
    private let photos = ChatPhotos()
    /// The photo grid is up in the keys' place, the chat over it as with the keys up.
    private var picking = false
    /// The keys are up under a chat left too little room for its tabs over its box, which then has the room alone,
    /// Back beside it and More in the bar, as where iOS gives a keyboard 321 points whatever it asks (docs/design.md).
    private var boxAlone = false
    private lazy var chatPanel: ChatPanel = {
        let panel = ChatPanel(chats: chats)
        panel.fullAccess = { [unowned self] in hasFullAccess }
        panel.canDragContent = { [weak self] in self?.allowsContentDrag == true }
        panel.onTurnOn = { [unowned self] in open(AppLink.settings) }
        panel.onSend = { [unowned self] in
            guard let line else { return }
            feedback(.separator)
            engine.finishWord(in: line)
            send(line.take())
        }
        panel.onFocus = { [unowned self] in raiseKeys() }
        panel.onAttach = { [unowned self] in pickPhotos() }
        panel.onRemove = { [unowned self] in photos.remove(at: $0) }
        panel.onPastePhotos = { [unowned self] in photos.paste($0) }
        panel.onPick = { [unowned self] in suggestionBar.onChat($0) }
        panel.onMore = { [unowned self] in suggestionBar.onMore() }
        panel.onOpen = { [unowned self] in open($0) }
        panel.onReplace = { [unowned self] range, text in
            guard let line else { return }
            line.select(range)
            line.insert(text)
            engine.documentChanged(line)
            render()
        }
        panel.onBrowse = { [unowned self] in
            (keysUp, picking) = (false, false)
            render()
        }
        panel.onSelect = { [unowned self] range in
            guard let line else { return }
            line.select(range)
            engine.documentChanged(line)
            render()
        }
        return panel
    }()
    /// The chat open in a field, its line and the drafts begun in other chats, so the next keyboard in that field opens
    /// it again as you left it: dictating into a chat can open iikb and come back. It's on disk, since iOS ends the
    /// keyboard's process while it's away, as it does at its memory limit (177 MB on the Duo, Nov 9).
    private struct KeptChat: Codable {
        var field: String
        var chat: String?
        var text: String
        var keysUp: Bool
        var drafts: [String: String]
        var photos: [UnsentPhoto]?
        var picking: Bool?
        /// The process ID of the app iikb was opened from to ask iOS for the photos, until they're allowed: back in it,
        /// the chat opens again even in a field iOS names anew, as Safari's and Contacts' are on coming back, and it
        /// waits through the fields of other apps, iikb's own included. The process, not the app's name: a keyboard iOS
        /// has just started holds its host's process ID from the start, but the name can come only later or, in iikb's
        /// own app, never. 0 where the keyboard can't tell (the App Store build), so the chat waits for its own field.
        var askedFrom: Int32?

        func opens(in field: String, of process: Int32) -> Bool {
            field == self.field || (process > 0 && process == askedFrom)
        }
    }
    private static let keptChat = StoredFile<KeptChat>(
        URL.applicationSupportDirectory.appending(path: "chat-kept.json"))
    private static let log = Logger(subsystem: "com.itorah.niv", category: "chats")
    private var engine = TypingEngine()
    /// The apps you've typed in, as the memory last handed over said: kept when the memory is let go off screen, since
    /// whether opening iikb can bring you back is decided from it (`KeyboardHost.returns`).
    private var apps: [String] = []
    /// The languages the corrector's words are, and the list each came from, which `useLanguages` keeps to those picked.
    private var typing: String?
    private var typingLog = TypingLog()
    private let sessionName = SessionLogs.name()
    private let memoryStore = MemoryStore()
    private lazy var toolbarHeightConstraint = toolbarView.heightAnchor.constraint(equalToConstant: 0)
    private lazy var keyboardHeightConstraint = keyboardView.heightAnchor.constraint(equalToConstant: 0)
    private lazy var keysMinimumConstraint = keyboardView.heightAnchor.constraint(greaterThanOrEqualToConstant: 0)
    private var deleteRepeat: DeleteRepeat?
    private let haptics = KeyHaptics()
    private let firstFrame = FirstFrame()
    private var layoutContext = LayoutContext(device: .phone, layer: .letters)
    private var globeLeftKey = false
    private var clicks = KeyClicks()
    private let clipboard = ClipboardStore(backup: ClipboardStore.own)
    private let sources = Sources()
    private var hostApp: String?
    private let fieldLines = FieldLines()
    /// The field's measured layout, where there is one, for the trackpad's moves up and down.
    private var measuredField: MeasuredField?
    /// The open chat's `KeptChat.askedFrom`.
    private var askedFrom: Int32?
    /// The field the keyboard is typing in (`documentIdentifier`), so dictations end with the field they were typed in,
    /// and the next keyboard in the same field goes on following them.
    private var field: String?
    /// The rest of what drawing needs of the app's field, read with `field` only as UIKit calls in (appearing, text and
    /// selection changes). Drawing never reads `textDocumentProxy` itself: sources' and chats' answers draw when they
    /// come, often after the app went to the background and iOS tore the proxy down, and reading it then crashes
    /// (EXC_BAD_ACCESS in `_UITextDocumentInterface`, builds 966 to 1059, 10 and 11 November).
    private var hostField = HostField()
    private struct HostField {
        var isPrivate = true
        var selected = ""
    }

    override open func loadView() {
        inputView = KeyboardInputView(frame: .zero, inputViewStyle: .default)
    }

    /// iOS keeps each keyboard's input view after its controller goes (the `_UIInputViewContent` it hangs on the view
    /// points back at it), so everything in it comes out here. Left in, every keyboard shown kept its whole tree,
    /// 2.7 MB each in the iOS 27.1 simulator, in a process iOS ends at 177 MB on the Duo (Nov 9).
    isolated deinit {
        observers.forEach(KeyboardSignal.stopObserving)
        observers = []
        pasteboardObservers.forEach { NotificationCenter.default.removeObserver($0) }
        if isViewLoaded { KeyboardHealth.closed(self) }
        chats.stop()
        viewIfLoaded?.subviews.forEach { $0.removeFromSuperview() }
    }

    override open func viewDidLoad() {
        super.viewDidLoad()
        // Observe only touches in our own view, without cancelling the intended key/button action.
        (view as? KeyboardInputView)?.onTouchInside = { [weak self] point in
            guard let self else { return }
            let barPoint = self.view.convert(point, to: self.suggestionBar)
            self.suggestionBar.dismissModeMenus(unlessInside: barPoint)
            if self.suggestionBar.containsPasteTouch(at: barPoint) {
                self.preparePasteOfferForTouch()
            }
        }
        KeyboardHealth.loaded()
        if hasFullAccess, SettingsStore.load(sharing: true).sessionLog {
            engine.log = SessionLog(build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(hostLeft), name: .NSExtensionHostDidEnterBackground, object: nil)
        center.addObserver(self, selector: #selector(hostCameBack), name: .NSExtensionHostDidBecomeActive, object: nil)
        center.addObserver(self, selector: #selector(physicalKeyboardChanged), name: .GCKeyboardDidConnect, object: nil)
        center.addObserver(
            self, selector: #selector(physicalKeyboardChanged), name: .GCKeyboardDidDisconnect, object: nil)
        pasteboardObservers = [UIPasteboard.changedNotification, UIPasteboard.removedNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isShown else { return }
                    self.refreshPasteOffer()
                    self.render()
                }
            }
        }
        [toolbarView, keyboardView, menuView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        toolbarView.addSubview(suggestionBar)
        view.addSubview(panelView)
        view.addSubview(mediaPanel)
        keysMinimumConstraint.priority = .required - 1
        toolbarHeightConstraint.priority = .required - 2
        keyboardHeightConstraint.priority = .defaultHigh
        NSLayoutConstraint.activate([
            toolbarView.topAnchor.constraint(equalTo: view.topAnchor),
            toolbarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbarView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbarHeightConstraint,
            keyboardView.topAnchor.constraint(equalTo: toolbarView.bottomAnchor),
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            keyboardHeightConstraint,
            keysMinimumConstraint,
            menuView.topAnchor.constraint(equalTo: keyboardView.topAnchor),
            menuView.leadingAnchor.constraint(equalTo: keyboardView.leadingAnchor),
            menuView.trailingAnchor.constraint(equalTo: keyboardView.trailingAnchor),
            menuView.bottomAnchor.constraint(equalTo: keyboardView.bottomAnchor),
        ])
        menuView.isHidden = true
        menuView.onOpen = { [unowned self] in
            menuOpen = false
            open($0)
        }
        menuView.onSettings = { [unowned self] in
            feedback(.other)
            menuOpen = false
            handle(.settings)
        }
        menuView.onTheme = { [unowned self] in pick(\.theme, $0) }
        menuView.onStop = { [unowned self] in pick(\.stopAnimation, $0) }
        menuView.onPrediction = { [unowned self] in pick(\.hebrewPredictionMode, $0) }
        suggestionBar.onPrediction = { [unowned self] in pick(\.hebrewPredictionMode, $0) }
        menuView.onAppearance = { [unowned self] in
            feedback(.other)
            menuOpen = false
            open(AppLink.appearance)
        }
        suggestionBar.onMore = { [unowned self] in toggleMenu() }
        suggestionBar.onMedia = { [unowned self] in toggleMedia($0) }
        suggestionBar.onUpdate = { [unowned self] in
            feedback(.other)
            if let page = InstallLink.page { open(page) }
        }
        for ext in extensions {
            ext.input?.onLevel = { [weak self] level, recorded in
                self?.suggestionBar.hear(level, recorded: recorded)
                self?.keyMic.hear(level)
            }
        }
        suggestionBar.onMic = { [unowned self] in
            feedback(.other)
            updateHost()
            input?.tap()
        }
        suggestionBar.onMicDown = { [unowned self] in
            updateHost()
            input?.arm()
        }
        suggestionBar.onMicCancel = { [unowned self] in input?.disarm() }
        suggestionBar.onTool = { [unowned self] in open($0, backToMenu: hasMore) }
        suggestionBar.onSplit = { [unowned self] in
            feedback(.other)
            handle(.split($0))
        }
        suggestionBar.onEdit = { [unowned self] in edit($0) }
        suggestionBar.onPaste = { [unowned self] in
            guard isShown, !hostField.isPrivate else { return }
            guard hasFullAccess, offeredClipboardChange == clipboardBoard.changeCount
            else {
                refreshPasteOffer()
                return render()
            }
            edit(.paste)
        }
        suggestionBar.onPasteDrag = { [weak self] in self?.pasteDragItems() ?? [] }
        suggestionBar.onStyle = { [unowned self] in pickStyle($0.map { DictationStyle.allCases[$0] }) }
        suggestionBar.onChat = { [unowned self] index in
            guard chats.list.indices.contains(index) else { return }
            feedback(.other)
            switchChat(to: chats.list[index])
        }
        panelView.onClose = { [unowned self] in back() }
        panelView.onField = { [unowned self] in raiseKeys() }
        panelView.onClear = { [unowned self] in
            guard let line else { return handle(.panel(engine.panel)) }
            line.clear()
            engine.documentChanged(line)
            render()
        }
        suggestionBar.onNotice = { [unowned self] in
            if notice != nil { notice = nil } else { sources.dismissHint() }
            render()
        }
        sources.onHint = { [unowned self] in render() }
        chats.changed = { [weak self] in self?.render() }
        photos.canDragContent = { [weak self] in self?.allowsContentDrag == true }
        photos.changed = { [weak self] in
            guard let self else { return }
            keepChat()
            render()
        }
        suggestionBar.onCancel = { [unowned self] in
            feedback(.other)
            input?.cancel()
        }
        engine.defersSuggestions = true
        keyboardView.onEvent = { [unowned self] in handle($0) }
        keyboardView.heldEmoji = { [unowned self] in
            EmojiSearch.english.held(
                engine.settings.emojiGrid, custom: engine.settings.customEmoji, history: engine.emojiHistory)
        }
        keyboardView.yieldTopReach = { [unowned self] point, event in
            suggestionBar.containsSuggestionTouch(
                at: keyboardView.convert(point, to: suggestionBar), event: event)
        }
        suggestionBar.selectionContext = { [unowned self] in
            let target = document
            return [
                String(describing: ObjectIdentifier(target)), String(describing: engine.settings.letters),
                target.textBeforeInput, target.textAfterInput, target.selectedText,
            ]
        }
        suggestionBar.onSelect = { [unowned self] in
            closeMedia()
            feedback(.input)
            engine.accept($0, in: document)
            render()
        }
        suggestionBar.onEmoji = { [unowned self] in
            closeMedia()
            feedback(.input)
            engine.accept(emoji: $0, in: document)
            render()
        }
        loadSettings()
        Task { [weak self] in
            let catalog = await Task.detached(priority: .userInitiated) {
                _ = EmojiSearch.english
                return EmojiCatalog.english
            }.value
            self?.engine.emojiCatalog = catalog
            self?.engine.suggestionsChanged()
            self?.render()
        }
        keyboardView.resolve = { [unowned self] grid, point in engine.key(atX: point.x, y: point.y, in: grid) }
        keyboardView.onGrid = { [unowned self] grid in
            engine.use(grid)
            if !compactKeys {
                suggestionBar.keys = grid.barRow.map { (minX: $0.frame.x, maxX: $0.frame.x + $0.frame.width) }
            }
            keyed = grid.rows.joined().contains { $0.key.action == .dictate }
            placeMic()
        }
        keyMic.addAction(UIAction { [unowned self] _ in suggestionBar.onMic() }, for: .touchUpInside)
        keyMic.addAction(UIAction { [unowned self] _ in suggestionBar.onMicDown() }, for: .touchDown)
        keyMic.addAction(
            UIAction { [unowned self] _ in suggestionBar.onMicCancel() }, for: [.touchUpOutside, .touchCancel])
        keyboardView.micKey = keyMic
        keyboardView.advance = { [unowned self] step in HostText.width(of: engine.character(crossedBy: step)) }
        keyboardView.lineHeight = { [unowned self] in
            line == nil ? fieldLines.lineHeight ?? measuredField?.lineHeight : nil
        }
        keyboardView.onTrackpad = { [unowned self] held in
            trackpadHeld = held
            if !held { return renderSuggestions() }
            if line == nil {
                fieldLines.check(app: hostApp, process: KeyboardHost.process(of: self), before: engine.text.before)
            }
        }
        fieldLines.apply = { [weak self] offset in
            guard let self else { return }
            if engine.handle(.cursor(offset: offset), in: document) { render() }
        }
        keyboardView.globeTarget = { [unowned self] control in
            control.addTarget(self, action: #selector(globeTouch(_:with:)), for: .allTouchEvents)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.render() }
        if hasFullAccess { sources.reload() }
        if hasFullAccess { chats.reload() }
        syncWithDocument()
    }

    @objc private func globeTouch(_ control: UIControl, with event: UIEvent) {
        if let touch = event.touches(for: control)?.first {
            if touch.phase == .began { globeLeftKey = false }
            if !control.bounds.contains(touch.location(in: control)) { globeLeftKey = true }
            if touch.phase == .ended, !layoutContext.globeSendsLift(leftKey: globeLeftKey) { return }
        }
        handleInputModeList(from: control, with: event)
    }

    override open func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        render()
    }

    override open func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let room = toolbarView.bounds.height
        let bar = line == nil ? 0 : toolbar.height
        suggestionBar.frame = CGRect(x: 0, y: max(room - toolbar.height, 0), width: width, height: toolbar.height)
        panelView.frame =
            emojiKeyboard
            ? view.bounds
            : panelInKeysPlace
                ? keyboardView.frame
                : line != nil
                    ? CGRect(x: 0, y: 0, width: width, height: max(room - toolbar.height, 0))
                    : CGRect(
                        x: 0, y: max(room - bar - toolbar.panelHeight, 0), width: width, height: toolbar.panelHeight)
        mediaPanel.frame = keyboardView.frame
        if picking {
            let keys = keyboardView.frame
            photos.shown?.frame = CGRect(
                x: keys.minX, y: keys.minY, width: keys.width, height: view.bounds.maxY - keys.minY)
        }
        TouchTrace.shared.layout(view)
        fitLines()
    }

    private func fitLines() {
        measuredField = MeasuredField.measured(
            in: hostApp, on: Duo.Screen(width: screenSize.width, height: screenSize.height))
        engine.lineLayout = measuredField?.layout
    }

    override open func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        appeared = true
        hostAway = false
        hardwareDismissalRequested = false
        hardwareCanDismiss = false
        physicalKeyboardConnected = traitCollection.userInterfaceIdiom == .pad && GCKeyboard.coalesced != nil
        KeyboardHost.appeared()
        updateHost()
        keyboard = .random(in: 1 ... .max)
        KeyboardAccessReport.publish(fullAccess: hasFullAccess)
        memoryStore.refresh { [weak self] memory in
            self?.apps = memory.apps.map { Array($0.keys) } ?? []
            self?.engine.corrector?.changeMemory { $0 = memory }
            self?.engine.suggestionsChanged()
            self?.render()
        }
        engine.emojiHistory = MemoryStore.loadEmoji()
        engine.emojiHistory.app = hostApp
        loadSettings()
        clicks.refresh()
        syncWithDocument()
        if hasFullAccess, !hostField.isPrivate {
            clipboard.catchUp(clipboardBoard) { [weak self] _, kept in
                guard let self, isShown else { return }
                if kept != nil {
                    KeyboardAccessReport.publish(fullAccess: hasFullAccess, pasteObserved: true)
                } else if clipboard.refused {
                    KeyboardAccessReport.publish(fullAccess: hasFullAccess, pasteObserved: false)
                }
            }
        }
        if observers.isEmpty {
            observers = [SettingsStore.observe { [weak self] in self?.settingsChanged() }]
            if hasFullAccess {
                observers += [
                    KeyboardSignal.observeAppeared { [weak self] keyboard in
                        guard let self, keyboard != self.keyboard else { return }
                        self.observers.forEach(KeyboardSignal.stopObserving)
                        self.observers = []
                        self.notify(.superseded)
                    },
                    KeyboardSignal.observePhotos { [weak self] in self?.photosAnswered() },
                ]
            }
        }
        if hasFullAccess { KeyboardSignal.sendAppeared(from: keyboard) }
        notify(.appeared(field: field))
        if hasFullAccess { sources.reload() }
        if hasFullAccess { chats.reload() }
        if hasFullAccess { readInstallLink() }
        syncWithDocument()
    }

    private func notify(_ moment: KeyboardMoment) {
        extensions.forEach { $0.keyboard(moment) }
    }

    private func readInstallLink() {
        guard InstallLink.page != nil else { return }
        Task { [weak self] in
            let offered = await InstallLink.newer() != nil
            guard let self, offered != updateOffered else { return }
            updateOffered = offered
            render()
        }
    }

    override open func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        guard KeyboardHealth.firstToHear() else { return }
        notify(.memoryWarning)
    }

    override open func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hardwareCanDismiss = true
        physicalKeyboardChanged()
        updateHost()
        KeyboardHealth.appeared(self, in: hostApp)
        syncWithDocument()
        fieldLines.check(app: hostApp, process: KeyboardHost.process(of: self), before: engine.text.before)
        firstFrame.next { [weak self] in self?.drewFirstFrame() }
        stopSystemGesturesDelayingTouches()
        TouchTrace.shared.watch(view.window)
    }

    private func drewFirstFrame() {
        if hapticsEnabled { haptics.start() }
        notify(.drewFirstFrame)
        if engine.settings.letters == .hebrew && engine.settings.hebrewPredictionMode != .sacred {
            appleHebrewTextChecker.prepare()
        }
        Task { [weak self] in
            guard let lexicon = await self?.requestSupplementaryLexicon() else { return }
            self?.engine.corrector?.learn(lexicon)
            self?.engine.suggestionsChanged()
            self?.render()
        }
    }

    override open func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cloudPredictionTask?.cancel()
        appeared = false
        hostField = HostField()
        refreshPasteOffer()
        hardwareCanDismiss = false
        hardwareDismissalRequested = false
        suggestionBar.dismissModeMenus()
        closeMedia()
        clearStuckInput()
        KeyboardHealth.hidden(self)
        keepChat()
        chats.keep()
        leaveChat()
        engine.endSession()
        notify(.gone(field: field, draft: engine.takeDraft(), outcomes: engine.takeDictations()))
        field = nil
        closePanels(in: document)
        menuOpen = false
        menuView.isHidden = true
        keysUp = false
        haptics.stop()
        firstFrame.cancel()
        TouchTrace.shared.flush()
        saveMemory()
        engine.corrector?.changeMemory { $0 = TypingMemory() }
        memoryStore.letGo()
        saveTyping()
        keepLog()
        MemoryStore.save(engine.emojiHistory)
        if hasFullAccess { MemoryStore.queue.async { Backup.sync(Backup.keyboard + Backup.group) } }
        observers.forEach(KeyboardSignal.stopObserving)
        observers = []
    }

    private func loadSettings() {
        let previous = engine.settings
        engine.settings = SettingsStore.load(sharing: hasFullAccess)
        if !engine.settings.sessionLog { engine.log = nil }
        engine.region = .current
        engine.snippets = SnippetStore.snippets(sharing: hasFullAccess)
        quicklinks = SnippetStore.quicklinks(sharing: hasFullAccess)
        engine.emojiHistory.skinTone = engine.settings.skinTone
        haptics.strength = Float(engine.settings.haptics.strength)
        keyboardView.characterPreview = engine.settings.characterPreview
        suggestionBar.stopAnimation = engine.settings.stopAnimation
        keyMic.stopAnimation = engine.settings.stopAnimation
        useLanguages()
        engine.suggestionsChanged()
        let optedOut = previous.cloudHebrewPrediction && !engine.settings.cloudHebrewPrediction
        if optedOut { cloudPredictionTask?.cancel() }
        let changedMode =
            engine.settings.letters == .hebrew && engine.settings.hebrewPredictionMode != previous.hebrewPredictionMode
        if changedMode || (optedOut && cloudRankingMayBeVisible) {
            cloudRankingMayBeVisible = false
            Self.resetSuggestionBar(suggestionBar, for: engine, theme: theme)
        }
    }

    static func resetSuggestionBar(_ bar: SuggestionBar, for engine: TypingEngine, theme: KeyboardTheme) {
        bar.update([], emoji: [], enabled: false, theme: theme)
        if engine.showsSuggestions {
            bar.update(engine.suggestions, emoji: engine.emojiSuggestions, enabled: true, theme: theme)
        }
    }

    /// Corrects in the languages picked in the app, each with its downloaded words, leaving out one whose words aren't
    /// here (or can't be reached without Full Access) and typing English when none are, keeping what you've taught it.
    /// For now it types the first of them alone, and the next-word network is English's. Slide to Type reads any
    /// language's words on its keys, with English's decoder only while English is typed alone (`Swipe.decodes`).
    private func switchTypingLanguage() {
        let next: Language = engine.settings.letters == .hebrew ? .english : .hebrew
        SettingsStore.selectBuiltInLanguage(next, sharing: hasFullAccess)
        engine.perform(.layer(.letters), in: document)
        menuOpen = false
        loadSettings()
        render()
    }

    private func useLanguages() {
        // Report the actual typing language through UIKit's public multilingual keyboard API.
        // The extension identity stays multilingual; the active input language follows its keys.
        // Do this even when the lexicon is already loaded, e.g. after a settings/layout change.
        let active =
            engine.settings.languages.first { $0.layouts.contains(engine.settings.letters) }
            ?? engine.settings.languages[0]
        let language = active == .hebrew ? "he-IL" : active == .english ? "en-US" : active.id
        if primaryLanguage != language { primaryLanguage = language }
        // Do not map the large Hebrew dictionaries on a Latin layout, or Latin dictionaries on Hebrew.
        let compatible = engine.settings.languages.filter { ($0 == .hebrew) == (active == .hebrew) }
        let here = compatible.compactMap { language in
            LanguageFiles.lexicon(language.id).map { (language, $0) }
        }
        let ordered = here.filter { $0.0 == active } + here.filter { $0.0 != active }
        let typed = ordered.isEmpty ? [(Language.english, Lexicon.english)] : ordered
        let hebrew = typed[0].0 == .hebrew
        let wordPacks = typed.map { LanguagePack($0.0, lexicon: $0.1) }
        let combined = !hebrew && wordPacks.count > 1 ? LanguageFiles.mergedLexicon(wordPacks) : nil
        let mode = hebrew ? engine.settings.hebrewPredictionMode : .mixed
        let list =
            typed.map {
                "\($0.0.id) \(LanguageFiles.installed($0.0.id) ?? "") \(LanguageFiles.networkRevision($0.0.id))"
            }.joined(separator: ",")
            + (hebrew ? "|" + mode.rawValue : "|latin:" + String(combined != nil))
        guard list != typing else { return }
        typing = list
        let packs = typed.map {
            LanguagePack(
                $0.0, lexicon: $0.1,
                network: $0.0 == .english ? .current : LanguageFiles.network($0.0.id))
        }
        let english = typed[0].0 == .english
        let network: Network? =
            english ? .current : (typed[0].0 == .hebrew ? LanguageFiles.hebrewNetwork : packs[0].network)
        let corrector =
            if let combined {
                Corrector(typing: packs, words: combined)
            } else {
                Corrector(
                    source: typed[0].1, network: network,
                    contextCandidates: typed[0].0 == .hebrew ? LanguageFiles.hebrewContexts : [:],
                    corpusContext: typed[0].0 == .hebrew ? LanguageFiles.hebrewCorpus : nil,
                    hebrewValidity: typed[0].0 == .hebrew ? LanguageFiles.hebrewValidity : nil,
                    legacyHebrewCorpus: typed[0].0 == .hebrew ? LanguageFiles.hebrewLegacyCorpus : nil,
                    hebrewNativeSupplement: hebrew && mode != .sacred ? LanguageFiles.hebrewNativeSupplement : nil,
                    hebrewAdditionalCorpus: hebrew ? LanguageFiles.hebrewAdditionalCorpus : nil,
                    hebrewContextSupplement: hebrew ? LanguageFiles.hebrewContextSupplement(for: mode) : nil,
                    hebrewSpellingSupplement: hebrew ? LanguageFiles.hebrewSpellingSupplement : nil,
                    hebrewPredictionMode: mode,
                    hebrewDomainLexicon: hebrew ? LanguageFiles.hebrewLexicon(for: mode) : nil)
            }
        if let old = engine.corrector {
            corrector.changeMemory { $0 = old.memory }
            corrector.replacements = old.replacements
            corrector.names = old.names
            corrector.app = old.app
            corrector.grid = old.grid
        }
        engine.corrector = corrector
        engine.swipeModel = combined == nil && english ? .english : Swipe.english.withoutDecoder
    }

    /// A look picked in the menu, kept where the app reads it too, so its Appearance page shows it at once. A new theme
    /// fades in over the old.
    private func pick<Value: RawRepresentable<String>>(_ path: WritableKeyPath<KeyboardSettings, Value>, _ value: Value)
    {
        feedback(.other)
        SettingsStore.set(value, for: path, sharing: hasFullAccess)
        loadSettings()
        guard path == \.theme else { return render() }
        UIView.transition(with: view, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.render()
        }
    }

    /// A writing style picked in the bar for the app the keyboard is in, so its next dictation there is written so, or
    /// nil to have it follow the default again. Only with Full Access, since the app writes the dictation and reads the
    /// pick from the shared settings, and only where the app is known, so a pick is never the default's by mistake.
    private func pickStyle(_ style: DictationStyle?) {
        guard let hostApp else { return }
        feedback(.other)
        SettingsStore.set(style, in: hostApp, sharing: hasFullAccess)
        loadSettings()
        renderSuggestions()
    }

    /// The app kept new settings while the keyboard is up, as beside it on the open iPhone Duo.
    private func settingsChanged() {
        cloudPredictionTask?.cancel()
        loadSettings()
        snippetsPanel.reset()
        quicklinksPanel.reset()
        if hasFullAccess { chats.reload() }
        if hapticsEnabled { haptics.start() }
        notify(.settingsChanged)
        render()
    }

    override open func selectionDidChange(_ textInput: UITextInput?) {
        suggestionBar.dismissModeMenus()
        hostAway = false
        updateHost()
        syncWithDocument()
    }

    override open func textDidChange(_ textInput: UITextInput?) {
        suggestionBar.dismissModeMenus()
        hostAway = false
        updateHost()
        syncWithDocument()
    }

    private func updateHost() {
        let app = KeyboardHost.app(of: self)
        guard app != hostApp else { return }
        engine.changeApp(app)
        hostApp = app
        fitLines()
        engine.emojiHistory.app = app
        engine.suggestionsChanged()
    }

    private func syncWithDocument() {
        let proxy = textDocumentProxy
        hostField = HostField(
            isPrivate: proxy.isPrivate, selected: proxy.selectedText ?? "")
        if hostField.isPrivate || proxy.field != field {
            cloudPredictionTask?.cancel()
            if hostField.isPrivate { refreshPasteOffer() }
            cloudSuppressed = hostField.isPrivate
            closeMedia()
        }
        if hostField.isPrivate, engine.log != nil {
            keepLog()
            engine.log = nil
        }
        if line != nil {
            // WARNING: iOS takes the field from a keyboard it's about to end (the iPad, back in an app), which isn't a move.
            guard let now = textDocumentProxy.field, now != field else { return render() }
            return closeChat()
        }
        engine.update(InputTraits(textDocumentProxy))
        if textDocumentProxy.field != field {
            field = textDocumentProxy.field
            engine.leaveField()
            notify(
                .fieldChanged(
                    field, outcomes: engine.takeDictations(),
                    resume: { [weak self] in self?.engine.resume($0) }))
            if let field, let kept = Self.keptChat.read().value {
                let process = KeyboardHost.process(of: self)
                let opens = kept.opens(in: field, of: process)
                let waits = !opens && kept.askedFrom != nil
                if !waits { Self.keptChat.remove() }
                Self.log.notice(
                    "kept chat \(opens ? "opens" : waits ? "waits" : "goes", privacy: .public) in process \(process) of \(self.hostApp ?? "an unnamed app", privacy: .public), asked from \(kept.askedFrom.map { "\($0)" } ?? "none", privacy: .public)"
                )
                if hasFullAccess, opens {
                    // Kept until the photos are allowed, since the keyboard can come back to the app before iikb has
                    // even opened, as on the iPad, and the return after iOS answers still has to find the chat.
                    askedFrom = KeyboardSignal.photosAllowed ? nil : kept.askedFrom
                    drafts = kept.drafts
                    photos.restore(kept.photos ?? [])
                    openChat(kept.text, at: kept.chat, keysUp: kept.keysUp)
                    if kept.picking == true { showPhotos() }
                    return
                }
            }
        }
        let known = engine.text.before.count
        let report = engine.documentChanged(document)
        if report == .changed { tellSources(.app) }
        if report == .changed, engine.text.isEmpty {
            saveMemory()
            saveTyping()
            keepLog()
            let outcomes = engine.takeDictations()
            if !outcomes.isEmpty { notify(.fieldSent(outcomes: outcomes)) }
        }
        TouchTrace.shared.record(report, host: textDocumentProxy.documentContextBeforeInput?.count ?? 0, known: known)
        refreshPasteOffer()
        render()
    }

    /// When the keyboard goes away and when a message is sent, so what was learned outlives the keyboard being ended.
    private func keepLog() {
        guard let log = engine.log else { return }
        let name = sessionName
        MemoryStore.queue.async { SessionLogs.save(log, as: name) }
    }

    private func saveMemory() {
        if let memory = engine.corrector?.memory { memoryStore.save(memory, sharing: hasFullAccess) }
    }

    private func saveTyping() {
        noteTyping()
        TypingStats.save(typingLog.take(), sharing: hasFullAccess)
    }

    /// Notes what typing did, in the hour and app it happened in: the engine's tally changes only as you type.
    private func noteTyping() {
        let now = Date.now
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour], from: now)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        typingLog.note(
            engine.tally, at: ProcessInfo.processInfo.systemUptime, day: day, hour: parts.hour ?? 0, app: hostApp ?? "")
    }

    /// The screen the keys are laid out for, by the room iOS gives the keyboard, never the device alone: the iPad's
    /// screen, or, in the iPad's floating keyboard (a window about 320 wide), an iPhone that wide held upright, which is
    /// what Apple's floating keyboard is.
    private var screenSize: CGSize {
        let screen = view.window?.windowScene?.screen.bounds.size ?? view.bounds.size
        guard isFloating else { return screen }
        return CGSize(width: view.bounds.width, height: max(screen.width, screen.height))
    }

    private var isFloating: Bool {
        traitCollection.userInterfaceIdiom == .pad && view.bounds.width > 0 && view.bounds.width < 500
    }

    private var device: DeviceClass {
        DeviceClass(
            isPad: traitCollection.userInterfaceIdiom == .pad && !isFloating,
            shortSide: min(screenSize.width, screenSize.height))
    }

    /// The iPhone Duo draws no globe under a third-party keyboard, yet its iOS 27.1 simulator says none is needed, so
    /// on its screens (the only iPhones over 440pt on the short side) iikb always offers the next keyboard.
    private var showsGlobe: Bool {
        needsInputModeSwitchKey || (device == .phone && Duo.isDuo(short: min(screenSize.width, screenSize.height)))
    }

    /// What a source sees: the field's text as the keyboard knows it, with Full Access, outside password and code fields.
    private func tellSources(_ author: FieldUpdate.Author) {
        guard hasFullAccess, line == nil, !hostField.isPrivate, let field else { return }
        sources.observe(
            FieldUpdate(
                field: field, before: engine.text.before, after: engine.text.after ?? "", by: author,
                traits: engine.traits,
                at: Date().timeIntervalSince1970, app: hostApp
            ))
    }

    private var hint: String? {
        guard hasFullAccess, let field else { return nil }
        return sources.hint(for: field, app: hostApp)
    }

    private func render() {
        guard isShown else { return }
        if hardwarePresentation == .hidden, hardwareCanDismiss {
            // The system owns keyboard visibility; request dismissal once per appearance, never force a zero-height view.
            if !hardwareDismissalRequested {
                hardwareDismissalRequested = true
                clearStuckInput()
                dismissKeyboard()
            }
            return
        }
        if hardwarePresentation != .hidden { hardwareDismissalRequested = false }
        if hostField.isPrivate || view.bounds.width < 300 || line != nil || engine.panel != nil
            || (mediaMode.map { !engine.settings.actions.contains($0.panel) } ?? false)
        {
            closeMedia()
        }
        tellSources(.keyboard)
        noteTyping()
        let device = device
        let screen = Size(width: screenSize.width, height: screenSize.height)
        var inputLayout = engine.layout(on: device, screen: screen, showsGlobe: showsGlobe)
        inputLayout.showsLanguageSwitch = [.hebrew, .english].contains(inputLayout.languages[0])
        if device != .phone, input == nil { inputLayout.showsMicKey = false }
        let keys = KeyboardGeometry(
            inputLayout, screen: screen,
            window: view.bounds.width, style: .current)
        let (context, layout, height) = (keys.context, keys.layout, keys.height)
        layoutContext = context
        var metrics = keys.metrics
        let emoji = line == nil && engine.panel == .emoji
        let wanted =
            emoji
            ? metrics.toolbar.emoji : metrics.toolbar.showing(engine.panel, compact: engine.settings.compactPanels)
        let inPlace = panelInKeysPlace
        let overKeys = PanelView.height(over: MessageField.withPhotos, toolbar: wanted)
        let tall = max(height + wanted.height + overKeys, Double(screenSize.height) - roomForApp - beneath)
        let ask =
            line != nil
            ? (keysUp ? tall - height : wanted.height)
            : inPlace ? (emoji ? wanted.emojiStrip : wanted.height) : panelOpen ? wanted.panelHeight : wanted.height
        let keysHeight = compactKeys ? 0 : line != nil && !keysUp ? tall - ask : height
        let room = view.bounds.height
        let aboveBar = Double(room) - wanted.height
        let least = picking && room > 0 ? min(height, max(aboveBar - overKeys, 0)) : height
        boxAlone =
            line != nil && keysUp && !picking && !compactKeys && room > 0
            && aboveBar - height < PanelView.height(over: MessageField.oneLine, toolbar: wanted)
        metrics.toolbar = wanted
        if ask == toolbarHeightConstraint.constant, keysHeight == keyboardHeightConstraint.constant, room > 0 {
            if engine.panel != nil, !inPlace { metrics.toolbar = wanted.fitting(room - height) }
            if !compactKeys && keysHeight == height {
                metrics = metrics.filling(room - ask, rows: layout.rows.count, shortRows: layout.shortRows)
            }
        }
        if toolbarHeightConstraint.constant != ask { toolbarHeightConstraint.constant = ask }
        keyboardView.slidesToType = engine.settings.slideToType && engine.panel == nil && engine.swipeModel != nil
        keyboardView.menu = (context.menuKeys(in: layout), context.menu, context.menuPick)
        if compactKeys {
            // The bar must have its own geometry even when a new extension never renders the key grid.
            let grid = keys.grid
            suggestionBar.keys = grid.barRow.map { (minX: $0.frame.x, maxX: $0.frame.x + $0.frame.width) }
        } else {
            keyboardView.update(
                layout: layout, signature: context.signature, metrics: metrics, faces: engine.faces(on: device),
                theme: theme)
        }
        renderToolbar(metrics, context: context)
        renderMenu(context, metrics: metrics)
        refreshClipboardDragVisibility()
        renderSuggestions()

        if keyboardHeightConstraint.constant != keysHeight {
            keyboardHeightConstraint.constant = keysHeight
        }
        let minimum = compactKeys ? 0 : least
        if keysMinimumConstraint.constant != minimum { keysMinimumConstraint.constant = minimum }
    }

    /// The bar, or the open panel in its place, across the keys block.
    private func renderToolbar(_ metrics: KeyboardMetrics, context: LayoutContext) {
        let width = view.bounds.width
        let block = (
            minX: CGFloat(metrics.margin.leading + metrics.sideInset),
            maxX: width - CGFloat(metrics.margin.trailing + metrics.sideInset)
        )
        if metrics.toolbar != toolbar {
            toolbar = metrics.toolbar
            view.setNeedsLayout()
        }
        // 375 is the narrowest iPhone; only the iPad's floating keyboard is narrower.
        let narrow = width < 375
        let tools = narrow ? barTools(context).filter { $0.isMedia } : barTools(context)
        let panel = line != nil ? chatPanel : engine.panel.flatMap { panels[$0] }
        let inPlace = panelInKeysPlace
        panelView.focuses = hasFullAccess
        panelView.open(panel)
        panelView.isHidden = panel == nil
        panelView.inKeysPlace = inPlace
        panelView.fieldFirst = picking && !photos.attached.isEmpty || boxAlone
        if placed.map({ $0 != (line != nil, inPlace) }) ?? true {
            placed = (line != nil, inPlace)
            view.setNeedsLayout()
        }
        let emoji = line == nil && engine.panel == .emoji
        panelView.fieldOnTop = emoji
        emojiPanel.browsing = inPlace
        panelView.showsBack = line == nil || boxAlone
        panelView.bottomInset = line == nil ? PanelView.inset : CGFloat(metrics.bottomInset)
        suggestionBar.isHidden = engine.panel != nil && (!inPlace || emoji)
        panelView.block = block
        suggestionBar.toolbar = toolbar
        suggestionBar.maximumSlotWidth = metrics.toolbar.slot
        suggestionBar.update(tools: tools, open: mediaMode?.panel ?? engine.panel, theme: theme)
        suggestionBar.update(split: !compactKeys && context.allowsSplit ? context.isSplit : nil)
        let fresh = line != nil ? seen.update(chats) : []
        chatPanel.fresh = fresh
        chatPanel.tabsRow = (suggestionBar.chatRow.minX - block.minX, suggestionBar.chatRow.maxX - block.minX)
        chatPanel.moreFrame = suggestionBar.chatMore.offsetBy(dx: -block.minX, dy: 0)
        suggestionBar.update(
            chats: line != nil && !keysUp ? chats.list.map(\.name) : nil,
            open: chats.list.firstIndex { $0 == chats.open }, fresh: fresh, theme: theme)
        let returnsToKeyboard = menuShown || inPlace || mediaMode != nil || picking
        hasMore = context.showsMoreButton || returnsToKeyboard
        let leading = hasMore || line != nil
        suggestionBar.update(
            more: (line == nil || !keysUp || boxAlone) && leading, on: returnsToKeyboard,
            returnsToKeyboard: returnsToKeyboard)
        suggestionBar.update(
            prediction: compactKeysAvailable && line == nil && engine.settings.letters == .hebrew
                ? engine.settings.hebrewPredictionMode : nil, theme: theme)
        suggestionBar.update(offered: updateOffered && !narrow)
        suggestionBar.update(edits: menuShown && panel == nil ? edits : nil, theme: theme)
        let paste = pasteOffer
        let imagePending = paste?.kind == .image && pasteThumbnail == nil
        let representationPending =
            paste?.kind.requiresSystemPaste == true && paste?.kind != .formattedText && pasteProviders.items.isEmpty
        suggestionBar.update(
            paste: !isShown || hostField.isPrivate || menuShown || mediaMode != nil || imagePending
                || representationPending ? nil : paste,
            theme: theme, thumbnail: pasteThumbnail)
        placeMic()
        let inputStatus = input?.status ?? InputStatus()
        let micPhase = MicButton.Phase(inputStatus.phase)
        suggestionBar.update(
            mic: micPhase, recorded: inputStatus.recorded, saved: inputStatus.writing, waitingFor: inputStatus.waiting,
            notice: notice ?? hint, theme: theme)
        keyMic.show(micPhase, theme: theme)
        var shown = metrics
        if inPlace {
            shown.toolbar.results = PanelView.results(
                inKeysPlace: keyboardView.bounds.height, field: metrics.toolbar.field)
        }
        if let line {
            chatPanel.photos = photos.attached.map(\.url)
            chatPanel.show(line, typing: keysUp, picking: picking, alone: boxAlone)
            panelView.show(query: line.text, caret: line.caret, theme: theme, metrics: shown)
        } else if panel != nil {
            panelView.show(query: engine.query, theme: theme, metrics: shown)
        }
    }

    /// The one mic: the Record Key while it's on screen, the bar's otherwise, and none without the dictation button,
    /// where a dictation started in the app still shows in the bar.
    private func placeMic() {
        let keysShown = !compactKeys && !panelInKeysPlace && !menuShown && mediaMode == nil
        let showsInput = input != nil && engine.settings.dictationButton
        suggestionBar.micInBar = showsInput && !(keyed && keysShown)
        keyMic.isHidden = !(keyed && showsInput && keysShown)
    }

    /// The bar's tools: on iPad the emoji's, where the emoji key is on, then your actions where the bar shows them
    /// (`KeyboardSettings.showsActions`), outside a chat, whose tabs take that room.
    private func barTools(_ context: LayoutContext) -> [Panel] {
        let emoji: [Panel] = engine.settings.emojiKey && context.device != .phone ? [.emoji] : []
        let actions = line == nil ? engine.settings.toolbarActions.filter { !emoji.contains($0) } : []
        return (emoji + actions).filter {
            if $0.isMedia { return line == nil && !hostField.isPrivate && view.bounds.width >= 300 }
            return panels[$0] != nil
        }
    }

    /// Whether the open panel's Back returns to the menu: not for one opened from a key, nor from the bar without a
    /// More button, whose menu would then have no way out.
    private var backToMenu = true
    /// The bar has its More button.
    private var hasMore = true

    /// The menu is in the keys' place: opened with More, while no panel is.
    private var menuShown: Bool { menuOpen && !panelOpen }

    /// The menu in the keys' place while it's open: the clipboard's, Transcripts' and the GIFs' shelves, then what the
    /// More button offers.
    private func renderMenu(_ context: LayoutContext, metrics: KeyboardMetrics) {
        let open = menuShown
        keyboardView.isHidden = compactKeys || open || panelInKeysPlace || picking || mediaMode != nil
        mediaPanel.show(mediaMode, theme: theme)
        photos.shown?.isHidden = !picking
        if open != !menuView.isHidden {
            menuView.isHidden = !open
            if open {
                let chats: [(Panel, PanelResults)] = hasChats ? [(.chats, chatShelf)] : []
                let kept: [Panel] = [.snippets] + (quicklinks.isEmpty ? [] : [.quicklinks])
                let media: [(Panel, PanelResults)] =
                    hostField.isPrivate
                    ? []
                    : [Panel.photos, .files].compactMap { (panel: Panel) -> (Panel, PanelResults)? in
                        guard engine.settings.actions.contains(panel), let shelf = mediaShortcuts[panel] else {
                            return nil
                        }
                        return (panel, shelf)
                    }
                menuView.open(
                    ([Panel.clipboard, .transcripts, .gif] + kept).compactMap { panel in
                        panels[panel].map { (panel, $0) }
                    } + media + chats + [(.textStyles, textStylesPanel), (.changeCase, changeCasePanel)])
            }
        }
        guard open else { return }
        let width = view.bounds.width
        let block = (
            minX: CGFloat(metrics.margin.leading + metrics.sideInset),
            maxX: width - CGFloat(metrics.margin.trailing + metrics.sideInset)
        )
        menuView.show(settings: context.menu.isEmpty, theme: theme, metrics: metrics, block: block)
        let dark = traitCollection.userInterfaceStyle == .dark
        menuView.show(
            look: engine.settings, dark: dark, theme: theme, predictionInToolbar: compactKeysAvailable)
    }

    /// Chats' shelf, with Full Access and an extension added, where the keyboard is an iPhone's width or more.
    private var hasChats: Bool {
        hasFullAccess && !chats.services.isEmpty && view.bounds.width >= 375
    }

    /// More opens the menu, and closes it, a chat, or a panel out in the keys' place, giving the keys back.
    private func toggleMenu() {
        suggestionBar.dismissModeMenus()
        feedback(.other)
        notice = nil
        if mediaMode != nil {
            closeMedia()
            return render()
        }
        if panelInKeysPlace || line != nil {
            menuOpen = false
            return closePanel()
        }
        menuOpen.toggle()
        if menuOpen, isShown, hasFullAccess, !hostField.isPrivate { clipboard.catchUp(clipboardBoard) }
        if menuOpen, hasChats { chats.start(opening: false) }
        if !menuOpen, line == nil { chats.stop() }
        render()
    }

    private func closeMedia() {
        guard mediaMode != nil else { return }
        mediaMode = nil
        mediaPanel.close()
    }

    private func toggleMedia(_ mode: MediaToolbarMode) {
        guard line == nil, !hostField.isPrivate, view.bounds.width >= 300, engine.settings.actions.contains(mode.panel)
        else { return }
        feedback(.other)
        notice = nil
        clearStuckInput()
        if mediaMode == mode {
            closeMedia()
        } else {
            menuOpen = false
            closePanels(in: document)
            keysUp = false
            chats.stop()
            mediaMode = mode
        }
        render()
        view.setNeedsLayout()
    }

    /// Back steps out one level: the keys down, then the panel to the menu it was opened from. The emoji keyboard has
    /// none, as Apple's has none: its emoji key and return lower the keys, and ABC closes it.
    private func back() {
        if engine.panel == .form { return handle(.panel(nil)) }
        if keysUp { return lowerKeys() }
        let fromMenu = line != nil || backToMenu
        closePanel()
        if fromMenu {
            menuOpen = true
            if hasChats { chats.start(opening: false) }
            render()
        }
    }

    private func closePanel() {
        keysUp = false
        if line != nil { closeChat() } else { handle(.panel(nil)) }
    }

    /// The keys go back down, giving their place to the panel: the emoji keyboard's pages show again, its search emptied.
    private func lowerKeys() {
        (keysUp, picking) = (false, false)
        if engine.panel == .emoji, line == nil { return handle(.panel(.emoji)) }
        render()
    }

    /// A tap on the field of a panel in the keys' place: the keys come up to type into it.
    private func raiseKeys() {
        guard !keysUp || picking else { return }
        feedback(.other)
        (keysUp, picking) = (true, false)
        render()
    }

    /// iOS answered iikb's ask for access to the photos: the grid shows what it now may.
    private func photosAnswered() {
        if picking { photos.shown?.show(theme: theme) }
        mediaPanel.refreshPhotos()
    }

    /// Opens iikb to ask iOS for access to the photos, which the keyboard shares, and back to the app you're in, where
    /// the chat opens again as you left it; only from an app iikb can bring you back to.
    private func allowPhotos() {
        updateHost()
        guard KeyboardHost.returns(to: hostApp, apps: apps) else {
            notice = "Opening iikb would close this. Turn on photos from Chats in another app."
            return render()
        }
        askedFrom = KeyboardHost.process(of: self)
        keepChat()
        open(AppLink.Photos(back: hostApp).url)
    }

    /// The paperclip: your photos come up in the keys' place, or go back down to the chat.
    private func pickPhotos() {
        feedback(.other)
        if picking {
            (keysUp, picking) = (false, false)
            return render()
        }
        showPhotos()
    }

    /// Your photos in the keys' place, read again so a photo just taken, or access just given, shows.
    private func showPhotos() {
        if photos.shown == nil {
            let grid = photos.grid
            grid.onAllow = { [unowned self] in allowPhotos() }
            view.addSubview(grid)
        }
        photos.grid.show(theme: theme)
        (keysUp, picking) = (true, true)
        keepChat()
        render()
        view.setNeedsLayout()
    }

    /// Something picked in a panel or the menu's shelves is typed, and the menu gives the keys back.
    private func paste(_ text: String) {
        feedback(.input)
        menuOpen = false
        handle(.paste(text))
    }

    /// A panel's notice, like a GIF's "Copied": in its search row while the panel is open, in the bar once the menu,
    /// which has no search row, gives the keys back.
    private func noticed(_ panelNotice: String?) {
        if menuShown, let panelNotice {
            menuOpen = false
            notice = panelNotice
        }
        render()
    }

    private func open(_ panel: Panel, backToMenu: Bool = true) {
        feedback(.other)
        show(panel, backToMenu: backToMenu)
    }

    /// Text Styles or Change Case: a pick rewrites the text they act on, and the menu gives the keys back.
    private func rewritePanel(_ panel: Panel, placeholder: String) -> RewritePanel {
        let content = RewritePanel(panel, placeholder: placeholder)
        content.target = { [unowned self] in engine.rewriting }
        content.preview = { [unowned self] in engine.preview($0) }
        content.onPick = { [unowned self] in
            feedback(.input)
            menuOpen = false
            handle(.rewrite($0))
        }
        return content
    }

    /// Opens a panel without a tap of its own to feel, for a key that already played one as it went down. Its Back
    /// returns to the menu, or with `backToMenu` off, as from a key, to the letters.
    private func show(_ panel: Panel, backToMenu: Bool) {
        if let mode = MediaToolbarMode(panel: panel) { return toggleMedia(mode) }
        closeMedia()
        keysUp = false
        self.backToMenu = backToMenu
        if panel == .chats { return openChat() }
        handle(.panel(panel))
    }

    private var pasteOffer: Copied? {
        guard isShown, hasFullAccess, !hostField.isPrivate else { return nil }
        guard let explicitMedia else { return engine.pasteOffer }
        guard offeredClipboardChange == explicitMedia.change,
            clipboardBoard.changeCount == explicitMedia.change,
            !engine.traits.isPrivate, engine.panel == nil, engine.fill == nil, engine.text.isKnown
        else { return nil }
        return explicitMedia.offer
    }

    private func refreshPasteOffer() {
        guard isShown, hasFullAccess, !hostField.isPrivate else {
            clipboardPanel.invalidateDragContent()
            clipboardDragVisible = false
            engine.copied = nil
            pasteThumbnail = nil
            pasteProviders = PasteOfferProviders()
            offeredClipboardChange = nil
            explicitMedia = nil
            return
        }
        let board = clipboardBoard
        let change = board.changeCount
        guard offeredClipboardChange != change else { return }
        offeredClipboardChange = change
        pasteThumbnail = nil
        pasteProviders = PasteOfferProviders()
        explicitMedia = nil
        engine.copied = ClipboardStore.pasteOffer(board)
        guard engine.copied != nil else { return }
        preparePasteItemProviders(change: change)
        let generation = pasteProviders.generation
        clipboard.preview(board, change: change) { [weak self] offer, thumbnail, _ in
            guard let self, self.isShown, self.hasFullAccess, !self.hostField.isPrivate,
                self.pasteProviders.generation == generation,
                self.offeredClipboardChange == change, board.changeCount == change,
                self.engine.copied != nil, let offer
            else { return }
            self.engine.copied = offer
            self.pasteThumbnail = thumbnail
            self.render()
        }
    }

    /// Freeze all original representations before a drag starts, independently of the source app's lifetime.
    private func preparePasteItemProviders(change: Int) {
        guard engine.copied?.kind.requiresSystemPaste == true, let request = pasteProviders.begin() else { return }
        let board = clipboardBoard
        clipboard.itemProviders(board, change: change) { [weak self] providers in
            guard let self, self.isShown, self.hasFullAccess, !self.hostField.isPrivate,
                self.offeredClipboardChange == change, board.changeCount == change,
                self.engine.copied != nil, self.pasteProviders.finish(request, with: providers)
            else { return }
            self.render()
        }
    }

    // Cross-process pasteboard notifications are not guaranteed while the keyboard
    // remains visible. Revalidate metadata at the user's touch, before drag recognition.
    private func preparePasteOfferForTouch() {
        guard isShown, hasFullAccess, !hostField.isPrivate else { return }
        let change = clipboardBoard.changeCount
        if offeredClipboardChange == change {
            if pasteOffer?.kind == .formattedText { preparePasteItemProviders(change: change) }
            return
        }
        refreshPasteOffer()
        // Avoid invalidating hit testing mid-touch. For a new image the preview callback
        // replaces the existing thumbnail atomically when its matching bytes are ready.
        if engine.copied?.kind != .image {
            Task { @MainActor [weak self] in self?.render() }
        }
    }

    // Only an explicit drag may forward the selected clipboard item providers.
    private func pasteDragItems() -> [UIDragItem] {
        guard isShown, hasFullAccess, !hostField.isPrivate,
            pasteOffer?.kind.requiresSystemPaste == true
        else { return [] }
        let board = clipboardBoard
        guard offeredClipboardChange == board.changeCount else {
            preparePasteOfferForTouch()
            return []
        }
        return pasteProviders.items.map { UIDragItem(itemProvider: $0) }
    }

    /// What the menu's edits can do now. Without Full Access a keyboard can't reach the clipboard, so every edit is offered and
    /// a tap says why it can't.
    private var edits: SuggestionBar.Edits {
        guard hasFullAccess else { return .init(cut: true, copy: true, paste: true) }
        let selected = !(hostField.selected.isEmpty && engine.text.selected.isEmpty)
        return .init(
            cut: selected, copy: selected,
            paste: isShown && !hostField.isPrivate
                && (ClipboardStore.pasteOffer(clipboardBoard) != nil
                    || explicitMedia?.change == clipboardBoard.changeCount)
        )
    }

    private var selection: String {
        let selected = textDocumentProxy.selectedText ?? ""
        return selected.isEmpty ? engine.text.selected : selected
    }

    /// One of the menu's edits, after which it gives the keys back. What you copy or cut joins the clipboard's history.
    private func edit(_ edit: SuggestionBar.Edit) {
        guard isShown, !hostField.isPrivate else { return }
        menuOpen = false
        feedback(.other)
        guard hasFullAccess else {
            notice = KeyboardL10n.text("Copy and paste need Allow Full Access in Settings › Apps › iikb › Keyboards")
            return render()
        }
        if edit == .paste {
            let board = clipboardBoard
            guard
                let offer = (explicitMedia?.change == board.changeCount ? explicitMedia?.offer : nil)
                    ?? ClipboardStore.pasteOffer(board)
            else {
                notice = KeyboardL10n.text("Clipboard empty or unavailable. Use the app’s Paste menu.")
                return render()
            }
            guard !offer.kind.requiresSystemPaste, offer.hasTextFallback else {
                notice = KeyboardL10n.text("Use the app’s Paste menu or ⌘V to keep the original format.")
                return render()
            }
            guard let text = ClipboardStore.textForPaste(board) else {
                KeyboardAccessReport.publish(fullAccess: hasFullAccess, pasteObserved: false)
                notice = KeyboardL10n.text("Clipboard empty or unavailable. Use the app’s Paste menu.")
                return render()
            }
            notice = nil
            engine.copied = nil
            pasteThumbnail = nil
            pasteProviders = PasteOfferProviders()
            KeyboardAccessReport.publish(fullAccess: hasFullAccess, pasteObserved: true)
            return handle(.paste(text))
        }
        let text = selection
        if !text.isEmpty {
            clipboardBoard.string = text
            clipboard.catchUp(clipboardBoard)
            if edit == .cut { engine.perform(.delete, in: document) }
        }
        render()
    }

    private var theme: KeyboardTheme {
        KeyboardTheme.current(
            for: traitCollection, settings: engine.settings)
    }

    private var ranking = false
    /// From viewWillAppear to viewWillDisappear, and not while the host app is in the background, so a ranking job or
    /// answer that finishes then draws nothing. It saves work, not crashes: those notifications don't always come
    /// (`hostField`).
    private var isShown: Bool { appeared && !hostAway }
    private var allowsContentDrag: Bool { isShown && hasFullAccess && !hostField.isPrivate }

    /// A menu shelf and the full panel share one history cache. Release it when either leaves the screen.
    private func refreshClipboardDragVisibility() {
        let visible = allowsContentDrag && PanelTextDrag.visible(clipboardPanel)
        if clipboardDragVisible && !visible { clipboardPanel.invalidateDragContent() }
        clipboardDragVisible = visible
    }
    private var appeared = false
    private var hostAway = false

    @objc private func hostLeft() {
        cloudPredictionTask?.cancel()
        suggestionBar.dismissModeMenus()
        hostAway = true
        hostField = HostField()
        refreshPasteOffer()
        closeMedia()
        clearStuckInput()
        KeyboardHealth.hidden(self)
        notify(.hostLeft)
    }

    @objc private func hostCameBack() {
        hostAway = false
        guard appeared else { return }
        physicalKeyboardChanged()
        KeyboardHealth.hostCameBack(self, in: hostApp)
        notify(.hostCameBack(field: field))
        syncWithDocument()
    }

    @objc private func physicalKeyboardChanged() {
        let connected = traitCollection.userInterfaceIdiom == .pad && GCKeyboard.coalesced != nil
        if connected != physicalKeyboardConnected {
            physicalKeyboardConnected = connected
            clearStuckInput()
        }
        if isShown { render() }
    }

    /// While the space bar trackpad is held the bar keeps what it showed, as Apple's does, and ranks once it's let go.
    private var trackpadHeld = false
    private let appleHebrewTextChecker = AppleHebrewTextChecker()
    private var cloudPredictionTask: Task<Void, Never>?
    private var cloudRankingMayBeVisible = false
    private var cloudSuppressed = false

    private func renderSuggestions() {
        guard isShown, !trackpadHeld else { return }
        let style = engine.settings.dictationStyle(in: hostApp)
        let own = hostApp.map { engine.settings.appDictationStyles[$0] != nil } ?? false
        suggestionBar.update(
            styles: hasFullAccess && hostApp != nil
                ? DictationStyle.allCases.map { KeyboardL10n.text($0.title) } : nil,
            picked: DictationStyle.allCases.firstIndex(of: style) ?? 0,
            reset: own
                ? String(
                    format: KeyboardL10n.text("Use Default (%@)"),
                    KeyboardL10n.text(engine.settings.dictationStyle.title)) : nil, theme: theme)
        guard engine.suggestionsAreStale else {
            return suggestionBar.update(
                engine.suggestions, emoji: engine.emojiSuggestions, enabled: engine.showsSuggestions, theme: theme)
        }
        cloudPredictionTask?.cancel()
        guard !ranking, var job = engine.suggestionJob() else { return }
        if let word = job.hebrewSystemQuery, let candidates = appleHebrewTextChecker.candidates(for: word) {
            job.addHebrewSystemCandidates(candidates)
        }
        let preparedJob = job
        ranking = true
        Task.detached(priority: .userInitiated) { [weak self] in
            var job = preparedJob
            job.run()
            await self?.finish(job)
        }
    }

    private func finish(_ job: SuggestionJob) {
        ranking = false
        engine.finish(job)
        renderSuggestions()
        guard isShown, hasFullAccess, line == nil, !hostField.isPrivate, !trackpadHeld, !cloudSuppressed,
            let plan = job.cloudPlan, engine.canApplyCloud(plan), let field, let code = NivCloudAccess.load()
        else { return }
        cloudPredictionTask?.cancel()
        cloudPredictionTask = Task { [weak self] in
            let words = await NivCloudClient.predict(plan, code: code)
            guard !Task.isCancelled, let self, self.field == field, self.isShown,
                self.hasFullAccess, self.line == nil, !self.hostField.isPrivate, !self.trackpadHeld,
                !self.cloudSuppressed,
                self.engine.applyCloud(words, to: plan)
            else { return }
            self.cloudRankingMayBeVisible = true
            self.renderSuggestions()
        }
    }

    private func handle(_ event: KeyboardEvent) {
        switch event {
        case .paste, .dictated, .snippet, .quicklink, .rewrite:
            cloudSuppressed = true
            cloudPredictionTask?.cancel()
        default: break
        }
        switch event {
        case .down(let key, _):
            feedback(Self.haptic(for: key))
            if key.action == .delete { startDeleteRepeat() }
            if notice != nil {
                notice = nil
                render()
            }
        case .up(let key) where key.action == .delete:
            deleteRepeat = nil
        case .deleteSlide:
            guard engine.handle(event, in: document) else { return }
            deleteRepeat = nil
            feedback(.deletionRepeat)
            return render()
        case .trigger(let key) where key.action == .dismiss:
            return dismissKeyboard()
        case .trigger(let key) where key.action == .switchLanguage:
            return switchTypingLanguage()
        case .trigger(let key) where key.action == .nextKeyboard:
            return advanceToNextInputMode()
        case .trigger(let key) where key.action == .dictate:
            updateHost()
            input?.tap()
            return
        case .trigger(let key)
        where key.action == .return && keysUp && line == nil && engine.panel != nil && engine.panel != .form:
            return lowerKeys()
        case .trigger(let key) where key.action == .emoji && line == nil:
            if keysUp, engine.panel == .emoji { return lowerKeys() }
            keysUp = false
        case .type:
            TouchTrace.shared.mark("typed")
        case .oneHanded(let hand), .pick(let hand):
            SettingsStore.set(hand, sharing: hasFullAccess)
        case .split(let split):
            SettingsStore.set(split, for: \.split, sharing: hasFullAccess)
        case .settings:
            open(AppLink.keyboard)
        case .panel:
            closeMedia()
            menuOpen = false
        case .nextKeyboard:
            advanceToNextInputMode()
        case .cursorLines(let count) where line == nil && fieldLines.lineHeight != nil:
            return fieldLines.move(count, process: KeyboardHost.process(of: self), before: engine.text.before)
        default:
            break
        }
        if engine.handle(event, in: document) {
            if line != nil, engine.fill != nil { engine.handle(.panel(nil), in: document) }
            render()
        }
        switch engine.takeFinished() {
        case .keep(let snippet):
            SnippetStore.keep(snippet)
            settingsChanged()
        case .open(let link):
            if let url = URL(string: link) { open(url) }
        case nil:
            break
        }
    }

    /// A snippet or quicklink picked in its panel or shelf is typed, once any arguments are filled in, and the menu
    /// gives the keys back.
    private func insert(_ event: KeyboardEvent) {
        feedback(.input)
        menuOpen = false
        handle(event)
    }

    /// Closes a form, then the panel it came from.
    private func closePanels(in document: some TextDocument) {
        if engine.fill != nil { engine.handle(.panel(nil), in: document) }
        engine.handle(.panel(nil), in: document)
    }

    /// The chats panel opens with its line in place of the app's field, which the keys type into as into a message box,
    /// return starting a new line and the box's ↑ sending.
    private func openChat(_ text: String = "", at chat: String? = nil, keysUp: Bool = false) {
        guard line == nil else { return }
        menuOpen = false
        self.keysUp = keysUp
        closePanels(in: hostDocument)
        engine.leaveField()
        let line = LineDocument(text)
        self.line = line
        engine.update(InputTraits())
        engine.documentChanged(line)
        chats.reload()
        chats.start(at: chat)
        keepChat()
        render()
    }

    /// Notes the open chat where the next keyboard finds it, as it opens, as it switches and as the keyboard goes away,
    /// so even a keyboard iOS ends while it's up comes back to it.
    private func keepChat() {
        guard let line, let field else { return }
        Self.keptChat.save(
            KeptChat(
                field: field, chat: chats.open?.id, text: line.text, keysUp: keysUp && !picking, drafts: drafts,
                photos: photos.attached, picking: picking, askedFrom: askedFrom))
    }

    /// Another chat from its pill, the line you'd begun kept with the chat you left and the one you'd begun in this chat
    /// put back.
    private func switchChat(to chat: Chats.Chat) {
        guard let line, chat != chats.open else { return }
        if let open = chats.open { drafts[open.id] = line.text.isEmpty ? nil : line.text }
        line.clear()
        line.insert(drafts.removeValue(forKey: chat.id) ?? "")
        chats.pick(chat)
        engine.documentChanged(line)
        keepChat()
        render()
    }

    /// Back to the app's field, as the keyboard found it.
    private func closeChat() {
        guard line != nil else { return }
        photos.clear()
        leaveChat()
        // After the photos, since clearing them keeps the chat again (`photos.changed`).
        Self.keptChat.remove()
        syncWithDocument()
    }

    private func leaveChat() {
        guard line != nil else { return }
        photos.dropGrid()
        picking = false
        chats.stop()
        engine.leaveField()
        line = nil
        keysUp = false
        askedFrom = nil
    }

    /// What the box's ↑ took from the line goes to the open chat with the photos attached, which keeps them until its
    /// extension has them, and the chat comes back down to read when it sent photos or was its box alone, which shows
    /// no messages. With no chat open to keep it, the text comes back to the line.
    private func send(_ text: String) {
        engine.documentChanged(document)
        render()
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !photos.attached.isEmpty else { return }
        if chats.send(text, photos: photos.attached) {
            if !photos.attached.isEmpty || boxAlone { (keysUp, picking) = (false, false) }
            return photos.clear()
        }
        guard let line, !text.isEmpty else { return }
        line.insert(text)
        engine.documentChanged(line)
        render()
    }

    /// Opens a link from the keyboard. Apps can't be opened from a keyboard through public API, so this goes through
    /// the responder chain to the host's UIApplication, as voice keyboards do.
    func open(_ url: URL) {
        var responder: UIResponder? = self
        while let next = responder {
            if let application = next as? UIApplication { return application.open(url) }
            responder = next.next
        }
    }

    private func clearStuckInput() {
        if deleteRepeat != nil {
            KeyboardHealth.note("delete repeat was still running when the keyboard hid")
            deleteRepeat = nil
        }
        let stuck = keyboardView.cancelTouches()
        if stuck > 0 {
            KeyboardHealth.note("\(stuck) key touch\(stuck == 1 ? "" : "es") stayed down when the keyboard hid")
        }
    }

    private func startDeleteRepeat() {
        if deleteRepeat != nil {
            KeyboardHealth.note("delete started while a previous delete repeat was still running")
        }
        var emptyTicks = 0
        var loggedEmpty = false
        deleteRepeat = DeleteRepeat { [unowned self] words in
            guard isShown else {
                KeyboardHealth.note("delete repeat fired while the keyboard was hidden")
                deleteRepeat = nil
                return
            }
            if engine.text.isEmpty {
                emptyTicks += 1
                if emptyTicks == 12, !loggedEmpty {
                    loggedEmpty = true
                    KeyboardHealth.note("delete repeat kept firing on an empty field")
                }
            } else {
                emptyTicks = 0
            }
            if words { engine.deleteWord(in: document) } else { engine.perform(.delete, in: document) }
            feedback(words ? .deletionRapid : .deletionRepeat)
            render()
        }
    }

    private func stopSystemGesturesDelayingTouches() {
        view.window?.gestureRecognizers?.forEach {
            $0.delaysTouchesBegan = false
            $0.delaysTouchesEnded = false
        }
    }

    private func feedback(_ haptic: KeyHaptics.Kind) {
        if engine.settings.sound { clicks.play(haptic) }
        if hapticsEnabled { haptics.play(haptic) }
    }

    private static func haptic(for key: Key) -> KeyHaptics.Kind {
        switch key.action {
        case .character: .input
        case .space, .tab: .separator
        case .delete: .deletion
        default: .other
        }
    }
}

extension FullKeyboardViewController: KeyboardSurface {
    var fullAccess: Bool { hasFullAccess }

    var settings: KeyboardSettings { engine.settings }

    var host: HostApp {
        HostApp(bundleID: hostApp, canReturn: KeyboardHost.returns(to: hostApp, apps: apps))
    }

    func write(_ write: Write) {
        if case .text = write { feedback(.input) }
        engine.write(write, in: document)
    }

    func say(_ notice: String?) {
        self.notice = notice
    }

    func changed() {
        render()
    }

    func show(_ panel: Panel?) {
        if let panel {
            show(panel, backToMenu: true)
        } else {
            menuOpen = false
        }
    }

    func attach(_ child: UIView) {
        if child.superview !== view { view.addSubview(child) }
    }

    func detach(_ child: UIView) {
        if child.superview === view { child.removeFromSuperview() }
    }
}

#if STAGE
    /// What the app's stage (App/Stage) does to the keyboard it draws, each as a finger would.
    public enum StageStep: Sendable {
        /// A key that acts as it goes down, like shift or a layer key, pressed and let go.
        case press(KeyAction, taps: Int = 1)
        /// Each character tapped at the middle of its key.
        case type(String)
        /// The More button.
        case more
        /// The open menu scrolled to its end, where Theme and Stop Animation are.
        case menuEnd
        /// A panel opened from the menu, or a chat from its shelf.
        case panel(Panel)
        /// A tap on the open panel's field, which brings the keys up.
        case raiseKeys
        /// A voice's loudness, with the seconds recorded so far, as the app publishes it.
        case hear(Float, recorded: Double)
    }

    extension FullKeyboardViewController {
        public func stage(_ step: StageStep) {
            switch step {
            case .press(let action, let taps):
                handle(.down(Key(action), tapCount: taps))
                handle(.up(Key(action)))
            case .type(let text):
                for character in text.map(String.init) {
                    let key = character == " " ? Key(.space) : Key.character(character.lowercased())
                    let frame = engine.corrector?.grid.rows.joined().first { $0.key.action == key.action }?.frame
                    let center = frame.map { (x: $0.x + $0.width / 2, y: $0.y + $0.height / 2) } ?? (x: 0, y: 0)
                    handle(.type(key, Tap(x: center.x, y: center.y, key: character)))
                }
            case .more:
                toggleMenu()
            case .menuEnd:
                view.layoutIfNeeded()
                menuView.scrollToEnd()
            case .panel(let panel):
                show(panel, backToMenu: true)
            case .raiseKeys:
                raiseKeys()
            case .hear(let level, let recorded):
                suggestionBar.hear(level, recorded: recorded)
                keyMic.hear(level)
            }
        }
    }
#endif
