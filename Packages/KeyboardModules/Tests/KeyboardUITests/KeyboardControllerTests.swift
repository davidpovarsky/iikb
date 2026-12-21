import Testing
import UIKit

@testable import FullKeyboard
@testable import KeyboardCore
@testable import KeyboardStore
@testable import KeyboardUI

/// The whole keyboard in this process, as iOS shows it in an app but over a field of the test's own (`Field`): the
/// menu, the panels and the emoji keyboard taking the keys' place and giving it back, and the menu's edits.
@MainActor
struct KeyboardControllerTests {
    @Test func aTemporaryCodeHintProtectsTheFieldWithoutChangingItsTypingRules() {
        let proxy = Field("")
        var host = FullKeyboardViewController.HostField()
        proxy.textContentType = .oneTimeCode
        host.read(proxy, id: "first")
        #expect(host.isPrivate)
        #expect(host.traits.allowsCorrection)
        proxy.textContentType = nil
        proxy.insertText("134679")
        host.read(proxy, id: "first")
        #expect(host.isPrivate)
        host.read(proxy, id: nil)
        #expect(host.isPrivate)
        host.read(Field(""), id: "second")
        #expect(!host.isPrivate)
        host.read(proxy, id: "first")
        #expect(host.isPrivate)
    }

    @Test func secureInputBeforeAnIdentifierArrivesStaysPrivate() {
        let proxy = Field("")
        var host = FullKeyboardViewController.HostField()
        proxy.isSecureTextEntry = true
        host.read(proxy, id: nil)
        #expect(host.isPrivate)
        proxy.isSecureTextEntry = false
        host.read(proxy, id: "first")
        #expect(host.isPrivate)
        host.read(Field(""), id: "second")
        #expect(!host.isPrivate)
    }

    @Test func theMenuTakesTheKeysPlaceAndMoreGivesThemBack() throws {
        let keyboard = try Keyboard()
        keyboard.bar.onMore()
        #expect(keyboard.keys.isHidden && !keyboard.menu.isHidden, "More opens the menu in the keys' place")
        keyboard.bar.onMore()
        #expect(!keyboard.keys.isHidden && keyboard.menu.isHidden, "More again gives the keys back")
    }

