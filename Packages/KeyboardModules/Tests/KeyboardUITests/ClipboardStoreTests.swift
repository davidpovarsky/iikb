import CryptoKit
import Foundation
import KeyboardCore
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import KeyboardStore
@testable import KeyboardUI

@MainActor
struct ClipboardStoreTests {
    let pasteboard = UIPasteboard.withUniqueName()
    let folder = URL.temporaryDirectory.appending(path: "App Group \(UUID().uuidString)/clipboard")

    @Test func pasteOffersRespectOriginalRepresentations() {
        pasteboard.string = "שלום @SentinelX"
        #expect(ClipboardStore.pasteOffer(pasteboard)?.kind == .text)
        pasteboard.setItems([
            [
                UTType.utf8PlainText.identifier: "@SentinelX",
                UTType.rtf.identifier: Data("{\\rtf1\\b @SentinelX}".utf8),
                "com.example.metadata": Data([1, 2, 3]),
            ]
        ])
        #expect(ClipboardStore.pasteOffer(pasteboard)?.kind == .formattedText)
        pasteboard.setItems([[UTType.fileURL.identifier: URL(fileURLWithPath: "/tmp/example.pdf")]])
        #expect(ClipboardStore.pasteOffer(pasteboard)?.kind == .file)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }
        pasteboard.image = image
        #expect(ClipboardStore.pasteOffer(pasteboard)?.kind == .image)
        pasteboard.setItems([[UTType.utf8PlainText.identifier: "secret", "org.nspasteboard.ConcealedType": Data()]])
        #expect(ClipboardStore.pasteOffer(pasteboard) == nil)
    }

