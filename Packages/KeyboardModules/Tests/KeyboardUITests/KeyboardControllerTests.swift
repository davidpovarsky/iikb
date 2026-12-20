import Testing
import UIKit
import UniformTypeIdentifiers

@testable import FullKeyboard
@testable import KeyboardCore
@testable import KeyboardUI

/// The whole keyboard in this process, as iOS shows it in an app but over a field of the test's own (`Field`): the
/// menu, the panels and the emoji keyboard taking the keys' place and giving it back, and the menu's edits.
@MainActor
struct KeyboardControllerTests {
    @Test func cloudResetReplacesVisibleLabelsAndPreservesThePasteOffer() throws {
        let bar = SuggestionBar(frame: CGRect(x: 0, y: 0, width: 390, height: 42))
        let remote = Suggestion("המסמך", .candidate)
        let local = Suggestion("הודעה", .candidate)
        bar.update([remote], emoji: [], enabled: true, theme: .lightCurrent)
        let slot = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.suggestion.0" })
        #expect(slot.accessibilityLabel == remote.text)
        var engine = TypingEngine()
        engine.suggestions = [local]
        engine.defersSuggestions = true
        engine.suggestionsChanged()
        FullKeyboardViewController.resetSuggestionBar(bar, for: engine, theme: .lightCurrent)
        #expect(slot.accessibilityLabel == local.text)
        var picks: [Suggestion] = []
        bar.onSelect = { picks.append($0) }
        #expect(slot.accessibilityActivate())
        #expect(picks == [local])

        bar.update(paste: Copied(text: "fixture"), theme: .lightCurrent)
        let paste = try #require(bar.subviews.first { $0.accessibilityIdentifier == "iikb.paste" })
        #expect(!paste.isHidden)
        engine.suggestions = []
        FullKeyboardViewController.resetSuggestionBar(bar, for: engine, theme: .lightCurrent)
        #expect(!paste.isHidden)
        #expect(slot.accessibilityLabel == nil)
        #expect(!slot.accessibilityActivate())
        #expect(picks == [local])
    }