    @Test func aPanelFromTheMenuSitsInTheKeysPlaceUntilItsSearchIsTapped() throws {
        let keyboard = try Keyboard()
        keyboard.bar.onMore()
        keyboard.menu.onOpen(.transcripts)
        #expect(keyboard.panelInKeysPlace, "a shelf's name opens its panel in the keys' place")

        keyboard.panel.onField()
        #expect(!keyboard.keys.isHidden && !keyboard.panel.isHidden, "tapping its search brings the keys up under it")
        keyboard.panel.onClose()
        #expect(keyboard.panelInKeysPlace, "back puts the keys down first and keeps the panel")
        keyboard.panel.onClose()
        #expect(!keyboard.menu.isHidden && keyboard.panel.isHidden, "back again returns to the menu")

        keyboard.menu.onOpen(.transcripts)
        keyboard.bar.onMore()
        #expect(
            !keyboard.keys.isHidden && keyboard.panel.isHidden, "More from a panel closes it and gives the keys back")
    }

    @Test func turningOffVoiceHidesItsMicAndShelvesAndIgnoresOldActions() throws {
        let previous = SettingsStore.load()
        defer { SettingsStore.save(previous) }
        var settings = KeyboardSettings.initial
        SettingsStore.save(settings)
        let oldSession = SettingsStore.voiceSession
        settings.extensions.remove(.voice)
        SettingsStore.save(settings)
        let session = SettingsStore.voiceSession
        #expect(session != nil && session != oldSession)
        let keyboard = try Keyboard()
        #expect(!keyboard.bar.micInBar)
        keyboard.bar.onMic()
        #expect(keyboard.notice == nil)
        keyboard.bar.onTool(.transcripts)
        #expect(!keyboard.keys.isHidden && keyboard.panel.isHidden)
        keyboard.bar.onMore()
        #expect(Keyboard.find(TranscriptsPanel.self, in: keyboard.menu) == nil)
        keyboard.menu.onOpen(.clipboard)
        #expect(keyboard.panelInKeysPlace)
        keyboard.beginAppearanceTransition(false, animated: false)
        keyboard.endAppearanceTransition()
        settings.extensions.insert(.voice)
        SettingsStore.save(settings)
        #expect(SettingsStore.voiceSession == session)
        keyboard.beginAppearanceTransition(true, animated: false)
        keyboard.endAppearanceTransition()
        keyboard.view.layoutIfNeeded()
        #expect(keyboard.bar.micInBar)
        keyboard.bar.onTool(.transcripts)
        #expect(keyboard.panelInKeysPlace)
    }

    @Test func anActionInTheBarOpensItsPanel() throws {
        let keyboard = try Keyboard()
        keyboard.bar.onTool(.clipboard)
        #expect(keyboard.panelInKeysPlace)
    }

    @Test func disablingClipboardClosesItsPanelAndRejectsStaleActions() throws {
        let previous = SettingsStore.load()
        defer { SettingsStore.save(previous) }
        var settings = KeyboardSettings.initial
        settings.actionsInBar = true
        settings.actions = [.clipboard, .gif]
        SettingsStore.save(settings)
        let keyboard = try Keyboard()
        func shows(_ panel: Panel) -> Bool {
            keyboard.bar.subviews.contains { $0.accessibilityIdentifier == "iikb.tool.\(panel)" }
        }
        #expect(shows(.clipboard))
        #expect(shows(.gif) == (Klipy.shared != nil))
        keyboard.bar.onTool(.clipboard)
        #expect(keyboard.panelInKeysPlace)

        settings.extensions.subtract([.clipboard, .gifs])
        SettingsStore.save(settings)
        keyboard.settingsChanged()
        #expect(keyboard.panel.isHidden && !keyboard.keys.isHidden)
        #expect(!shows(.clipboard) && !shows(.gif))
        keyboard.bar.onTool(.clipboard)
        #expect(keyboard.panel.isHidden)
        keyboard.bar.onMore()
        #expect(Keyboard.find(ClipboardPanel.self, in: keyboard.menu) == nil)
        #expect(Keyboard.find(GifPanel.self, in: keyboard.menu) == nil)
        keyboard.menu.onOpen(.clipboard)
        #expect(!keyboard.menu.isHidden && keyboard.panel.isHidden)

        settings.extensions.insert(.clipboard)
        SettingsStore.save(settings)
        keyboard.settingsChanged()
        #expect(shows(.clipboard))
        #expect(!keyboard.menu.isHidden && Keyboard.find(ClipboardPanel.self, in: keyboard.menu) != nil)
        keyboard.menu.onOpen(.clipboard)
        #expect(keyboard.panelInKeysPlace)
    }

    @Test func snippetsAndQuicklinksShareTheMenuAndFillWithoutFullAccess() throws {
        let previous = SettingsStore.load()
        let snippets = SnippetStore.snippets()
        let links = SnippetStore.quicklinks()
        defer {
            SnippetStore.save(snippets)
            SnippetStore.save(links)
            SettingsStore.save(previous)
        }
        var settings = KeyboardSettings.initial
        SettingsStore.save(settings)
        let greeting = Snippet(name: "Hello", text: "Hello {argument}!")
        let link = Quicklink(name: "Docs", link: "https://example.invalid")
        SnippetStore.save([greeting])
        SnippetStore.save([Quicklink]())
        let keyboard = try Keyboard()
        keyboard.bar.onMore()
        let shelf = try #require(Keyboard.find(SnippetsPanel.self, in: keyboard.menu))
        #expect(Keyboard.all(SnippetsPanel.self, in: keyboard.menu).count == 1)
        #expect(shelf.items().map(\.id) == [greeting.id])
        #expect(shelf.onCreate?() == .fullAccess)
        shelf.onPick(greeting.id)
        let form = try #require(Keyboard.find(FormPanel.self, in: keyboard.panel))
        #expect(keyboard.menu.isHidden && !keyboard.keys.isHidden && keyboard.field.text.isEmpty)
        keyboard.keys.onEvent(.type(Key(.character("a")), Tap(x: 0, y: 0, key: "a")))
        form.onNext()
        #expect(keyboard.field.text == "Hello a!" && keyboard.panel.isHidden)

        keyboard.bar.onMore()
        SnippetStore.save([link])
        keyboard.settingsChanged()
        let rows = Keyboard.all(SnippetsPanel.self, in: keyboard.menu)
        #expect(rows.count == 2)
        let quicklinks = try #require(rows.first { $0.items().first?.id == link.id })
        quicklinks.onPick(link.id)
        #expect(keyboard.field.text == "Hello a!https://example.invalid" && keyboard.menu.isHidden)

        keyboard.bar.onTool(.snippets)
        #expect(Keyboard.find(SnippetsPanel.self, in: keyboard.panel) === shelf)
        shelf.onPick(greeting.id)
        #expect(Keyboard.find(FormPanel.self, in: keyboard.panel) === form)
        settings.extensions.remove(.snippets)
        SettingsStore.save(settings)
        keyboard.settingsChanged()
        #expect(keyboard.panel.isHidden && !keyboard.keys.isHidden)
        keyboard.bar.onTool(.quicklinks)
        #expect(keyboard.panel.isHidden)
        keyboard.bar.onMore()
        #expect(Keyboard.find(SnippetsPanel.self, in: keyboard.menu) == nil)
        settings.extensions.insert(.snippets)
        SettingsStore.save(settings)
        keyboard.settingsChanged()
        #expect(Keyboard.all(SnippetsPanel.self, in: keyboard.menu).count == 2)
        shelf.onPick(greeting.id)
        #expect(keyboard.panel.isHidden && !keyboard.menu.isHidden)
    }

    @Test func actionsMakeRoomWhenSuggestionsFinishRanking() throws {
        let keyboard = try Keyboard()
        let bar = keyboard.bar
        bar.micInBar = false
        bar.update(tools: [.gif, .clipboard], theme: .lightCurrent)
        bar.update([], emoji: [], enabled: false, theme: .lightCurrent)
        bar.layoutIfNeeded()
        let tool = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.tool.clipboard" })
        let expanded = tool.frame.maxX
        bar.update([Suggestion("the", .candidate)], emoji: [], enabled: true, theme: .lightCurrent)
        bar.layoutIfNeeded()
        let word = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.suggestion.0" })
        #expect(!word.isHidden && tool.frame.maxX <= word.frame.minX && word.frame.minX < expanded)
    }

    @Test func onlyTheChatServiceGetsItsTokenWhenLoadingAttachments() throws {
        let service = ChatAccount(name: "Notes", url: URL(string: "https://example.invalid/chats")!, token: "test")
        func authorization(_ address: String) throws -> String? {
            let url = try #require(URL(string: address))
            return Chats.attachment(url, for: service)?.value(forHTTPHeaderField: "Authorization")
        }
        #expect(try authorization("https://example.invalid/photos/a") == "Bearer test")
        #expect(try authorization("https://media.example.invalid/photos/a") == nil)
        #expect(try authorization("https://example.invalid:8080/photos/a") == nil)
        #expect(try authorization("http://example.invalid/photos/a") == nil)
    }

    @Test func aChatsShelfCardOpensItsOwnDocumentAndOnlySendHandsItOver() throws {
        try withChats { account in
            let keyboard = try Keyboard("Host field", fullAccess: true)
            let host = try #require(keyboard.destinationID)
            keyboard.bar.onMore()
            let shelf = try #require(Keyboard.find(ChatShelf.self, in: keyboard.menu))
            let card = try #require(Keyboard.all(UIControl.self, in: shelf).first { $0.accessibilityLabel == "Two" })
            card.sendActions(for: .touchUpInside)
            let panel = try #require(Keyboard.find(ChatPanel.self, in: keyboard.panel))
            let second = try #require(keyboard.destinationID)
            #expect(second != host)
            let box = try #require(Keyboard.find(MessageField.self, in: keyboard.panel))
            #expect(keyboard.panelInKeysPlace && panel.room == .grown && !keyboard.panel.showsBack)

            keyboard.write(.dictated("hello"))
            keyboard.changed()
            #expect(panel.line.text == "hello" && keyboard.panelInKeysPlace)
            box.onTap()
            #expect(!keyboard.keys.isHidden)
            keyboard.keys.onEvent(.trigger(Key(.return)))
            box.onReplace(6..<6, "there")
            #expect(panel.line.text == "hello\nthere")
            #expect(!UnsentStore.load().contains { $0.service == account.id })
            box.onSelect(6..<11)
            keyboard.write(.text("again"))
            keyboard.changed()
            panel.onPick(0)
            #expect(keyboard.destinationID != second && keyboard.destinationID != host)
            #expect(panel.line.text.isEmpty)
            panel.onBrowse()
            #expect(keyboard.panelInKeysPlace)
            keyboard.bar.onChat(1)
            #expect(keyboard.destinationID == second)
            #expect(panel.line.text == "hello\nagain")

            box.onSend()
            let message = try #require(UnsentStore.load().first { $0.service == account.id })
            #expect(message.chat == "two" && message.text == "hello\nagain")
            #expect(panel.line.text.isEmpty)
            keyboard.bar.onMore()
            #expect(keyboard.destinationID == host)
            #expect(!keyboard.keys.isHidden && keyboard.panel.isHidden)
            keyboard.write(.text("!"))
            #expect(keyboard.field.text == "Host field!")
        }
    }

    @Test func aChatNeedsARealDestinationAndLosesItEvenWhileTheHostIsAway() throws {
        try withChats { account in
            let keyboard = try Keyboard("Host", fullAccess: true)
            let host = try #require(keyboard.fieldID)
            keyboard.bar.onMore()
            keyboard.menu.onOpen(.chats)
            let panel = try #require(Keyboard.find(ChatPanel.self, in: keyboard.panel))
            #expect(keyboard.destinationID == nil)
            panel.onPick(0)
            #expect(keyboard.destinationID == host + "/" + account.id + "one")
            NotificationCenter.default.post(name: .NSExtensionHostDidEnterBackground, object: nil)
            var settings = SettingsStore.load()
            settings.extensions.remove(.chats)
            SettingsStore.save(settings)
            keyboard.settingsChanged()
            NotificationCenter.default.post(name: .NSExtensionHostDidBecomeActive, object: nil)
            #expect(keyboard.panel.isHidden && keyboard.destinationID == host)
            #expect(keyboard.field.text == "Host")
        }
    }

    @Test func chatsReturnWithTheKeysInTheSameFieldAndLeaveOnARealFieldChange() throws {
        try withChats { _ in
            let first = try Keyboard("Host", fullAccess: true)
            first.bar.onMore()
            first.menu.onOpen(.chats)
            let box = try #require(Keyboard.find(MessageField.self, in: first.panel))
            box.onTap()
            first.write(.text("Draft"))
            first.beginAppearanceTransition(false, animated: false)
            first.endAppearanceTransition()

            let denied = try Keyboard("Host", fieldID: first.field.documentIdentifier)
            #expect(denied.panel.isHidden)
            let next = try Keyboard("Host", fullAccess: true, fieldID: first.field.documentIdentifier)
            let panel = try #require(Keyboard.find(ChatPanel.self, in: next.panel))
            #expect(panel.line.text == "Draft" && !next.keys.isHidden)
            next.textDidChange(nil)
            #expect(!next.panel.isHidden)
            next.field.documentIdentifier = UUID()
            next.textDidChange(nil)
            #expect(next.panel.isHidden && !next.keys.isHidden)
            next.write(.text("!"))
            #expect(next.field.text == "Host!")
        }
    }

    @Test func chatsNeedFullAccessAndDisablingThemRemovesAnOpenShelfOrPanel() throws {
        try withChats { _ in
            let denied = try Keyboard()
            denied.bar.onMore()
            #expect(Keyboard.find(ChatShelf.self, in: denied.menu) == nil)
            denied.show(.chats)
            #expect(denied.panel.isHidden)

            let keyboard = try Keyboard("Host", fullAccess: true)
            keyboard.bar.onMore()
            #expect(Keyboard.find(ChatShelf.self, in: keyboard.menu) != nil)
            var settings = SettingsStore.load()
            settings.extensions.remove(.chats)
            SettingsStore.save(settings)
            keyboard.settingsChanged()
            #expect(!keyboard.menu.isHidden && Keyboard.find(ChatShelf.self, in: keyboard.menu) == nil)
            keyboard.show(.chats)
            #expect(keyboard.panel.isHidden)

            settings.extensions.insert(.chats)
            settings.extensions.remove(.voice)
            SettingsStore.save(settings)
            keyboard.settingsChanged()
            #expect(Keyboard.find(ChatShelf.self, in: keyboard.menu) != nil)
            #expect(Keyboard.find(TranscriptsPanel.self, in: keyboard.menu) == nil && !keyboard.bar.micInBar)
            keyboard.menu.onOpen(.chats)
            let box = try #require(Keyboard.find(MessageField.self, in: keyboard.panel))
            box.onAttach()
            #expect(Keyboard.find(PhotoGrid.self, in: keyboard.view) != nil)
            settings.extensions.remove(.chats)
            SettingsStore.save(settings)
            keyboard.settingsChanged()
            #expect(Keyboard.find(PhotoGrid.self, in: keyboard.view) == nil)
            #expect(!keyboard.keys.isHidden && keyboard.panel.isHidden)
            keyboard.write(.text("!"))
            #expect(keyboard.field.text == "Host!")

            settings.extensions.insert(.chats)
            SettingsStore.save(settings)
            keyboard.settingsChanged()
            keyboard.show(.chats)
            #expect(!keyboard.panel.isHidden)
            keyboard.allowsFullAccess = false
            keyboard.settingsChanged()
            #expect(keyboard.panel.isHidden && !keyboard.keys.isHidden)

            keyboard.allowsFullAccess = true
            ChatAccountStore.save([])
            SettingsStore.save(settings)
            keyboard.settingsChanged()
            keyboard.bar.onMore()
            #expect(Keyboard.find(ChatShelf.self, in: keyboard.menu) == nil)
        }
    }

    private func withChats(_ run: (ChatAccount) throws -> Void) throws {
        let accounts = ChatAccountStore.load()
        let settings = SettingsStore.load()
        let shown = Chats.shown.read().value
        let account = ChatAccount(name: "Notes", url: URL(string: "https://example.invalid/\(UUID())")!)
        defer {
            for message in UnsentStore.load() where message.service == account.id { UnsentStore.remove(message) }
            if let shown { Chats.shown.save(shown) } else { Chats.shown.remove() }
            ChatAccountStore.save(accounts)
            SettingsStore.save(settings)
        }
        SettingsStore.save(.initial)
        ChatAccountStore.save([account])
        let list = ["One", "Two"].map {
            Chats.Shown.Listed(service: account.id, id: $0.lowercased(), name: $0, line: nil, pinned: false)
        }
        try #require(Chats.shown.save(Chats.Shown(list: list, seen: [:])))
        try run(account)
    }

    @Test func theEmojiKeyPutsTheEmojiKeyboardInTheKeysPlaceAndABCBringsThemBack() throws {
        let keyboard = try Keyboard()
        keyboard.keys.onEvent(.trigger(Key(.emoji)))
        let emoji = try #require(Keyboard.find(EmojiPanel.self, in: keyboard.view))
        #expect(keyboard.panelInKeysPlace && !emoji.isHidden)
        emoji.onLetters()
        #expect(!keyboard.keys.isHidden && keyboard.panel.isHidden)
    }

    /// What Paste reads from another app's copy only the installed keyboard can: iOS refuses this process the read.
    @Test func theMenusCutTakesTheSelectionOutWithFullAccess() throws {
        let keyboard = try Keyboard("hi Sightglass")
        keyboard.allowsFullAccess = true
        keyboard.field.select("Sightglass")
        keyboard.textDidChange(nil)
        keyboard.bar.onMore()
        keyboard.bar.onEdit(.cut)
        #expect(keyboard.field.text == "hi ", "Cut takes the selection out")
        #expect(keyboard.menu.isHidden, "and the menu gives the keys back")
    }

    @Test func withoutFullAccessAnEditSaysWhy() throws {
        let keyboard = try Keyboard("hi ")
        keyboard.bar.onEdit(.paste)
        #expect(keyboard.field.text == "hi ")
        #expect(keyboard.notice?.contains("Allow Full Access") == true)
    }

    @Test func theMenuPicksAThemeAndAStopAnimationInPlace() throws {
        let keyboard = try Keyboard()
        keyboard.bar.onMore()
        let picked = keyboard.tiles.filter(\.picked).compactMap(\.accessibilityIdentifier)
        defer {
            for id in picked {
                if let theme = ThemeName(rawValue: id.replacing("iikb.look.theme.", with: "")) {
                    keyboard.menu.onTheme(theme)
                }
                if let stop = StopAnimation(rawValue: id.replacing("iikb.look.stop.", with: "")) {
                    keyboard.menu.onStop(stop)
                }
            }
        }
        keyboard.menu.onTheme(.mechanical)
        keyboard.menu.onStop(.drain)
        let now = keyboard.tiles.filter(\.picked).compactMap(\.accessibilityIdentifier)
        #expect(Set(now) == ["iikb.look.theme.mechanical", "iikb.look.stop.drain"])
        #expect(!keyboard.menu.isHidden, "the menu stays open")
    }

    /// iOS frees the keyboards it kept behind apps, now and then with a request of theirs still out: one freed while
    /// KLIPY's trending GIFs are on their way leaves nothing behind for the answer to reach.
    @Test func aFreedKeyboardLeavesNothingForItsRequestsToReach() async throws {
        weak var freed: Keyboard?
        weak var clipboard: UIView?
        weak var snippets: UIView?
        weak var gifs: UIView?
        do {
            let keyboard = try Keyboard()
            keyboard.allowsFullAccess = true
            keyboard.bar.onTool(.snippets)
            snippets = Keyboard.find(SnippetsPanel.self, in: keyboard.view)
            keyboard.bar.onTool(.clipboard)
            clipboard = Keyboard.find(ClipboardPanel.self, in: keyboard.view)
            keyboard.bar.onTool(.gif)
            gifs = Keyboard.find(GifPanel.self, in: keyboard.view)
            try #require(gifs != nil, "the GIF panel needs the KLIPY key")
            try #require(clipboard != nil && snippets != nil)
            freed = keyboard
        }
        for _ in 0..<600 where freed != nil || clipboard != nil || snippets != nil || gifs != nil { await Frame.next() }
        #expect(
            freed == nil && clipboard == nil && snippets == nil && gifs == nil, "a freed keyboard's panels go with it")
    }
}