    @Test func plainTextWithMetadataOffersTheTextWithoutChangingBoard() async throws {
        let store = ClipboardStore(folder: folder)
        let text = "שלום  @SentinelX @SentinelX\nEnglish\t🙂 "
        pasteboard.setItems([
            [
                UTType.utf8PlainText.identifier: text,
                UTType.json.identifier: Data("{}".utf8),
                "com.example.metadata": Data([1, 2, 3]),
            ]
        ])
        let change = pasteboard.changeCount
        let (offer, image) = await preview(store, change: change)
        #expect(offer?.kind == .text)
        #expect(offer?.text == text)
        #expect(image == nil)
        let row = PasteOffer(frame: .zero)
        row.configure(try #require(offer), theme: .lightCurrent)
        #expect(row.accessibilityLabel?.contains("שלום  @SentinelX") == true)
        #expect(ClipboardStore.textForPaste(pasteboard) == text)
        #expect(pasteboard.changeCount == change)
        #expect(pasteboard.data(forPasteboardType: "com.example.metadata") == Data([1, 2, 3]))
    }

    /// What an app adds to ordinary words is no formatting; the words' own weight, links and images are.
    @Test(arguments: [
        (
            UTType.html, "<meta charset='utf-8'><span dir='rtl' style='color:#222;font-weight:400'>שלום English</span>",
            true
        ),
        (UTType.html, "<p>שלום <b>English</b></p>", false),
        (UTType.rtf, "{\\rtf1\\ansi{\\fonttbl\\f0 Arial-BoldMT;}\\f0\\b0\\fs34 \\u1513 ? English}", true),
        (UTType.rtf, "{\\rtf1\\ansi \\b English}", false),
    ])
    func markupWithoutFormattingIsPlainText(_ type: UTType, _ markup: String, _ isPlain: Bool) async throws {
        let store = ClipboardStore(folder: folder)
        let data = Data(markup.utf8)
        pasteboard.setItems([
            [UTType.utf8PlainText.identifier: "שלום English", type.identifier: data, "com.example.private": Data([1])]
        ])
        let change = pasteboard.changeCount
        #expect(ClipboardStore.pasteOffer(pasteboard)?.kind == .formattedText, "the types alone can't tell")
        #expect(await readsAsPlainText(store) == isPlain)
        #expect(pasteboard.changeCount == change)
        // The history still holds every byte, and a tap on it types only what is plain.
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        #expect(await store.plainText(content) == (isPlain ? "שלום English" : nil))
        let provider = try #require(await store.itemProviders(content).first)
        #expect(try await providerData(provider, type: type.identifier) == data)
    }

    /// A real writer's output, and the packed kinds Safari and Notes add.
    @Test func attributedTextIsPlainUntilItIsStyledOrHoldsAnImage() async throws {
        let store = ClipboardStore(folder: folder)
        let words = "שלום עולם, ordinary words"
        let font = UIFont.preferredFont(forTextStyle: .body)
        let plain = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: UIColor.label])
        let bold = NSMutableAttributedString(attributedString: plain)
        bold.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 17), range: NSRange(location: 0, length: 4))
        let image = NSMutableAttributedString(attributedString: plain)
        let attachment = NSTextAttachment()
        attachment.image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image {
            $0.fill(.init(x: 0, y: 0, width: 8, height: 8))
        }
        image.append(NSAttributedString(attachment: attachment))
        let kinds: [(NSAttributedString.DocumentType, UTType)] = [(.rtf, .rtf), (.rtfd, .flatRTFD), (.html, .html)]
        for (kind, type) in kinds {
            for (text, isPlain) in [(plain, true), (bold, false)] {
                let data = try text.data(
                    from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: kind])
                pasteboard.setItems([[UTType.utf8PlainText.identifier: words, type.identifier: data]])
                #expect(await readsAsPlainText(store) == isPlain, "\(type.identifier)")
            }
        }
        let packed = try image.data(
            from: NSRange(location: 0, length: image.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        pasteboard.setItems([[UTType.utf8PlainText.identifier: words, UTType.flatRTFD.identifier: packed]])
        #expect(await !readsAsPlainText(store))
        for (markup, isPlain) in [("<p>\(words)</p>", true), ("<h1>\(words)</h1>", false)] {
            // Without all of these UIKit reads no text from the archive.
            let page: [String: Any] = [
                "WebResourceData": Data(markup.utf8), "WebResourceMIMEType": "text/html",
                "WebResourceTextEncodingName": "UTF-8", "WebResourceURL": "https://example.com/",
                "WebResourceFrameName": "",
            ]
            let archive = try PropertyListSerialization.data(
                fromPropertyList: ["WebMainResource": page], format: .binary,
                options: 0)
            pasteboard.setItems([[UTType.utf8PlainText.identifier: words, UTType.webArchive.identifier: archive]])
            #expect(await readsAsPlainText(store) == isPlain)
        }
    }

    @Test func markupThatCantBeReadOrIsPrivateIsNeverPlainText() async {
        let store = ClipboardStore(folder: folder)
        let html = "<p>" + String(repeating: "a", count: ClipboardMarkup.maximumBytes) + "</p>"
        pasteboard.setItems([
            [UTType.utf8PlainText.identifier: "a", UTType.html.identifier: Data(html.utf8)]
        ])
        #expect(await !readsAsPlainText(store))
        pasteboard.setItems([
            [
                UTType.utf8PlainText.identifier: "hunter2", UTType.html.identifier: Data("<p>hunter2</p>".utf8),
                "org.nspasteboard.ConcealedType": Data(),
            ]
        ])
        #expect(await !readsAsPlainText(store))
    }

    private func readsAsPlainText(_ store: ClipboardStore) async -> Bool {
        await withCheckedContinuation { done in
            store.itemProviders(pasteboard, change: pasteboard.changeCount) { _, isPlainText in
                done.resume(returning: isPlainText)
            }
        }
    }

    @Test func imagePreviewWorksEvenWhenHistoryAlreadySawTheCopy() async throws {
        let store = ClipboardStore(folder: folder)
        let png = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 200)).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
        }
        pasteboard.setData(png, forPasteboardType: UTType.png.identifier)
        await keep(store)
        await keep(store)
        let change = pasteboard.changeCount
        let (offer, image) = await preview(store, change: change)
        #expect(offer?.kind == .image)
        #expect(offer?.hasTextFallback == false)
        let thumbnail = try #require(image)
        #expect(max(thumbnail.size.width, thumbnail.size.height) == 96)
        #expect(pasteboard.changeCount == change)
        #expect(ClipboardStore.textForPaste(pasteboard) == nil)
    }

    @Test func oldGenerationAndConcealedContentAreNeverPreviewed() async {
        let store = ClipboardStore(folder: folder)
        pasteboard.string = "old"
        let old = pasteboard.changeCount
        pasteboard.string = "new"
        let (stale, _) = await preview(store, change: old)
        #expect(stale == nil)
        pasteboard.setItems([[UTType.utf8PlainText.identifier: "private", "org.nspasteboard.ConcealedType": Data()]])
        let (concealed, _) = await preview(store, change: pasteboard.changeCount)
        #expect(concealed == nil)
        #expect(ClipboardStore.textForPaste(pasteboard) == nil)
    }

    private func preview(_ store: ClipboardStore, change: Int) async -> (Copied?, UIImage?) {
        await withCheckedContinuation { done in
            store.preview(pasteboard, change: change) { offer, thumbnail in
                done.resume(returning: (offer, thumbnail))
            }
        }
    }

    @Test func keepsWhatYouCopyOnceAndOutlivesTheKeyboard() async {
        let store = ClipboardStore(folder: folder)
        pasteboard.string = "Meet at 7"
        await keep(store)
        await keep(store)
        #expect(store.history.items.map(\.content) == [.text("Meet at 7")], "an unchanged clipboard isn't kept twice")
        #expect(await read(folder).history.items.map(\.content) == [.text("Meet at 7")])
    }

    @Test func nothingIsReadOnTheMainThread() async {
        pasteboard.string = "Meet at 7"
        await keep(ClipboardStore(folder: folder))
        let store = ClipboardStore(folder: folder)
        #expect(!store.loaded, "making a store reads nothing")
        store.catchUp(pasteboard)
        #expect(!store.loaded, "catching up reads the history on the store's queue")
        await store.settled()
        #expect(store.history.items.map(\.content) == [.text("Meet at 7")])
    }

    @Test func twoKeyboardsOpenAtOnceKeepEachOthersCopies() async {
        let messages = ClipboardStore(folder: folder)
        let notes = ClipboardStore(folder: folder)
        pasteboard.string = "copied in Messages"
        await keep(messages)
        pasteboard.string = "copied in Notes"
        await keep(notes)
        messages.setPinned(true, .text("copied in Messages"))
        await messages.settled()
        #expect(
            await read(folder).history.items.map(\.content) == [.text("copied in Messages"), .text("copied in Notes")],
            "the keyboard in Messages read the history before Notes kept a copy, and pinning there kept it")
    }

    @Test func oneCopyIOSCantHandOverNeverHidesTheHistoryBehindTheAllowNotice() async {
        let store = ClipboardStore(folder: folder)
        pasteboard.string = "Meet at 7"
        await keep(store)
        pasteboard.setData(Data("not an image".utf8), forPasteboardType: UTType.tiff.identifier)
        await keep(store)
        await keep(store)
        #expect(!store.refused, "a copy iOS gives nothing for, looked at again, is one copy, not Paste set to Ask")
        pasteboard.setData(Data("still not".utf8), forPasteboardType: UTType.tiff.identifier)
        await keep(store)
        #expect(store.refused, "two different copies in a row given nothing is Paste from Other Apps at Ask")
        pasteboard.string = "Allowed again"
        await keep(store)
        #expect(!store.refused)
        #expect(store.history.items.map(\.content) == [.text("Allowed again"), .text("Meet at 7")])
    }

    @Test func aFirstCopyGivenNothingAsksForPasteWhenThereIsNoHistory() async {
        let store = ClipboardStore(folder: folder)
        pasteboard.setData(Data("not an image".utf8), forPasteboardType: UTType.tiff.identifier)
        await keep(store)
        #expect(store.refused)
    }

    @Test func passwordsAreNeverKept() async {
        let store = ClipboardStore(folder: folder)
        pasteboard.setItems([[UTType.utf8PlainText.identifier: "hunter2", "org.nspasteboard.ConcealedType": "hunter2"]])
        await keep(store)
        #expect(store.history.items.isEmpty)
    }

    @Test func whatTheKeyboardCopiesItselfIsSkipped() async {
        let store = ClipboardStore(folder: folder)
        pasteboard.setData(Data("GIF89a".utf8), forPasteboardType: UTType.gif.identifier)
        store.skip(changeCount: pasteboard.changeCount)
        await keep(store)
        #expect(store.history.items.isEmpty)
    }

    @Test func imagesAreKeptAsFilesThatGoBackOnTheClipboardAndAreDeletedWithTheirItem() async throws {
        let store = ClipboardStore(folder: folder)
        let png = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300)).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        }
        pasteboard.setData(png, forPasteboardType: UTType.png.identifier)
        await keep(store)
        guard case .image(let name) = try #require(store.history.items.first).content else {
            Issue.record("not an image")
            return
        }
        #expect(name.hasSuffix(".png"))
        let thumbnail = try #require(store.thumbnail(name, side: 64))
        #expect(max(thumbnail.size.width, thumbnail.size.height) == 64)

        pasteboard.string = "something else"
        store.copy(image: name, to: pasteboard)
        await store.settled()
        #expect(pasteboard.data(forPasteboardType: UTType.png.identifier) == png)
        await keep(store)
        #expect(store.history.items.count == 1, "putting it back doesn't keep it again")

        store.remove(.image(name))
        #expect(store.history.items.isEmpty, "a deleted row goes at once")
        await store.settled()
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: name).path(percentEncoded: false)))
    }

    @Test func theAppSeesWhatTheKeyboardKeptBeforeTheGroupHeldIt() async throws {
        let own = URL.temporaryDirectory.appending(path: "Application Support \(UUID().uuidString)/clipboard")
        pasteboard.string = "kept before"
        await keep(ClipboardStore(folder: own))
        #expect(
            !ClipboardStore(folder: folder).started, "the app keeps nothing until the keyboard brings its history over")

        let keyboard = await read(folder, backup: own)
        #expect(keyboard.history.items.map(\.content) == [.text("kept before")])
        pasteboard.string = "kept after"
        await keep(keyboard)
        let app = await read(folder)
        #expect(app.started)
        #expect(app.history.items.map(\.content) == [.text("kept after"), .text("kept before")])

        app.remove(.text("kept before"))
        await app.settled()
        keyboard.setPinned(true, .text("kept after"))
        await keyboard.settled()
        #expect(
            await read(own).history.items.map(\.content) == [.text("kept after")],
            "the keyboard's copy follows what the app deleted")
    }

    @Test func whatTheKeyboardKeptJoinsAGroupThatAlreadyHasAHistory() async {
        let own = URL.temporaryDirectory.appending(path: "Application Support \(UUID().uuidString)/clipboard")
        pasteboard.string = "kept before"
        await keep(ClipboardStore(folder: own))
        pasteboard.string = "kept in the group"
        await keep(ClipboardStore(folder: folder))
        FileManager.default.createFile(
            atPath: own.appending(path: "lost.gif").path(percentEncoded: false), contents: Data("GIF89a".utf8))

        let keyboard = await read(folder, backup: own)
        #expect(
            Set(keyboard.history.items.map(\.content)) == [
                .text("kept before"), .text("kept in the group"), .image("lost.gif"),
            ], "an image whose row was lost gets it back")
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "lost.gif").path(percentEncoded: false)))
        keyboard.remove(.text("kept before"))
        await keyboard.settled()
        #expect(
            Set(await read(folder, backup: own).history.items.map(\.content)) == [
                .text("kept in the group"), .image("lost.gif"),
            ], "it joins once, so what you delete stays deleted")
        #expect(
            FileManager.default.fileExists(atPath: own.appending(path: "lost.gif").path(percentEncoded: false)),
            "the keyboard's copy keeps its images")
    }

    @Test func aWipedGroupGetsTheKeyboardsCopyBackImagesIncluded() async throws {
        let own = URL.temporaryDirectory.appending(path: "Application Support \(UUID().uuidString)/clipboard")
        let keyboard = ClipboardStore(folder: folder, backup: own)
        pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forPasteboardType: UTType.png.identifier)
        await keep(keyboard)
        guard case .image(let name) = try #require(keyboard.history.items.first).content else {
            Issue.record("not an image")
            return
        }
        #expect(FileManager.default.fileExists(atPath: own.appending(path: name).path(percentEncoded: false)))

        try FileManager.default.removeItem(at: folder)
        #expect(await read(folder, backup: own).history.items.map(\.content) == [.image(name)])
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: name).path(percentEncoded: false)))
    }

    @Test func largeTextLivesInAFileAndSurvivesTheGroupBeingLost() async throws {
        let own = URL.temporaryDirectory.appending(path: "clipboard-backup-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: own)
            try? FileManager.default.removeItem(at: folder)
        }
        let text = String(repeating: "🙂é\n", count: 300_000) + "find this tail"
        let store = ClipboardStore(folder: folder, backup: own)
        pasteboard.string = text
        await keep(store)
        let item = try #require(store.history.items.first)
        guard case .textFile(let name, let preview) = item.content else {
            Issue.record("large text must be stored separately")
            return
        }
        #expect(preview == String(text.prefix(300)))
        #expect(try Data(contentsOf: folder.appending(path: "history.json")).count < 10_000)
        #expect(try String(contentsOf: folder.appending(path: name), encoding: .utf8) == text)
        #expect(try String(contentsOf: own.appending(path: name), encoding: .utf8) == text)
        #expect(await store.matching("FIND THIS TAIL").map(\.content) == [item.content])
        store.setPinned(true, item.content)
        await store.settled()
        pasteboard.string = text
        await keep(store)
        #expect(store.history.items.count == 1)
        #expect(store.history.items.first?.pinned == true)
        try FileManager.default.removeItem(at: folder)
        let restored = await read(folder, backup: own)
        #expect(restored.history.items.count == 1)
        #expect(restored.history.items.first?.pinned == true)
        #expect(await restored.text(item.content) == text)
        restored.removeUnpinned()
        await restored.settled()
        #expect(restored.history.items.count == 1)
        restored.remove(item.content)
        await restored.settled()
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: name).path))
        #expect(!FileManager.default.fileExists(atPath: own.appending(path: name).path))
    }

    private func keep(_ store: ClipboardStore) async {
        store.catchUp(pasteboard)
        await store.settled()
    }

    @Test func richItemsRoundTripWithEveryOriginalTypeAndByteAfterRecovery() async throws {
        let own = URL.temporaryDirectory.appending(path: "clipboard-rich-backup-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: own)
            try? FileManager.default.removeItem(at: folder)
        }
        let png = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 9)).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 9))
        }
        pasteboard.setItems([
            [
                UTType.utf8PlainText.identifier: "שלום bold",
                UTType.html.identifier: Data("<b>שלום bold</b>".utf8),
                UTType.rtf.identifier: Data("{\\rtf1\\b bold}".utf8),
                "com.example.mention": Data([0, 4, 255]),
            ],
            [UTType.png.identifier: png, "com.example.image-metadata": Data([7, 8])],
            [UTType.pdf.identifier: Data("%PDF-1.7\nfixture".utf8)],
        ])
        let original = try representationBytes(pasteboard)
        let store = ClipboardStore(folder: folder, backup: own)
        await keep(store)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try own.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let content = try #require(store.history.items.first?.content)
        guard case .representations(let name, _) = content else {
            Issue.record("rich copy became text")
            return
        }
        let thumbnail = try #require(store.thumbnail(name, side: 6))
        #expect(max(thumbnail.size.width, thumbnail.size.height) == 6)
        let providers = await store.itemProviders(content)
        try #require(providers.count == 3)

        pasteboard.string = "clipboard changed"
        try FileManager.default.removeItem(at: folder)
        let reopened = await read(folder, backup: own)
        #expect(await restore(reopened, content))
        #expect(try representationBytes(pasteboard) == original)
        await keep(reopened)
        #expect(reopened.history.items.count == 1)
        #expect(
            try await providerData(providers[0], type: UTType.html.identifier) == original[0][UTType.html.identifier])
        #expect(try await providerData(providers[1], type: UTType.image.identifier) == png)
        #expect(try await providerData(providers[2], type: UTType.pdf.identifier) == original[2][UTType.pdf.identifier])
    }

    @Test func identicalFallbacksWithDifferentFormattingRemainSeparateCopies() async throws {
        let store = ClipboardStore(folder: folder)
        func put(_ html: String) {
            pasteboard.setItems([[UTType.utf8PlainText.identifier: "same", UTType.html.identifier: Data(html.utf8)]])
        }
        put("<b>same</b>")
        await keep(store)
        let bold = try #require(store.history.items.first?.content)
        store.setPinned(true, bold)
        await store.settled()
        put("<i>same</i>")
        await keep(store)
        #expect(store.history.items.count == 2)
        #expect(store.history.items.first { $0.content == bold }?.pinned == true)
        put("<b>same</b>")
        await keep(store)
        #expect(store.history.items.count == 2)
        #expect(await restore(store, bold))
        #expect(pasteboard.data(forPasteboardType: UTType.html.identifier) == Data("<b>same</b>".utf8))
    }

    @Test func currentCopyProvidersOwnAllBytesAndRejectChangedAndPrivateGenerations() async throws {
        let store = ClipboardStore(folder: folder)
        pasteboard.setItems([
            [UTType.utf8PlainText.identifier: "hello", UTType.html.identifier: Data("<b>hello</b>".utf8)]
        ])
        let original = try representationBytes(pasteboard)
        let old = pasteboard.changeCount
        let providers = await liveProviders(store, change: old)
        try #require(providers.count == 1)
        pasteboard.string = "different"
        #expect(await liveProviders(store, change: old).isEmpty)
        #expect(
            try await providerData(providers[0], type: UTType.html.identifier) == original[0][UTType.html.identifier])
        for marker in [
            "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
        ] {
            pasteboard.setItems([
                [UTType.utf8PlainText.identifier: "ordinary"],
                [UTType.utf8PlainText.identifier: "private", marker: Data()],
            ])
            await keep(store)
            #expect(store.history.items.isEmpty)
            #expect(await liveProviders(store, change: pasteboard.changeCount).isEmpty)
        }
    }

    @Test func oversizedCopyNeverBecomesOnlyItsSmallTextFallback() async throws {
        let store = ClipboardStore(folder: folder)
        pasteboard.string = "keep me"
        await keep(store)
        pasteboard.setItems([
            [
                UTType.utf8PlainText.identifier: "small fallback",
                UTType.pdf.identifier: Data(repeating: 0x41, count: ClipboardStore.maximumRepresentationBytes + 1),
            ]
        ])
        await keep(store)
        #expect(store.exceedsLimit)
        #expect(!store.refused)
        #expect(store.history.items.map(\.content) == [.text("keep me")])
        #expect(await liveProviders(store, change: pasteboard.changeCount).isEmpty)
        pasteboard.items = []
        await keep(store)
        #expect(!store.exceedsLimit)
        pasteboard.setItems((0..<17).map { _ in [UTType.utf8PlainText.identifier: "many"] })
        await keep(store)
        #expect(store.exceedsLimit)
        pasteboard.setItems([[UTType.utf8PlainText.identifier: "private", "org.nspasteboard.TransientType": Data()]])
        await keep(store)
        #expect(!store.exceedsLimit)
        #expect(store.history.items.map(\.content) == [.text("keep me")])
        pasteboard.string = "allowed"
        await keep(store)
        #expect(!store.exceedsLimit)
        #expect(store.history.items.count == 2)
    }

    @Test func copiedFileSurvivesItsOriginalURLAndExportsOnlyItsOriginalBytes() async throws {
        let source = URL.temporaryDirectory.appending(path: "clipboard-file-\(UUID().uuidString).pdf")
        let own = URL.temporaryDirectory.appending(path: "clipboard-file-backup-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: own)
            try? FileManager.default.removeItem(at: folder)
        }
        let data = Data("%PDF-1.7\noriginal file".utf8)
        try data.write(to: source)
        pasteboard.setItems([[UTType.fileURL.identifier: source]])
        let store = ClipboardStore(folder: folder, backup: own)
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        guard case .representations(let name, _) = content else {
            Issue.record("file URL became text")
            return
        }
        let providers = await store.itemProviders(content)
        try #require(providers.count == 1)
        try FileManager.default.removeItem(at: source)
        pasteboard.string = "changed"
        #expect(await restore(store, content))
        let restored = try #require(pasteboard.url)
        #expect(restored != source)
        #expect(try Data(contentsOf: restored) == data)
        #expect(try await providerFileData(providers[0], type: UTType.pdf.identifier) == data)
        let providedURL = try await providerURL(providers[0])
        #expect(providedURL.isFileURL)
        #expect(try Data(contentsOf: providedURL) == data)
        let urlBytes = try await providerData(providers[0], type: UTType.fileURL.identifier)
        let serializedURL =
            try NSURL.object(
                withItemProviderData: urlBytes, typeIdentifier: UTType.fileURL.identifier) as URL
        #expect(serializedURL.isFileURL)
        #expect(try Data(contentsOf: serializedURL) == data)
        store.remove(content)
        await store.settled()
        #expect(!FileManager.default.fileExists(atPath: restored.path))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: name).path))
        #expect(!FileManager.default.fileExists(atPath: own.appending(path: name).path))
        #expect(try await providerFileData(providers[0], type: UTType.pdf.identifier) == data)
    }

    @Test func corruptedRichArchiveCannotOverwriteTheLiveClipboard() async throws {
        let store = ClipboardStore(folder: folder)
        pasteboard.setItems([
            [UTType.utf8PlainText.identifier: "hello", UTType.html.identifier: Data("<b>hello</b>".utf8)]
        ])
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        let name = try #require(content.fileName)
        try Data("broken archive".utf8).write(to: folder.appending(path: name))
        pasteboard.string = "untouched"
        let generation = pasteboard.changeCount
        #expect(await restore(store, content) == false)
        #expect(pasteboard.changeCount == generation)
        #expect(pasteboard.string == "untouched")
        #expect(await store.itemProviders(content).isEmpty)
    }

    @Test func originalHistorySchemaStillLoadsPinnedTextAndImages() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json =
            #"{"history":{"saved":[{"content":{"text":{"_0":"legacy"}},"found":1,"pinned":true},{"content":{"textFile":{"name":"legacy.txt","preview":"large text"}},"found":2,"pinned":false},{"content":{"image":{"_0":"legacy.png"}},"found":3,"pinned":false}]},"seen":0}"#
        try Data(json.utf8).write(to: folder.appending(path: "history.json"))
        try Data("large text complete".utf8).write(to: folder.appending(path: "legacy.txt"))
        let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { _ in }
        try png.write(to: folder.appending(path: "legacy.png"))
        let store = await read(folder)
        #expect(store.history.items.count == 3)
        #expect(store.history.items.first?.pinned == true)
        #expect(await restore(store, .image("legacy.png")))
        #expect(pasteboard.data(forPasteboardType: UTType.png.identifier) == png)
        #expect(await restore(store, .textFile(name: "legacy.txt", preview: "large text")))
        #expect(pasteboard.string == "large text complete")
    }

    @Test func urlOnlyCopiesKeepTheirSearchableDisplayWithoutLosingTheirURLType() async throws {
        let url = URL(string: "https://example.com/שלום?source=niv")!
        pasteboard.setItems([[UTType.url.identifier: url]])
        let original = try representationBytes(pasteboard)
        let store = ClipboardStore(folder: folder)
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        guard case .representations = content else {
            Issue.record("URL became plain text")
            return
        }
        #expect(content.preview == url.absoluteString)
        #expect(await store.matching("EXAMPLE.COM").map(\.content) == [content])
        pasteboard.string = "changed"
        #expect(await restore(store, content))
        #expect(try representationBytes(pasteboard) == original)
    }

    @Test func fileURLAliasesCountTheirSharedFileOnce() async throws {
        let source = URL.temporaryDirectory.appending(path: "clipboard-alias-\(UUID().uuidString).pdf")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: folder)
        }
        let alias = try #require(UTType(filenameExtension: "niv-clipboard-url", conformingTo: .fileURL))
        try #require(UTType(alias.identifier)?.conforms(to: .fileURL) == true)
        let data = Data(repeating: 0x41, count: 12 * 1024 * 1024)
        try data.write(to: source)
        pasteboard.setItems([
            [
                UTType.fileURL.identifier: source,
                alias.identifier: Data(source.absoluteString.utf8),
            ]
        ])
        let store = ClipboardStore(folder: folder)
        await keep(store)
        #expect(!store.exceedsLimit)
        let content = try #require(store.history.items.first?.content)
        #expect(await restore(store, content))
        let restored = try #require(pasteboard.url)
        #expect(try Data(contentsOf: restored) == data)
    }

    @Test func urlPasteboardNativeRepresentationDiagnostics() throws {
        let board = UIPasteboard.withUniqueName()
        let source = URL.temporaryDirectory.appending(path: "clipboard-url-probe-\(UUID().uuidString).pdf")
        defer {
            UIPasteboard.remove(withName: board.name)
            try? FileManager.default.removeItem(at: source)
        }
        try Data("%PDF-1.7\nURL fixture".utf8).write(to: source)
        let url = URL(string: "https://example.com/שלום?source=niv")!
        let fixtures: [(String, [[String: Any]])] = [
            ("web-url-object", [[UTType.url.identifier: url]]),
            ("web-url-data", [[UTType.url.identifier: Data(url.absoluteString.utf8)]]),
            ("file-url-object", [[UTType.fileURL.identifier: source]]),
            ("file-url-data", [[UTType.fileURL.identifier: Data(source.absoluteString.utf8)]]),
        ]
        for (name, items) in fixtures {
            board.setItems(items)
            #expect(board.numberOfItems == 1)
            try logURLFixture(name, on: board)
        }
    }

    @Test func invalidFileURLRepresentationsCannotReplaceHistoryOrOfferAFile() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(folder: folder)
        pasteboard.string = "keep me"
        await keep(store)
        let webURL = URL(string: "https://example.com/not-a-file")!
        let encodedWebURL = try await providerData(NSItemProvider(object: webURL as NSURL), type: UTType.url.identifier)
        for invalid in [Data([0xFF, 0x00, 0x41]), Data(webURL.absoluteString.utf8), encodedWebURL] {
            pasteboard.setItems([[UTType.fileURL.identifier: invalid]])
            await keep(store)
            #expect(store.history.items.map(\.content) == [.text("keep me")])
            #expect(!store.exceedsLimit)
            #expect(await liveProviders(store, change: pasteboard.changeCount).isEmpty)
        }
    }

    private func logURLFixture(_ label: String, on board: UIPasteboard) throws {
        let hadStrings = board.hasStrings
        let hadURLs = board.hasURLs
        let offer = String(describing: ClipboardStore.pasteOffer(board)?.kind)
        let items = (board.types(forItemSet: nil) ?? []).enumerated().map { index, types in
            types.map { type -> [String: Any] in
                let set = IndexSet(integer: index)
                let before = board.data(forPasteboardType: type, inItemSet: set)?.first
                let value = board.values(forPasteboardType: type, inItemSet: set)?.first
                let data = board.data(forPasteboardType: type, inItemSet: set)?.first
                let decoded = data.flatMap { try? NSURL.object(withItemProviderData: $0, typeIdentifier: type) }
                let plist = data.flatMap {
                    try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil)
                }
                return [
                    "type": type,
                    "valueClass": value.map { String(reflecting: Swift.type(of: $0)) } ?? "missing",
                    "typedURL": value is URL,
                    "typedFileURL": (value as? URL)?.isFileURL == true,
                    "itemProviderURL": decoded != nil,
                    "itemProviderFileURL": decoded?.isFileURL == true,
                    "dataPrefixHex": data.map { $0.prefix(16).map { String(format: "%02x", $0) }.joined() }
                        ?? "missing",
                    "propertyListClass": plist.map { String(reflecting: Swift.type(of: $0)) } ?? "not a property list",
                    "dataBeforeValuesBytes": before?.count ?? -1,
                    "dataBeforeValuesSHA256": before.map {
                        SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined()
                    } ?? "missing",
                    "dataBytes": data?.count ?? -1,
                    "dataSHA256": data.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
                        ?? "missing",
                ]
            }
        }
        let snapshot: [String: Any] = [
            "fixture": label, "hasStringsBeforeReads": hadStrings, "hasURLsBeforeReads": hadURLs,
            "hasStrings": board.hasStrings, "hasURLs": board.hasURLs,
            "items": items, "pasteOfferKindBeforeReads": offer,
        ]
        let data = try JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys])
        print("Clipboard URL fixture: \(String(decoding: data, as: UTF8.self))")
    }

    private func restore(_ store: ClipboardStore, _ content: ClipboardHistory.Item.Content) async -> Bool {
        await withCheckedContinuation { done in
            store.restore(content, to: pasteboard) { done.resume(returning: $0) }
        }
    }

    private func liveProviders(_ store: ClipboardStore, change: Int) async -> [NSItemProvider] {
        @MainActor final class Result {
            var providers: [NSItemProvider] = []
        }
        let result = Result()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            store.itemProviders(pasteboard, change: change) {
                result.providers = $0
                done.resume()
            }
        }
        return result.providers
    }

    private func representationBytes(_ board: UIPasteboard) throws -> [[String: Data]] {
        try #require(board.types(forItemSet: nil)).enumerated().map { index, types in
            try Dictionary(
                uniqueKeysWithValues: types.map { type in
                    let data = try #require(
                        board.data(forPasteboardType: type, inItemSet: IndexSet(integer: index))?.first)
                    return (type, data)
                })
        }
    }

    private func providerData(_ provider: NSItemProvider, type: String) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
                if let data {
                    done.resume(returning: data)
                } else {
                    done.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }

    private func providerFileData(_ provider: NSItemProvider, type: String) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                do {
                    guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                    done.resume(returning: try Data(contentsOf: url))
                } catch { done.resume(throwing: error) }
            }
        }
    }

    private func providerURL(_ provider: NSItemProvider) async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            provider.loadObject(ofClass: NSURL.self) { object, error in
                if let url = object as? URL {
                    done.resume(returning: url)
                } else {
                    done.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }

    private func read(_ folder: URL, backup: URL? = nil) async -> ClipboardStore {
        let store = ClipboardStore(folder: folder, backup: backup)
        store.reload()
        await store.settled()
        return store
    }
}
