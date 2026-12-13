import Foundation
import KeyboardCore
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import FullKeyboard
@testable import KeyboardStore

@MainActor
struct ClipboardDragPreparationTests {
    let board = UIPasteboard.withUniqueName()
    let folder = URL.temporaryDirectory.appending(path: "ClipboardDrag-\(UUID().uuidString)/clipboard")

    @Test func budgetedProvidersPreserveTheOriginalAPIAndRejectAnIncompletePayload() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let html = Data("<b>שלום</b>".utf8)
        let custom = Data([0, 255, 1, 42])
        board.setItems([[UTType.html.identifier: html, "com.example.clipboard-drag": custom]])
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        let bytes = html.count + custom.count
        let change = board.changeCount
        if case .representations(let name, _) = content {
            do {
                // file: synthetic fixture archive, inspected only after keep has completed
                let encoded = try Data(contentsOf: folder.appending(path: name))
                let stored = try PropertyListSerialization.propertyList(from: encoded, options: [], format: nil)
                let archive = stored as? [String: Any]
                let items = archive?["items"] as? [[String: Any]] ?? []
                var representedBytes = 0
                for (index, item) in items.enumerated() {
                    for representation in item["representations"] as? [[String: Any]] ?? [] {
                        let type = representation["type"] as? String ?? "missing-type"
                        let value = representation["data"] as? Data
                        representedBytes += value?.count ?? 0
                        let prefix = value?.prefix(16).map { String(format: "%02x", $0) }.joined() ?? "missing-data"
                        print(
                            "NIV_BUDGET_STORED item=\(index) type=\(type) bytes=\(value?.count ?? -1) prefix=\(prefix)")
                    }
                    let file = item["file"] as? [String: Any]
                    representedBytes += (file?["data"] as? Data)?.count ?? 0
                }
                let textBytes = (archive?["text"] as? String)?.utf8.count ?? 0
                print(
                    "NIV_BUDGET_ARCHIVE input=\(bytes) encoded=\(encoded.count) representations=\(representedBytes) "
                        + "text=\(textBytes) items=\(items.count) decoded=\(archive != nil)")
            } catch {
                print("NIV_BUDGET_ARCHIVE_READ_FAILED \(error)")
            }
        } else {
            print("NIV_BUDGET_NOT_REPRESENTATIONS \(content)")
        }
        let original = await store.itemProviders(content)
        let full = await store.itemProviders(content, maximumBytes: ClipboardStore.maximumRepresentationBytes)
        print("NIV_BUDGET_PROVIDERS original=\(original.count) fullBytes=\(full?.byteCount ?? -1)")
        for (index, provider) in original.enumerated() {
            for type in provider.registeredTypeIdentifiers {
                do {
                    let value = try await data(provider, type: type)
                    let expected: Data? =
                        type == UTType.html.identifier ? html : type == "com.example.clipboard-drag" ? custom : nil
                    print(
                        "NIV_BUDGET_ORIGINAL item=\(index) type=\(type) bytes=\(value.count) "
                            + "fixtureMatch=\(expected.map { $0 == value } as Any)")
                } catch {
                    print("NIV_BUDGET_ORIGINAL_READ_FAILED item=\(index) type=\(type) error=\(error)")
                }
            }
        }
        #expect(await store.itemProviders(content, maximumBytes: bytes - 1) == nil)
        let bounded = try #require(await store.itemProviders(content, maximumBytes: bytes))
        #expect(bounded.byteCount == bytes)
        #expect(bounded.providers.count == 1 && original.count == 1)
        for provider in bounded.providers + original {
            #expect(try await data(provider, type: UTType.html.identifier) == html)
            #expect(try await data(provider, type: "com.example.clipboard-drag") == custom)
        }
        #expect(board.changeCount == change)
    }

    @Test func visibleRichHistoryKeepsEveryItemAndTypeWithoutChangingTheClipboard() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let rich = NSAttributedString(string: "RTFD שלום English")
        let rtfd = try rich.data(
            from: NSRange(location: 0, length: rich.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        let values: [[String: Data]] = [
            [
                UTType.utf8PlainText.identifier: Data("שלום English".utf8),
                UTType.html.identifier: Data("<b>שלום English</b>".utf8),
            ],
            [
                UTType.rtf.identifier: Data("{\\rtf1\\ansi Second item}".utf8),
                UTType.flatRTFD.identifier: rtfd,
                "com.example.clipboard-drag": Data([3, 0, 255, 9]),
            ],
        ]
        board.setItems(values.map { $0.mapValues { $0 as Any } })
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        let change = board.changeCount
        let preparation = ClipboardDragPreparation(store: store) { true }
        preparation.synchronize([content], generation: 1)
        await preparation.pending?.value
        let batch = try #require(preparation.batch(for: content))
        #expect(batch.providers.count == values.count)
        for (provider, expected) in zip(batch.providers, values) {
            #expect(Set(expected.keys).isSubset(of: Set(provider.registeredTypeIdentifiers)))
            for (type, original) in expected { #expect(try await data(provider, type: type) == original) }
        }
        #expect(board.changeCount == change)
        #expect(preparation.byteCount <= ClipboardStore.maximumRepresentationBytes)
    }

    @Test func encodedImageAndItsPublicAliasHaveTheSameOriginalBytes() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let png = UIGraphicsImageRenderer(size: CGSize(width: 7, height: 5)).pngData { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 7, height: 5))
        }
        board.setData(png, forPasteboardType: UTType.png.identifier)
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        let change = board.changeCount
        let preparation = ClipboardDragPreparation(store: store) { true }
        preparation.synchronize([content], generation: 1)
        await preparation.pending?.value
        let provider = try #require(preparation.batch(for: content)?.providers.first)
        #expect(try await data(provider, type: UTType.png.identifier) == png)
        #expect(try await data(provider, type: UTType.image.identifier) == png)
        #expect(board.changeCount == change)
    }

    @Test func aDraggedFileOutlivesItsHistoryRowAndOriginalFile() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let source = folder.deletingLastPathComponent().appending(path: "מקור.pdf")
        let original = Data("%PDF-1.7\nImmutable direct history drag\n%%EOF".utf8)
        try FileManager.default.createDirectory(
            at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        // file: synthetic direct Clipboard drag fixture
        try original.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        board.setItems([[UTType.fileURL.identifier: source]])
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        let change = board.changeCount
        let preparation = ClipboardDragPreparation(store: store) { true }
        preparation.synchronize([content], generation: 1)
        await preparation.pending?.value
        let provider = try #require(preparation.batch(for: content)?.providers.first)
        try FileManager.default.removeItem(at: source)
        store.remove(content)
        await store.settled()
        preparation.invalidate()
        #expect(store.history.items.isEmpty)
        #expect(preparation.batch(for: content) == nil)
        #expect(provider.suggestedName == source.lastPathComponent)
        #expect(try await fileData(provider, type: UTType.pdf.identifier) == original)
        #expect(try await fileData(provider, type: UTType.pdf.identifier) == original)
        #expect(board.changeCount == change)
    }

    @Test func aLinkKeepsItsURLRepresentationWithoutCopyingAgain() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let url = URL(string: "https://example.com/שלום?source=direct-drag")!
        board.url = url
        await keep(store)
        let content = try #require(store.history.items.first?.content)
        let original = try #require(board.data(forPasteboardType: UTType.url.identifier))
        let change = board.changeCount
        let preparation = ClipboardDragPreparation(store: store) { true }
        preparation.synchronize([content], generation: 1)
        await preparation.pending?.value
        let provider = try #require(preparation.batch(for: content)?.providers.first)
        let bytes = try await data(provider, type: UTType.url.identifier)
        let decoded = try NSURL.object(withItemProviderData: bytes, typeIdentifier: UTType.url.identifier) as URL
        #expect(bytes == original)
        #expect(decoded == url)
        #expect(board.changeCount == change)
    }

    @Test func onlyVisibleRowsWithinTheCountLimitCanOfferProviders() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let contents = ["first", "second", "third"].map(ClipboardHistory.Item.Content.text)
        for content in contents {
            board.string = content.preview
            await keep(store)
        }
        let preparation = ClipboardDragPreparation(store: store, maximumItems: 2) { true }
        preparation.synchronize(contents, generation: 1)
        await preparation.pending?.value
        #expect(preparation.batch(for: contents[0]) != nil)
        #expect(preparation.batch(for: contents[1]) != nil)
        #expect(preparation.batch(for: contents[2]) == nil)
        preparation.synchronize(Array(contents.dropFirst()), generation: 1)
        #expect(preparation.batch(for: contents[0]) == nil)
        await preparation.pending?.value
        let provider = try #require(preparation.batch(for: contents[2])?.providers.first)
        #expect(try await data(provider, type: UTType.utf8PlainText.identifier) == Data("third".utf8))
    }

    @Test func touchingAnotherVisibleRowReassignsTheBudgetWithoutTruncatingEitherRow() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let first = ClipboardHistory.Item.Content.text("first")
        let second = ClipboardHistory.Item.Content.text("second")
        for value in ["first", "second"] {
            board.string = value
            await keep(store)
        }
        let change = board.changeCount
        let preparation = ClipboardDragPreparation(store: store, maximumBytes: 6) { true }
        preparation.synchronize([first, second], generation: 1)
        await preparation.pending?.value
        #expect(preparation.byteCount == 5)
        #expect(preparation.batch(for: second) == nil)
        preparation.synchronize([first, second], generation: 1, prioritizing: second)
        await preparation.pending?.value
        #expect(preparation.byteCount == 6)
        #expect(preparation.batch(for: first) == nil)
        let provider = try #require(preparation.batch(for: second)?.providers.first)
        #expect(try await data(provider, type: UTType.utf8PlainText.identifier) == Data("second".utf8))
        #expect(board.changeCount == change)
    }

    @Test func replacingSearchClosingOrRevokingAccessCannotOfferAnOldBatch() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let first = ClipboardHistory.Item.Content.text("first")
        let second = ClipboardHistory.Item.Content.text("second")
        for value in ["first", "second"] {
            board.string = value
            await keep(store)
        }
        var allowed = true
        let preparation = ClipboardDragPreparation(store: store) { allowed }
        preparation.synchronize([first], generation: 1)
        preparation.synchronize([second], generation: 2)
        await preparation.pending?.value
        #expect(preparation.batch(for: first) == nil)
        #expect(preparation.batch(for: second) != nil)
        preparation.synchronize([first], generation: 3)
        preparation.invalidate()
        await preparation.pending?.value
        #expect(preparation.batch(for: first) == nil)
        #expect(preparation.byteCount == 0)
        preparation.synchronize([second], generation: 4)
        await preparation.pending?.value
        allowed = false
        #expect(preparation.batch(for: second) == nil)
        #expect(preparation.byteCount == 0)
        preparation.synchronize([first], generation: 5)
        #expect(preparation.pending == nil)
        allowed = true
        preparation.synchronize([first], generation: 6)
        await preparation.pending?.value
        #expect(preparation.batch(for: first) != nil)
    }

    @Test func scrollingAwayFromAnotherRowReleasesBudgetWithoutRequiringANewTouch() async throws {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let first = ClipboardHistory.Item.Content.text("first")
        let second = ClipboardHistory.Item.Content.text("second")
        for value in ["first", "second"] {
            board.string = value
            await keep(store)
        }
        let change = board.changeCount
        let preparation = ClipboardDragPreparation(store: store, maximumBytes: 8) { true }
        preparation.synchronize([first, second], generation: 1)
        await preparation.pending?.value
        #expect(preparation.byteCount == 5)
        #expect(preparation.batch(for: second) == nil)
        preparation.synchronize([second], generation: 1)
        await preparation.pending?.value
        #expect(preparation.batch(for: first) == nil)
        #expect(preparation.byteCount == 6)
        let provider = try #require(preparation.batch(for: second)?.providers.first)
        #expect(try await data(provider, type: UTType.utf8PlainText.identifier) == Data("second".utf8))
        #expect(board.changeCount == change)
    }

    @Test func anUnavailableArchiveNeverFallsBackToItsPreviewText() async {
        defer { close() }
        let store = ClipboardStore(folder: folder)
        let content = ClipboardHistory.Item.Content.representations(
            name: String(repeating: "a", count: 64) + ".clipboard", preview: "Display only, never a drag fallback")
        let preparation = ClipboardDragPreparation(store: store) { true }
        preparation.synchronize([content], generation: 1)
        await preparation.pending?.value
        #expect(preparation.batch(for: content) == nil)
        #expect(preparation.byteCount == 0)
        preparation.synchronize([content], generation: 1)
        #expect(preparation.pending == nil)
    }

    private func keep(_ store: ClipboardStore) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            store.catchUp(board) { _, _ in done.resume() }
        }
    }

    private func data(_ provider: NSItemProvider, type: String) async throws -> Data {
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

    private func fileData(_ provider: NSItemProvider, type: String) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                do {
                    guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                    done.resume(returning: try Data(contentsOf: url))
                } catch { done.resume(throwing: error) }
            }
        }
    }

    private func close() {
        UIPasteboard.remove(withName: board.name)
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }
}