/// The display's next frame, as a `CADisplayLink` sees it.
@MainActor
private final class Frame: NSObject {
    private var drawn: CheckedContinuation<Void, Never>?

    static func next() async {
        let frame = Frame()
        await withCheckedContinuation { frame.drawn = $0 }
    }

    private override init() {
        super.init()
        CADisplayLink(target: self, selector: #selector(drew)).add(to: .main, forMode: .common)
    }

    @objc private func drew(_ link: CADisplayLink) {
        link.invalidate()
        drawn?.resume()
        drawn = nil
    }
}

/// The keyboard, loaded and shown over a `Field`, with Full Access as the test sets it.
@MainActor
private final class Keyboard: FullKeyboardViewController {
    let field: Field
    var allowsFullAccess = false

    override var textDocumentProxy: any UITextDocumentProxy { field }
    override var hasFullAccess: Bool { allowsFullAccess }

    init(_ text: String = "", fullAccess: Bool = false, fieldID: UUID = UUID()) throws {
        field = Field(text)
        field.documentIdentifier = fieldID
        allowsFullAccess = fullAccess
        super.init(nibName: nil, bundle: nil)
        loadViewIfNeeded()
        view.frame = CGRect(x: 0, y: 0, width: 402, height: 340)
        beginAppearanceTransition(true, animated: false)
        endAppearanceTransition()
        textDidChange(nil)
        view.layoutIfNeeded()
        _ = try #require(Self.find(KeyboardView.self, in: view), "the keys are drawn")
    }

