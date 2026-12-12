import Foundation
import ImageIO
import KeyboardStore
import Synchronization
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import FullKeyboard

@MainActor
struct MediaDragPayloadTests {
    @Test func draggedFilePreservesNameTypeAndBytes() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appending(path: "דוח original.pdf")
        let bytes = Data("%PDF-1.7\\nNiv drag test\\n%%EOF".utf8)
        try bytes.write(to: source)
        let shelf = MediaShelf(folder: root.appending(path: "shelf"))
        let entry = try shelf.add(source)
        let provider = MediaDragPayload.file(entry, shelf: shelf)
        #expect(provider.suggestedName == entry.name)
        #expect(provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier))
        let dropped = try await fileData(provider, type: entry.type)
        #expect(dropped == bytes)
        let direct = try await data(provider, type: entry.type)
        #expect(direct == bytes)
        #expect(shelf.entries() == [entry])
    }

    @Test func explicitlyCopiedFileKeepsItsNameAndBytesForDataAndFileReceivers() async throws {
        var selected = Data("%PDF-1.7\nOriginal explicit copy\n%%EOF".utf8)
        let original = selected
        let provider = MediaDragPayload.copied(selected, type: UTType.pdf.identifier, name: "דוח original.pdf")
        selected = Data("a later selection".utf8)
        #expect(provider.suggestedName == "דוח original.pdf")
        #expect(provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier))
        #expect(!provider.hasItemConformingToTypeIdentifier(UTType.image.identifier))
        #expect(try await data(provider, type: UTType.pdf.identifier) == original)
        #expect(try await fileData(provider, type: UTType.pdf.identifier) == original)
        #expect(selected != original)
    }

    @Test func removingAnItemBeforeDropDoesNotExportStaleBytes() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appending(path: "gone.txt")
        try Data("removed".utf8).write(to: source)
        let shelf = MediaShelf(folder: root.appending(path: "shelf"))
        let entry = try shelf.add(source)
        let provider = MediaDragPayload.file(entry, shelf: shelf)
        try shelf.remove(entry)
        await #expect(throws: (any Error).self) { try await fileData(provider, type: entry.type) }
    }

    @Test func clipboardImageRepresentationsKeepPNGAndJPEGBytes() async throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 720)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 480, height: 720))
        }
        let representations = [
            (UTType.png, try #require(image.pngData())),
            (UTType.jpeg, try #require(image.jpegData(compressionQuality: 0.9))),
        ]
        for (type, bytes) in representations {
            let provider = MediaDragPayload.clipboardImage(.init(data: bytes, type: type.identifier))
            #expect(provider.hasItemConformingToTypeIdentifier(UTType.image.identifier))
            #expect(provider.hasItemConformingToTypeIdentifier(type.identifier))
            for _ in 0..<5 {
                #expect(try await data(provider, type: UTType.image.identifier) == bytes)
                #expect(try await data(provider, type: type.identifier) == bytes)
            }
        }
    }

    @Test func clipboardImageSupportsNativeImageAndFileReceivers() async throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 160)).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 120, height: 160))
        }
        for (type, bytes) in [
            (UTType.png, try #require(image.pngData())),
            (UTType.jpeg, try #require(image.jpegData(compressionQuality: 0.9))),
        ] {
            let provider = MediaDragPayload.clipboardImage(.init(data: bytes, type: type.identifier))
            let original = try #require(UIImage(data: bytes)?.cgImage)
            #expect(provider.canLoadObject(ofClass: UIImage.self))
            let dimensions: [Int] = try await withCheckedThrowingContinuation { continuation in
                _ = provider.loadObject(ofClass: UIImage.self) { object, error in
                    if let decoded = (object as? UIImage)?.cgImage {
                        continuation.resume(returning: [decoded.width, decoded.height])
                    } else {
                        continuation.resume(throwing: error ?? CocoaError(.fileReadCorruptFile))
                    }
                }
            }
            #expect(dimensions == [original.width, original.height])
            #expect(try await fileData(provider, type: type.identifier) == bytes)
            #expect(try await fileData(provider, type: UTType.image.identifier) == bytes)
        }
    }

    @Test func filenamesRemainReadableButCannotEscapeTheExportFolder() {
        #expect(MediaDragPayload.safeName("דוח.pdf", fallback: "File") == "דוח.pdf")
        #expect(MediaDragPayload.safeName("report 2.pdf", fallback: "File") == "report 2.pdf")
        for unsafe in ["", ".", "..", "../escape", "/absolute", "a/b", "a\\\\b", "a\\0b"] {
            #expect(MediaDragPayload.safeName(unsafe, fallback: "File") == "File")
        }
    }

    @Test func photoStreamKeepsExactChunksAndRejectsOverflowWithoutPartialAppend() throws {
        var buffer = PhotoDragBuffer(limit: 7)
        try buffer.append(Data([0, 255, 0]))
        try buffer.append(Data([4, 5, 6, 7]))
        #expect(buffer.data == Data([0, 255, 0, 4, 5, 6, 7]))
        #expect(throws: CocoaError.self) { try buffer.append(Data([8])) }
        #expect(buffer.data == Data([0, 255, 0, 4, 5, 6, 7]))
        var empty = PhotoDragBuffer(limit: 2)
        #expect(throws: CocoaError.self) { try empty.append(Data([1, 2, 3])) }
        #expect(empty.data.isEmpty)
        #expect(PhotoDragBuffer().limit == 20 * 1024 * 1024)
    }

    @Test func photoCancellationBeforeLoadingCompletesExactlyOnce() {
        let state = Mutex((calls: 0, cancelled: false))
        let request = PhotoDragRequest { result in
            state.withLock { state in
                state.calls += 1
                if case .failure(let error) = result { state.cancelled = error is CancellationError }
            }
        }
        request.cancel()
        request.cancel()
        let result = state.withLock { $0 }
        #expect(result.calls == 1)
        #expect(result.cancelled)
    }

    @Test func photoFileLeasePreservesEncodedPNGJPEGHEICAndCleansUpAtRelease() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 16)).image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 16))
        }
        let cgImage = try #require(image.cgImage)
        for type in [UTType.png, .jpeg, .heic] {
            let encoded = NSMutableData()
            let destination = try #require(
                CGImageDestinationCreateWithData(encoded, type.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, cgImage, nil)
            #expect(CGImageDestinationFinalize(destination))
            let bytes = encoded as Data
            let name = "צילום original." + (type.preferredFilenameExtension ?? "img")
            var lease: PhotoDragFile? = try PhotoDragFile(bytes, name: name)
            let url = try #require(lease?.url)
            let directory = try #require(lease?.directory)
            #expect(url.lastPathComponent == name)
            #expect(try Data(contentsOf: url) == bytes)
            lease = nil
            #expect(!FileManager.default.fileExists(atPath: directory.path))
        }
        #expect(throws: CocoaError.self) { try PhotoDragFile(Data([1]), name: "../outside.png") }
        #expect(throws: CocoaError.self) { try PhotoDragFile(Data(), name: "empty.png") }
    }

    private func fileData(_ provider: NSItemProvider, type: String) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                do {
                    guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                    continuation.resume(returning: try Data(contentsOf: url))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func data(_ provider: NSItemProvider, type: String) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }
}