    /// Exercise the actual controller, bar and input proxy in a dedicated simulator.
    @Test func clipboardOfferRecoversTextInsertionAndShowsAnActualImage() async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        let text = "שלום  @SentinelX @SentinelX\nEnglish\t🙂 "
        let metadata = Data([1, 2, 3])
        board.setItems([[UTType.utf8PlainText.identifier: text, "com.example.metadata": metadata]])
        let keyboard = try Keyboard(pasteboard: board)
        keyboard.allowsFullAccess = true
        keyboard.textDidChange(nil)
        let original = board.changeCount
        let offer = try #require(
            Keyboard.all(UIControl.self, in: keyboard.bar).first {
                $0.accessibilityIdentifier == "iikb.paste"
            })
        #expect(!offer.isHidden)
        offer.sendActions(for: .touchUpInside)
        #expect(keyboard.field.text == text)
        #expect(board.changeCount == original)
        #expect(board.data(forPasteboardType: "com.example.metadata") == metadata)

        let png = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 200)).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
        }
        board.setData(png, forPasteboardType: UTType.png.identifier)
        let imageKeyboard = try Keyboard(pasteboard: board)
        imageKeyboard.allowsFullAccess = true
        imageKeyboard.textDidChange(nil)
        let imageOffer = try #require(
            Keyboard.all(UIControl.self, in: imageKeyboard.bar).first {
                $0.accessibilityIdentifier == "iikb.paste"
            })
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        var image: UIImageView?
        while ContinuousClock.now < deadline {
            image = Keyboard.all(UIImageView.self, in: imageOffer).first {
                $0.accessibilityIdentifier == "niv.paste.thumbnail" && $0.image != nil
            }
            if image != nil { break }
            await Task.yield()
        }
        let shown = try #require(image)
        #expect(!shown.isHidden)
        imageKeyboard.view.layoutIfNeeded()
        imageOffer.layoutIfNeeded()
        #expect(Keyboard.all(UILabel.self, in: imageOffer).allSatisfy { $0.isHidden })
        #expect(abs(shown.frame.midX - imageOffer.bounds.midX) < 0.5)
        #expect(abs(shown.frame.midY - imageOffer.bounds.midY) < 0.5)
        #expect(max(shown.image?.size.width ?? 0, shown.image?.size.height ?? 0) == 96)
        #expect(imageKeyboard.field.text.isEmpty, "previewing must not insert or change the text field")
        #expect(board.data(forPasteboardType: UTType.png.identifier) == png)

        let provider = try #require(imageKeyboard.bar.onPasteDrag().first?.itemProvider)
        #expect(provider.hasItemConformingToTypeIdentifier(UTType.image.identifier))
        #expect(provider.hasItemConformingToTypeIdentifier(UTType.png.identifier))
        // The recipient can finish the explicit drag even if the clipboard changes afterwards.
        board.string = "new clipboard generation"
        #expect(
            imageKeyboard.bar.onPasteDrag().isEmpty,
            "a new drag must never export the previous clipboard generation")
        for type in [UTType.image.identifier, UTType.png.identifier] {
            let bytes: Data = try await withCheckedThrowingContinuation { done in
                _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
                    if let data {
                        done.resume(returning: data)
                    } else {
                        done.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    }
                }
            }
            #expect(bytes == png)
        }
    }

    @Test func richClipboardOffersPreserveAllRepresentationsInsteadOfPastingFallbackText() async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        let text = "שלום formatted text"
        let html = Data("<b>שלום</b> <i>formatted text</i>".utf8)
        let custom = Data([1, 2, 3])
        board.setItems([
            [
                UTType.utf8PlainText.identifier: text,
                UTType.html.identifier: html,
                "com.example.mention": custom,
            ]
        ])
        let keyboard = try Keyboard(pasteboard: board)
        keyboard.allowsFullAccess = true
        keyboard.textDidChange(nil)
        let generation = board.changeCount
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while keyboard.bar.onPasteDrag().isEmpty && ContinuousClock.now < deadline { await Frame.next() }
        let offer = try #require(
            Keyboard.all(UIControl.self, in: keyboard.bar).first { $0.accessibilityIdentifier == "iikb.paste" })
        #expect(!offer.isHidden)
        #expect(offer.accessibilityLabel?.contains("Paste as Text") != true)
        offer.sendActions(for: .touchUpInside)
        #expect(keyboard.field.text.isEmpty)
        #expect(keyboard.notice?.contains("original format") == true)
        #expect(board.changeCount == generation)
        #expect(board.string == text)
        #expect(board.data(forPasteboardType: UTType.html.identifier) == html)
        #expect(board.data(forPasteboardType: "com.example.mention") == custom)

        let provider = try #require(keyboard.bar.onPasteDrag().first?.itemProvider)
        board.string = "a later copy must not change the drag already handed to the recipient"
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        for (type, expected) in [(UTType.html.identifier, html), ("com.example.mention", custom)] {
            let bytes: Data = try await withCheckedThrowingContinuation { done in
                _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
                    if let data {
                        done.resume(returning: data)
                    } else {
                        done.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    }
                }
            }
            #expect(bytes == expected)
        }
    }

    @Test func formattedOfferIsVisibleBeforeDragPreparationCompletes() throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        let html = Data("<b>שלום</b>".utf8)
        board.setItems([[UTType.utf8PlainText.identifier: "שלום", UTType.html.identifier: html]])
        let change = board.changeCount
        let keyboard = try Keyboard(pasteboard: board)
        keyboard.allowsFullAccess = true
        keyboard.textDidChange(nil)
        keyboard.view.layoutIfNeeded()
        let request = try #require(keyboard.pasteProviders.pending)
        let offer = try #require(
            Keyboard.all(UIControl.self, in: keyboard.bar).first { $0.accessibilityIdentifier == "iikb.paste" })
        #expect(!offer.isHidden)
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        let input = try #require(keyboard.view as? KeyboardInputView)
        input.onTouchInside?(offer.convert(CGPoint(x: offer.bounds.midX, y: offer.bounds.midY), to: input))
        #expect(keyboard.pasteProviders.pending == request)
        offer.sendActions(for: .touchUpInside)
        #expect(keyboard.notice?.contains("original format") == true)
        #expect(keyboard.field.text.isEmpty)
        #expect(board.changeCount == change)
        #expect(board.data(forPasteboardType: UTType.html.identifier) == html)

        keyboard.allowsFullAccess = false
        keyboard.textDidChange(nil)
        #expect(offer.isHidden)
        #expect(keyboard.pasteProviders.pending == nil)
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        keyboard.allowsFullAccess = true
        keyboard.textDidChange(nil)
        let renewed = try #require(keyboard.pasteProviders.pending)
        #expect(renewed != request)
        #expect(board.changeCount == change)
    }

    @Test func emptyPasteProvidersAllowOneNewRequestAndRejectStaleCompletions() throws {
        var providers = PasteOfferProviders()
        let initial = providers.begin()
        let first = try #require(initial)
        let overlapping = providers.begin()
        #expect(overlapping == nil)
        let empty = providers.finish(first, with: [])
        #expect(empty)
        let retry = providers.begin()
        let second = try #require(retry)
        #expect(second != first)
        let original = NSItemProvider(item: Data("<b>שלום</b>".utf8) as NSData, typeIdentifier: UTType.html.identifier)
        let stale = providers.finish(first, with: [original])
        #expect(!stale)
        #expect(providers.items.isEmpty)
        #expect(providers.pending == second)
        let accepted = providers.finish(second, with: [original])
        #expect(accepted)
        #expect(providers.items.first === original)
        let redundant = providers.begin()
        #expect(redundant == nil)
    }

    @Test func ordinaryClipboardOfferStaysHiddenWhileTheHostContainsText() throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        board.string = "ordinary copied text"
        let keyboard = try Keyboard("before", pasteboard: board)
        keyboard.allowsFullAccess = true
        keyboard.textDidChange(nil)
        let offer = try #require(
            Keyboard.all(UIControl.self, in: keyboard.bar).first { $0.accessibilityIdentifier == "iikb.paste" })
        #expect(offer.isHidden)
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        #expect(keyboard.field.text == "before")
        #expect(board.string == "ordinary copied text")
    }

    @Test(arguments: [false, true])
    func explicitlyCopiedMediaStaysDraggableWithoutCapturingTransientClipboard(_ isImage: Bool) async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        let bytes: Data
        let type: UTType
        if isImage {
            bytes = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).pngData { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            }
            type = .png
        } else {
            bytes = Data("%PDF-1.7\nNiv explicit copy\n%%EOF".utf8)
            type = .pdf
        }
        board.setItems([[type.identifier: bytes, "org.nspasteboard.TransientType": Data([1])]])
        let keyboard = try Keyboard("before", pasteboard: board)
        keyboard.allowsFullAccess = true
        keyboard.textDidChange(nil)
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        let media = try #require(Keyboard.find(MediaPanel.self, in: keyboard.view))
        let selected = Copied(text: isImage ? nil : "מסמך.pdf", kind: isImage ? .image : .file)
        let thumbnail = isImage ? UIImage(data: bytes) : nil
        let provider = MediaDragPayload.copied(bytes, type: type.identifier, name: isImage ? nil : "מסמך.pdf")
        let generation = board.changeCount
        media.onCopied(generation, selected, thumbnail, provider)
        let offer = try #require(
            Keyboard.all(UIControl.self, in: keyboard.bar).first { $0.accessibilityIdentifier == "iikb.paste" })
        #expect(!offer.isHidden)
        let exported = try #require(keyboard.bar.onPasteDrag().first?.itemProvider)
        offer.sendActions(for: .touchUpInside)
        #expect(keyboard.field.text == "before")
        #expect(board.changeCount == generation)

        board.string = "new copy"
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        media.onCopied(generation, selected, thumbnail, provider)
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        let received: Data = try await withCheckedThrowingContinuation { done in
            _ = exported.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
                if let data {
                    done.resume(returning: data)
                } else {
                    done.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
        #expect(received == bytes)

        board.setItems([[type.identifier: bytes, "org.nspasteboard.TransientType": Data([1])]])
        let deniedGeneration = board.changeCount
        keyboard.allowsFullAccess = false
        keyboard.textDidChange(nil)
        media.onCopied(deniedGeneration, selected, thumbnail, provider)
        #expect(offer.isHidden)
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        #expect(board.changeCount == deniedGeneration)
        #expect(keyboard.field.text == "before")
        keyboard.allowsFullAccess = true
        keyboard.textDidChange(nil)
        keyboard.field.textContentType = .password
        keyboard.textDidChange(nil)
        media.onCopied(board.changeCount, selected, thumbnail, provider)
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        keyboard.field.textContentType = nil
        keyboard.textDidChange(nil)
        keyboard.beginAppearanceTransition(false, animated: false)
        keyboard.endAppearanceTransition()
        media.onCopied(board.changeCount, selected, thumbnail, provider)
        #expect(keyboard.bar.onPasteDrag().isEmpty)
        #expect(keyboard.field.text == "before")
    }

    @Test func privateAndHiddenFieldsCannotPasteFromLateActions() throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        board.string = "טקסט מהלוח"
        let keyboard = try Keyboard("before", pasteboard: board)
        keyboard.allowsFullAccess = true
        keyboard.textDidChange(nil)

        keyboard.field.textContentType = .password
        keyboard.textDidChange(nil)
        let beforePrivateAction = keyboard.proxyReads
        keyboard.bar.onEdit(.paste)
        #expect(keyboard.field.text == "before")
        #expect(keyboard.proxyReads == beforePrivateAction)

        keyboard.field.textContentType = nil
        keyboard.textDidChange(nil)
        keyboard.beginAppearanceTransition(false, animated: false)
        keyboard.endAppearanceTransition()
        let beforeHiddenAction = keyboard.proxyReads
        keyboard.bar.onEdit(.paste)
        #expect(keyboard.field.text == "before")
        #expect(keyboard.proxyReads == beforeHiddenAction)
    }

    @Test func mediaButtonsOpenDirectlySwitchAndRestoreTheOriginalField() throws {
        let keyboard = try Keyboard("שלום עולם")
        let media = try #require(Keyboard.find(MediaPanel.self, in: keyboard.view))
        let photo = try #require(
            keyboard.bar.subviews.first { $0.accessibilityIdentifier == "niv.media.photos" } as? UIButton)
        let file = try #require(
            keyboard.bar.subviews.first { $0.accessibilityIdentifier == "niv.media.files" } as? UIButton)
        keyboard.view.layoutIfNeeded()
        #expect(!photo.isHidden && !file.isHidden)
        #expect(photo.menu == nil && file.menu == nil)
        photo.sendActions(for: .touchUpInside)
        keyboard.view.layoutIfNeeded()
        #expect(media.mode == .photos && !media.isHidden)
        #expect(keyboard.keys.isHidden && keyboard.menu.isHidden && keyboard.panel.isHidden)
        #expect(photo.accessibilityTraits.contains(.selected))
        file.sendActions(for: .touchUpInside)
        keyboard.view.layoutIfNeeded()
        #expect(media.mode == .files && keyboard.keys.isHidden && !media.isHidden)
        #expect(!photo.accessibilityTraits.contains(.selected) && file.accessibilityTraits.contains(.selected))
        file.sendActions(for: .touchUpInside)
        keyboard.view.layoutIfNeeded()
        #expect(media.mode == nil && media.isHidden && !keyboard.keys.isHidden)
        #expect(keyboard.field.text == "שלום עולם")
    }

    @Test func changingFieldOrOpeningOriginalPanelClosesMedia() throws {
        let keyboard = try Keyboard("hello")
        let media = try #require(Keyboard.find(MediaPanel.self, in: keyboard.view))
        keyboard.bar.onMedia(.files)
        #expect(media.mode == .files)
        keyboard.field.documentIdentifier = UUID()
        keyboard.textDidChange(nil)
        #expect(media.isHidden && media.mode == nil && !keyboard.keys.isHidden)
        keyboard.bar.onMedia(.photos)
        keyboard.bar.onTool(.clipboard)
        #expect(media.isHidden && keyboard.panelInKeysPlace)
        #expect(keyboard.field.text == "hello")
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

    @Test func anActionInTheBarOpensItsPanel() throws {
        let keyboard = try Keyboard()
        keyboard.bar.onTool(.clipboard)
        #expect(keyboard.panelInKeysPlace)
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
        weak var gifs: UIView?
        do {
            let keyboard = try Keyboard()
            keyboard.allowsFullAccess = true
            keyboard.bar.onTool(.clipboard)
            clipboard = Keyboard.find(ClipboardPanel.self, in: keyboard.view)
            keyboard.bar.onTool(.gif)
            gifs = try #require(Keyboard.find(GifPanel.self, in: keyboard.view), "the GIF panel needs the KLIPY key")
            freed = keyboard
        }
        #expect(clipboard != nil)
        for _ in 0..<600 where freed != nil || clipboard != nil || gifs != nil { await Frame.next() }
        #expect(freed == nil && clipboard == nil && gifs == nil, "a freed keyboard's panels go with it")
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
    private let testPasteboard: UIPasteboard
    override var clipboardBoard: UIPasteboard { testPasteboard }
    var allowsFullAccess = false

    private(set) var proxyReads = 0
    override var textDocumentProxy: any UITextDocumentProxy {
        proxyReads += 1
        return field
    }
    override var hasFullAccess: Bool { allowsFullAccess }

    init(_ text: String = "", pasteboard: UIPasteboard = .withUniqueName()) throws {
        testPasteboard = pasteboard
        field = Field(text)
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