    required init?(coder: NSCoder) { fatalError() }

    var keys: KeyboardView { Self.find(KeyboardView.self, in: view)! }
    var menu: MenuView { Self.find(MenuView.self, in: view)! }
    var panel: PanelView { Self.find(PanelView.self, in: view)! }
    var bar: SuggestionBar { Self.find(SuggestionBar.self, in: view)! }
    var panelInKeysPlace: Bool { keys.isHidden && menu.isHidden && !panel.isHidden && panel.inKeysPlace }
    var tiles: [LookTile] { Self.all(LookTile.self, in: menu) }

    static func all<View: UIView>(_ type: View.Type, in view: UIView) -> [View] {
        view.subviews.flatMap { subview in (subview as? View).map { [$0] } ?? all(type, in: subview) }
    }

    static func find<View: UIView>(_ type: View.Type, in view: UIView) -> View? {
        for subview in view.subviews {
            if let found = subview as? View ?? find(type, in: subview) { return found }
        }
        return nil
    }
}

/// An app's text field as the keyboard's proxy reaches it: the text around the caret, a selection, and edits there.
@MainActor
private final class Field: NSObject, UITextDocumentProxy {
    private(set) var text: String
    private var caret: Int
    private var selected = 0

    init(_ text: String) {
        self.text = text
        caret = text.count
    }

