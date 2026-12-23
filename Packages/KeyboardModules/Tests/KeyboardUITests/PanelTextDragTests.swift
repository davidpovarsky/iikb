import Foundation
import KeyboardStore
import KeyboardUI
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import FullKeyboard
@testable import KeyboardCore

@MainActor
@Suite(.serialized)
struct PanelTextDragTests {
    @Test func rowsResolveCursorAndLiteralTextButNeverUnfilledArguments() {
        #expect(PanelTextDrag.resolved("שלום {cursor}English {literal}", link: false) == "שלום English {literal}")
        #expect(
            PanelTextDrag.resolved("https://example.invalid/{cursor}?q=שלום", link: true)
                == "https://example.invalid/?q=שלום")
        for text in [
            "Hello {argument}",
            "שלום {argument name=\"Name\"}",
            "https://example.invalid/?q={argument name=\"Query\" default=\"שלום עולם\"}",
        ] {
            #expect(PanelTextDrag.resolved(text, link: false) == nil)
            #expect(PanelTextDrag.resolved(text, link: true) == nil)
        }
    }

    @Test func providersKeepHebrewEnglishAndNativeURLWithoutWritingTheClipboard() async throws {
        let original = "שלום English\nsecond line — 123"
        var selected = original
        let change = UIPasteboard.general.changeCount
        let text = try #require(PanelTextDrag.provider(selected, name: "Greeting"))
        let address = "https://example.invalid/search?q=%D7%A9%D7%9C%D7%95%D7%9D%20English"
        let link = try #require(PanelTextDrag.provider(address, link: true, name: "Search"))
        selected = "a later selection"
        #expect(UIPasteboard.general.changeCount == change)
        #expect(text.suggestedName == "Greeting")
        #expect(link.suggestedName == "Search")
        #expect(try await textData(text) == Data(original.utf8))
        #expect(try await textData(link) == Data(address.utf8))
        #expect(link.canLoadObject(ofClass: NSURL.self))
        #expect(try await nativeURL(link) == URL(string: address))
        #expect(selected != original)
        #expect(PanelTextDrag.provider("") == nil)
    }

    @Test func snippetRowsKeepTheirSnapshotAndRejectChangedOrParameterizedItems() async throws {
        let original = "שלום, a selected snippet"
        var items = [
            row("greeting", name: "Greeting", text: original),
            row("template", name: "Template", text: "Hello {argument name=\"Person\"}"),
        ]
        let panel = SnippetsPanel(.snippets)
        panel.items = { items }
        panel.fullAccess = { true }
        panel.canDragContent = { true }
        var picked: [String] = []
        panel.onPick = { picked.append($0) }
        let window = onScreen(panel)
        defer { window.isHidden = true }
        panel.show(query: "", theme: .lightCurrent, metrics: .phone(width: 390))
        panel.layoutIfNeeded()
        let collection = try #require(panel.subviews.compactMap { $0 as? UICollectionView }.first)
        let change = UIPasteboard.general.changeCount
        let dragged = panel.dragItems(at: IndexPath(item: 0, section: 0))
        let provider = try #require(dragged.first?.itemProvider)
        #expect(dragged.count == 1)
        #expect(panel.dragItems(at: IndexPath(item: 1, section: 0)).isEmpty)
        #expect(panel.dragItems(at: IndexPath(item: -1, section: 0)).isEmpty)
        #expect(panel.dragItems(at: IndexPath(item: 2, section: 0)).isEmpty)
        #expect(picked.isEmpty)
        #expect(UIPasteboard.general.changeCount == change)
        #expect(
            panel.collectionView(
                collection, contextMenuConfigurationForItemsAt: [IndexPath(item: 0, section: 0)], point: .zero) != nil)
        panel.fullAccess = { false }
        #expect(panel.dragItems(at: IndexPath(item: 0, section: 0)).isEmpty)
        panel.fullAccess = { true }
        items[0].text = "changed while the old row is visible"
        #expect(panel.dragItems(at: IndexPath(item: 0, section: 0)).isEmpty)
        #expect(try await textData(provider) == Data(original.utf8))
        panel.collectionView(collection, didSelectItemAt: IndexPath(item: 0, section: 0))
        #expect(picked == ["greeting"])
        panel.reset()
        panel.show(query: "", theme: .lightCurrent, metrics: .phone(width: 390))
        let updated = try #require(panel.dragItems(at: IndexPath(item: 0, section: 0)).first?.itemProvider)
        #expect(try await textData(updated) == Data(items[0].text.utf8))
    }

    @Test(arguments: [("<p dir='rtl'>שלום English</p>", true), ("<p>שלום <b>English</b></p>", false)])
    func aKeptCopyIsTypedWhenItsMarkupHoldsNoFormatting(_ html: String, _ isPlain: Bool) async throws {
        let board = UIPasteboard.withUniqueName()
        let folder = URL.temporaryDirectory.appending(path: "Panel-\(UUID().uuidString)/clipboard")
        defer {
            UIPasteboard.remove(withName: board.name)
            try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
        }
        let text = "שלום English"
        board.setItems([[UTType.utf8PlainText.identifier: text, UTType.html.identifier: Data(html.utf8)]])
        let store = ClipboardStore(folder: folder)
        // iOS can fail to hand over a type once; the store leaves that copy for the keyboard's next look, so look again.
        for _ in 0..<3 where store.history.items.isEmpty {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                store.catchUp(board) { _, _ in done.resume() }
            }
        }
        let content = try #require(store.history.items.first?.content)
        #expect(await store.plainText(content) == (isPlain ? text : nil))
        guard isPlain else { return }
        let panel = ClipboardPanel(store: store)
        panel.fullAccess = { true }
        let window = onScreen(panel)
        defer { window.isHidden = true }
        panel.show(query: "", theme: .lightCurrent, metrics: .phone(width: 390))
        let list = try #require(panel.subviews.compactMap { $0 as? UICollectionView }.first)
        // The suite shares the main thread, which other tests' keyboards hold for seconds at a time.
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while list.numberOfItems(inSection: 1) == 0 && ContinuousClock.now < deadline { await Task.yield() }
        try #require(list.numberOfItems(inSection: 1) == 1)
        var typed: String?
        var restored = false
        panel.onPaste = { typed = $0 }
        panel.onRestored = { restored = true }
        panel.collectionView(list, didSelectItemAt: IndexPath(item: 0, section: 1))
        while typed == nil && !restored && ContinuousClock.now < deadline { await Task.yield() }
        #expect(typed == text)
        #expect(!restored)
    }

    @Test func aFilledPreviewUsesDefaultsAndRefusesStaleOrProblemStatesWithoutSubmitting() async throws {
        let template = Template("Hello {argument name=\"Person\" default=\"Niv\"}, שלום{cursor}")
        var current = Fill(
            "Greeting", goal: .type(template, link: false, keyword: "", trailing: ""),
            fields: template.arguments)
        let panel = FormPanel()
        panel.fill = { current }
        panel.focuses = { true }
        panel.canDragContent = { true }
        var submitted = 0
        var fieldChanges = 0
        panel.onNext = { submitted += 1 }
        panel.onField = { _ in fieldChanges += 1 }
        let window = onScreen(panel)
        defer { window.isHidden = true }
        show(panel)
        let preview = try preview(in: panel)
        #expect(preview.attributedText?.string == "Hello Niv, שלום")
        let change = UIPasteboard.general.changeCount
        let original = try #require(panel.dragPreviewItems().first?.itemProvider)
        #expect(UIPasteboard.general.changeCount == change)
        current.values[0] = "שני"
        #expect(panel.dragPreviewItems().isEmpty)
        #expect(try await textData(original) == Data("Hello Niv, שלום".utf8))
        show(panel, query: "שני")
        let updated = try #require(panel.dragPreviewItems().first?.itemProvider)
        #expect(try await textData(updated) == Data("Hello שני, שלום".utf8))
        current.problem = "Fix this field first"
        show(panel)
        #expect(panel.dragPreviewItems().isEmpty)
        current.problem = nil
        panel.reset()
        #expect(panel.dragPreviewItems().isEmpty)
        #expect(submitted == 0)
        #expect(fieldChanges == 0)
    }

    @Test func createSnippetPreviewCannotBypassTheUnresolvedArgumentGuard() async throws {
        var current = Fill(
            "New Snippet", goal: .keep("Hello {argument name=\"Person\"}"),
            fields: [.init(name: "Name")], values: ["Greeting"])
        let panel = FormPanel()
        panel.fill = { current }
        panel.focuses = { true }
        panel.canDragContent = { true }
        var submitted = 0
        panel.onNext = { submitted += 1 }
        let window = onScreen(panel)
        defer { window.isHidden = true }
        show(panel)
        #expect(try preview(in: panel).attributedText?.string == "Hello {argument name=\"Person\"}")
        #expect(panel.dragPreviewItems().isEmpty)
        current = Fill(
            "New Snippet", goal: .keep("שלום English {literal}"),
            fields: [.init(name: "Name")], values: ["Greeting"])
        show(panel)
        let provider = try #require(panel.dragPreviewItems().first?.itemProvider)
        #expect(try await textData(provider) == Data("שלום English {literal}".utf8))
        #expect(submitted == 0)
    }

    @Test func quicklinkFormDragsTheFilledURLWithoutOpeningIt() async throws {
        let template = Template("https://example.invalid/?q={argument name=\"Query\" default=\"שלום עולם\"}")
        let current = Fill("Search", goal: .open(template), fields: template.arguments)
        let panel = FormPanel()
        panel.fill = { current }
        panel.focuses = { true }
        panel.canDragContent = { true }
        var opened = 0
        panel.onNext = { opened += 1 }
        let window = onScreen(panel)
        defer { window.isHidden = true }
        show(panel)
        let expected = "https://example.invalid/?q=%D7%A9%D7%9C%D7%95%D7%9D%20%D7%A2%D7%95%D7%9C%D7%9D"
        #expect(try preview(in: panel).attributedText?.string == expected)
        let provider = try #require(panel.dragPreviewItems().first?.itemProvider)
        #expect(try await textData(provider) == Data(expected.utf8))
        #expect(try await nativeURL(provider) == URL(string: expected))
        #expect(opened == 0)
    }

    @Test func previewRequiresFullAccessLiveHostPermissionAndVisibleAncestors() throws {
        let current = Fill("New Snippet", goal: .keep("Selected text"), fields: [.init(name: "Name")])
        let panel = FormPanel()
        panel.fill = { current }
        let window = onScreen(panel)
        defer { window.isHidden = true }
        show(panel)
        #expect(panel.dragPreviewItems().isEmpty)
        panel.focuses = { true }
        #expect(panel.dragPreviewItems().isEmpty)
        panel.canDragContent = { true }
        #expect(panel.dragPreviewItems().count == 1)
        let parent = try #require(panel.superview)
        parent.isHidden = true
        #expect(panel.dragPreviewItems().isEmpty)
        parent.isHidden = false
        panel.alpha = 0
        #expect(panel.dragPreviewItems().isEmpty)
        panel.alpha = 1
        #expect(panel.dragPreviewItems().count == 1)
        panel.canDragContent = { false }
        #expect(panel.dragPreviewItems().isEmpty)
        panel.canDragContent = { true }
        panel.removeFromSuperview()
        #expect(panel.dragPreviewItems().isEmpty)
    }

    @Test func oneSourceLimitUsesEncodedHebrewBytesBeforeParsingOrCreatingAProvider() {
        let maximum = ClipboardStore.maximumRepresentationBytes
        let oversized = String(repeating: "א", count: maximum / 2) + "a"
        #expect(oversized.count < maximum)
        #expect(oversized.utf8.count == maximum + 1)
        #expect(PanelTextDrag.resolved(oversized, link: false) == nil)
        #expect(PanelTextDrag.provider(oversized) == nil)
    }

    @Test func addingItemsRespectsCumulativeUTF8BytesIdentityAndUnknownSessions() throws {
        let maximum = ClipboardStore.maximumRepresentationBytes
        let first = try selection("large", text: String(repeating: "a", count: maximum - 4))
        let exact = try selection("fits", text: "אב")
        let tooLarge = try selection("too-large", text: "שלום")
        let accepted = PanelTextDrag.adding([exact, tooLarge], existing: [first])
        #expect(accepted.count == 1)
        #expect(accepted.first === exact)
        #expect(PanelTextDrag.adding([tooLarge], existing: [first, exact]).isEmpty)
        let duplicate = try selection("large", text: "b")
        #expect(PanelTextDrag.adding([duplicate], existing: [first]).isEmpty)
        let one = try selection("small", text: "x")
        #expect(PanelTextDrag.adding([exact, exact], existing: [one]).count == 1)
        let unknown = UIDragItem(itemProvider: try #require(PanelTextDrag.provider("unknown")))
        #expect(PanelTextDrag.adding([exact], existing: [unknown]).isEmpty)
        #expect(PanelTextDrag.adding([unknown], existing: [one]).isEmpty)
        let invalid = try selection("invalid", text: "invalid")
        invalid.localObject = PanelTextDrag.Selection(id: "invalid", byteCount: -1)
        #expect(PanelTextDrag.adding([exact], existing: [invalid]).isEmpty)
        #expect(PanelTextDrag.adding([invalid], existing: [one]).isEmpty)
    }

    @Test(arguments: [500, 744])
    func compactPreviewMirrorsInRTLWithoutRemovingFields(_ width: Int) throws {
        let template = Template(
            "שלום {argument name=\"First\" default=\"one\"} {argument name=\"Last\" default=\"two\"}")
        var current = Fill(
            "Greeting", goal: .type(template, link: false, keyword: "", trailing: ""), fields: template.arguments)
        current.at = 1
        var leftPreview = CGRect.zero
        var leftChips = CGRect.zero
        for direction in [UISemanticContentAttribute.forceLeftToRight, .forceRightToLeft] {
            let panel = FormPanel()
            panel.fill = { current }
            panel.focuses = { true }
            panel.canDragContent = { true }
            panel.semanticContentAttribute = direction
            let window = onScreen(panel, width: CGFloat(width), height: 46)
            defer { window.isHidden = true }
            var metrics = KeyboardMetrics.phone(width: Double(width))
            metrics.toolbar = .compact(bar: 36)
            panel.show(query: "", theme: .lightCurrent, metrics: metrics)
            panel.layoutIfNeeded()
            let preview = try preview(in: panel)
            let chips = try #require(panel.subviews.compactMap { $0 as? UIScrollView }.first)
            let fields = chips.subviews.filter { $0.accessibilityIdentifier?.hasPrefix("iikb.form.field.") == true }
            #expect(fields.count == template.arguments.count)
            #expect(!chips.isHidden && !preview.isHidden)
            #expect(panel.bounds.contains(chips.frame))
            #expect(panel.bounds.contains(preview.frame))
            #expect(!chips.frame.intersects(preview.frame))
            #expect(panel.dragPreviewItems().count == 1)
            if direction == .forceLeftToRight {
                #expect(chips.frame.maxX < preview.frame.minX)
                leftPreview = preview.frame
                leftChips = chips.frame
            } else {
                #expect(preview.frame.maxX < chips.frame.minX)
                #expect(abs(leftPreview.minX - (CGFloat(width) - preview.frame.maxX)) < 0.01)
                #expect(abs(leftChips.minX - (CGFloat(width) - chips.frame.maxX)) < 0.01)
            }
        }
    }

    @Test func narrowCompactKeepsItsExistingFieldLayout() throws {
        let current = Fill("New Snippet", goal: .keep("Selected text"), fields: [.init(name: "Name")])
        let panel = FormPanel()
        panel.fill = { current }
        panel.focuses = { true }
        panel.canDragContent = { true }
        let window = onScreen(panel, height: 46)
        defer { window.isHidden = true }
        var metrics = KeyboardMetrics.phone(width: 390)
        metrics.toolbar = .compact(bar: 36)
        panel.show(query: "", theme: .lightCurrent, metrics: metrics)
        panel.layoutIfNeeded()
        let chips = try #require(panel.subviews.compactMap { $0 as? UIScrollView }.first)
        #expect(chips.frame.width == panel.bounds.width)
        #expect(!chips.isHidden)
        #expect(try preview(in: panel).isHidden)
        #expect(panel.dragPreviewItems().isEmpty)
    }

    private func row(_ id: String, name: String, text: String) -> SnippetsPanel.Item {
        .init(id: id, name: name, detail: "", text: text, words: [name, text])
    }

    private func selection(_ id: String, text: String) throws -> UIDragItem {
        let item = UIDragItem(itemProvider: try #require(PanelTextDrag.provider(text)))
        item.localObject = PanelTextDrag.Selection(id: id, byteCount: text.utf8.count)
        return item
    }

    private func onScreen(_ view: UIView, width: CGFloat = 390, height: CGFloat = 180) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 844))
        let controller = UIViewController()
        window.rootViewController = controller
        window.isHidden = false
        controller.view.addSubview(view)
        view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        return window
    }

    private func show(_ panel: FormPanel, query: String = "") {
        panel.show(query: query, theme: .lightCurrent, metrics: .phone(width: 390))
        panel.layoutIfNeeded()
    }

    private func preview(in panel: FormPanel) throws -> UILabel {
        try #require(panel.subviews.first { $0.accessibilityIdentifier == "iikb.form.preview" } as? UILabel)
    }

    private func textData(_ provider: NSItemProvider) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }

    private func nativeURL(_ provider: NSItemProvider) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: NSURL.self) { value, error in
                if let url = value as? NSURL {
                    continuation.resume(returning: url as URL)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }
}
