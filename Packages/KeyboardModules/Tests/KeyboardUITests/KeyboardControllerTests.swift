import Testing
import UIKit
import UniformTypeIdentifiers

@testable import FullKeyboard
@testable import KeyboardCore
@testable import KeyboardStore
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
        imageKeyboard.staysWithItsHost()
        imageKeyboard.allowsFullAccess = true
        imageKeyboard.textDidChange(nil)
        let imageOffer = try #require(
            Keyboard.all(UIControl.self, in: imageKeyboard.bar).first {
                $0.accessibilityIdentifier == "iikb.paste"
            })
        // The suite shares the main thread, which other tests' keyboards hold for seconds at a time.
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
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

    @Test func aRichOfferTypesItsTextWithATapAndDragsEveryRepresentation() async throws {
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
        // The suite shares the main thread, which other tests' keyboards hold for seconds at a time.
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while keyboard.bar.onPasteDrag().isEmpty && ContinuousClock.now < deadline { await Frame.next() }
        let offer = try #require(
            Keyboard.all(UIControl.self, in: keyboard.bar).first { $0.accessibilityIdentifier == "iikb.paste" })
        #expect(!offer.isHidden)
        #expect(offer.accessibilityLabel?.contains("Paste as Text · Drag Keeps Formatting") == true)
        let provider = try #require(keyboard.bar.onPasteDrag().first?.itemProvider)
        offer.sendActions(for: .touchUpInside)
        #expect(keyboard.field.text == text)
        #expect(keyboard.notice == nil)
        #expect(board.changeCount == generation)
        #expect(board.string == text)
        #expect(board.data(forPasteboardType: UTType.html.identifier) == html)
        #expect(board.data(forPasteboardType: "com.example.mention") == custom)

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

    /// Browsers copy ordinary words with their page's fonts around them, and those must paste with a tap.
    @Test(arguments: [false, true])
    func markupWithoutFormattingPastesWithATap(_ tapsWhileItIsRead: Bool) async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        let text = "שלום  ordinary\nEnglish "
        let html = Data(
            "<meta charset='utf-8'><span style='font-family:Arial;font-weight:400'>שלום ordinary<br>English</span>".utf8
        )
        board.setItems([[UTType.utf8PlainText.identifier: text, UTType.html.identifier: html]])
        let change = board.changeCount
        let keyboard = try Keyboard(fullAccess: true, pasteboard: board)
        keyboard.staysWithItsHost()
        let offer = try #require(
            Keyboard.all(UIControl.self, in: keyboard.bar).first { $0.accessibilityIdentifier == "iikb.paste" })
        #expect(!offer.isHidden)
        try #require(keyboard.pasteProviders.pending != nil)
        if tapsWhileItIsRead { offer.sendActions(for: .touchUpInside) }
        #expect(keyboard.field.text == (tapsWhileItIsRead ? text : ""))
        // The suite shares the main thread, which other tests' keyboards hold for seconds at a time.
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while keyboard.pasteProviders.pending != nil && ContinuousClock.now < deadline { await Frame.next() }
        if !tapsWhileItIsRead {
            #expect(!offer.isHidden)
            #expect(offer.accessibilityLabel?.contains("Drag") == false)
            #expect(keyboard.bar.onPasteDrag().isEmpty)
            offer.sendActions(for: .touchUpInside)
        }
        #expect(keyboard.field.text == text)
        #expect(keyboard.notice == nil)
        #expect(board.changeCount == change)
        #expect(board.data(forPasteboardType: UTType.html.identifier) == html)
    }

    @Test func aTapBeforeTheMarkupIsReadPastesOnce() async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        for html in ["<p>שלום</p>", "<b>שלום</b>"] {
            board.setItems([[UTType.utf8PlainText.identifier: "שלום", UTType.html.identifier: Data(html.utf8)]])
            let keyboard = try Keyboard(fullAccess: true, pasteboard: board)
            keyboard.staysWithItsHost()
            let offer = try #require(
                Keyboard.all(UIControl.self, in: keyboard.bar).first { $0.accessibilityIdentifier == "iikb.paste" })
            try #require(keyboard.pasteProviders.pending != nil)
            offer.sendActions(for: .touchUpInside)
            #expect(keyboard.field.text == "שלום")
            for _ in 0..<30 { await Frame.next() }
            #expect(keyboard.field.text == "שלום")
        }
    }

    /// iOS makes the other forms of copied HTML when they're read, and every read of the clipboard waits for that.
    @Test func theWordsAreReadBeforeTheFormsADragNeeds() async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        board.setItems([
            [UTType.utf8PlainText.identifier: "שלום", UTType.html.identifier: Data("<b>שלום</b>".utf8)]
        ])
        let keyboard = try Keyboard(fullAccess: true, pasteboard: board)
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while keyboard.offeredText == nil && ContinuousClock.now < deadline {
            try #require(keyboard.pasteProviders.pending != nil, "the drag was ready before the words")
            await Frame.next()
        }
        #expect(keyboard.offeredText?.text == "שלום")
        board.string = "later"
        keyboard.textDidChange(nil)
        #expect(keyboard.offeredText?.text != "שלום", "a new copy never pastes the old one's words")
    }

    @Test func anOfferWhoseWordsAreStillReadSaysOnlyPaste() async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        board.setItems([
            [UTType.utf8PlainText.identifier: "שלום", UTType.html.identifier: Data("<b>שלום</b>".utf8)]
        ])
        let keyboard = try Keyboard(fullAccess: true, pasteboard: board)
        keyboard.staysWithItsHost()
        let offer = try #require(keyboard.offer)
        #expect(!offer.isHidden)
        #expect(offer.accessibilityLabel == "Paste")
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while offer.accessibilityLabel == "Paste" && ContinuousClock.now < deadline { await Frame.next() }
        #expect(offer.accessibilityLabel == "Paste as Text · Drag Keeps Formatting שלום")
    }

    @Test func wordsThatCameBackEmptyAreReadAgainAtTheNextEvent() async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        board.setItems([[UTType.utf8PlainText.identifier: "", UTType.html.identifier: Data("<b>שלום</b>".utf8)]])
        let change = board.changeCount
        let keyboard = try Keyboard(fullAccess: true, pasteboard: board)
        keyboard.staysWithItsHost()
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while keyboard.unreadWordsChange == nil && ContinuousClock.now < deadline { await Frame.next() }
        try #require(keyboard.unreadWordsChange == change)
        #expect(keyboard.offer?.accessibilityLabel == "Paste", "no name stands in for the words")
        keyboard.textDidChange(nil)
        #expect(keyboard.unreadWordsChange == nil, "the words are being read again")
        while keyboard.unreadWordsChange == nil && ContinuousClock.now < deadline { await Frame.next() }
        #expect(keyboard.unreadWordsChange == change)
    }

    @Test func missingWordsWaitWhileTheFieldHasText() async throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        board.setItems([[UTType.utf8PlainText.identifier: "", UTType.html.identifier: Data("<b>שלום</b>".utf8)]])
        let change = board.changeCount
        let keyboard = try Keyboard("a", fullAccess: true, pasteboard: board)
        keyboard.staysWithItsHost()
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while keyboard.unreadWordsChange == nil && ContinuousClock.now < deadline { await Frame.next() }
        try #require(keyboard.unreadWordsChange == change)
        keyboard.field.insertText("b")
        keyboard.textDidChange(nil)
        #expect(keyboard.unreadWordsChange == change, "no clipboard read for each edit behind a hidden offer")
        keyboard.field.deleteBackward()
        keyboard.field.deleteBackward()
        keyboard.textDidChange(nil)
        #expect(keyboard.unreadWordsChange == nil, "the offer needs its words now")
    }

    @Test(arguments: [false, true])
    func aUsedCopyIsNotOfferedWhenTheKeyboardComesBack(_ typesInstead: Bool) throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        board.string = "copied"
        let unused = try Keyboard(fullAccess: true, pasteboard: board)
        try #require(unused.offer?.isHidden == false)
        unused.leaves()

        let keyboard = try Keyboard(fullAccess: true, pasteboard: board)
        #expect(keyboard.offer?.isHidden == false, "a copy nobody used is still offered")
        if typesInstead {
            keyboard.keys.onEvent(.type(Key(.character("a")), Tap(x: 0, y: 0, key: "a")))
        } else {
            keyboard.offer?.sendActions(for: .touchUpInside)
        }
        try #require(!keyboard.field.text.isEmpty)
        keyboard.leaves()

        let next = try Keyboard(fullAccess: true, pasteboard: board)
        #expect(next.offer?.isHidden == true)
        board.string = "copied"
        next.textDidChange(nil)
        #expect(next.offer?.isHidden == false, "the same words copied again are a new copy")
    }

    @Test func theMenusPasteUsesTheCopyThatArrivedWhileItWasOpen() throws {
        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        board.string = "first"
        let keyboard = try Keyboard(fullAccess: true, pasteboard: board)
        try #require(keyboard.offer?.isHidden == false)
        keyboard.bar.onMore()
        board.string = "second"
        keyboard.bar.onEdit(.paste)
        try #require(keyboard.field.text == "second")
        keyboard.leaves()

        let next = try Keyboard(fullAccess: true, pasteboard: board)
        #expect(next.offer?.isHidden == true)
        next.bar.onMore()
        next.bar.onEdit(.paste)
        #expect(next.field.text == "second")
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

    @Test func switchingTheHebrewModeEmptiesTheBarAndKeepsTheFormattedOffer() throws {
        let previous = SettingsStore.load()
        defer { SettingsStore.save(previous) }
        var settings = KeyboardSettings.initial
        settings.languages = [.hebrew]
        settings.hebrewPredictionMode = .modern
        SettingsStore.save(settings)

        let board = UIPasteboard.withUniqueName()
        defer { board.items = [] }
        let html = Data("<b>שלום</b>".utf8)
        board.setItems([[UTType.utf8PlainText.identifier: "שלום", UTType.html.identifier: html]])
        let typed = try Keyboard("אמר ", fullAccess: true, pasteboard: board)
        let shown = { (keyboard: Keyboard) in
            Keyboard.all(UIControl.self, in: keyboard.bar)
                .filter { $0.accessibilityIdentifier?.hasPrefix("iikb.suggestion.") == true }
                .compactMap(\.accessibilityLabel)
        }
        typed.bar.update([Suggestion("מחשבון", .candidate)], emoji: [], enabled: true, theme: .lightCurrent)
        try #require(shown(typed) == ["מחשבון"])
        typed.bar.onPrediction(.sacred)
        #expect(shown(typed).isEmpty, "a word of the old mode is not offered while the new one ranks")

        let empty = try Keyboard(fullAccess: true, pasteboard: board)
        let offer = try #require(
            Keyboard.all(UIControl.self, in: empty.bar).first { $0.accessibilityIdentifier == "iikb.paste" })
        try #require(!offer.isHidden)
        empty.bar.onPrediction(.modern)
        #expect(!offer.isHidden, "the offer does not wait for the new mode's words")
        #expect(shown(empty).isEmpty)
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
    private let testPasteboard: UIPasteboard
    override var clipboardBoard: UIPasteboard { testPasteboard }
    var allowsFullAccess = false

    private(set) var proxyReads = 0
    override var textDocumentProxy: any UITextDocumentProxy {
        proxyReads += 1
        return field
    }
    override var hasFullAccess: Bool { allowsFullAccess }

    init(
        _ text: String = "", fullAccess: Bool = false, fieldID: UUID = UUID(),
        pasteboard: UIPasteboard = .withUniqueName()
    ) throws {
        testPasteboard = pasteboard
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

    /// Another test says its host left, which every keyboard in the process hears, and leaving drops a waiting tap.
    func staysWithItsHost() {
        for name in [Notification.Name.NSExtensionHostDidEnterBackground, .NSExtensionHostDidBecomeActive] {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
        }
    }

    func leaves() {
        beginAppearanceTransition(false, animated: false)
        endAppearanceTransition()
    }

    var offer: UIControl? {
        Self.all(UIControl.self, in: bar).first { $0.accessibilityIdentifier == "iikb.paste" }
    }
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