    func select(_ word: String) {
        caret = text.distance(from: text.startIndex, to: text.range(of: word)!.lowerBound)
        selected = word.count
    }

    var documentContextBeforeInput: String? { String(text.prefix(caret)) }
    var documentContextAfterInput: String? { String(text.dropFirst(caret + selected)) }
    var selectedText: String? { selected == 0 ? nil : String(text.dropFirst(caret).prefix(selected)) }
    var documentInputMode: UITextInputMode? { nil }
    var documentIdentifier = UUID()
    var textContentType: UITextContentType!
    var isSecureTextEntry = false
    var hasText: Bool { !text.isEmpty }

    func insertText(_ inserted: String) {
        removeSelection()
        text.insert(contentsOf: inserted, at: text.index(text.startIndex, offsetBy: caret))
        caret += inserted.count
    }

    func deleteBackward() {
        if selected > 0 { return removeSelection() }
        guard caret > 0 else { return }
        text.remove(at: text.index(text.startIndex, offsetBy: caret - 1))
        caret -= 1
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        caret = min(max(caret + selected + offset, 0), text.count)
        selected = 0
    }

    func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
    func unmarkText() {}

    private func removeSelection() {
        let start = text.index(text.startIndex, offsetBy: caret)
        text.removeSubrange(start..<text.index(start, offsetBy: selected))
        selected = 0
    }
}
