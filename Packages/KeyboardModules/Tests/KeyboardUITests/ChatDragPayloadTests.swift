import Foundation
import ImageIO
import KeyboardStore
import KeyboardUI
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import FullKeyboard

@MainActor
struct ChatDragPayloadTests {
    @Test func originalFileNameTypeAndBytesSurviveEveryRepresentation() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "דוח original.pdf")
        let original = Data("%PDF-1.7\nSelected original\n%%EOF".utf8)
        try original.write(to: url)
        let file = ChatFile(name: url.lastPathComponent, url: url, type: "application/pdf")
        var request = URLRequest(url: url)
        request.setValue("Bearer synthetic-test-only", forHTTPHeaderField: "Authorization")
        let candidate = ChatDragPayload.file(file, request: request, allowed: { true })
        let provider = try #require(candidate)
        #expect(provider.suggestedName == file.name)
        #expect(provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier))
        #expect(!provider.hasItemConformingToTypeIdentifier(UTType.url.identifier))
        #expect(!provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
        #expect(try await data(provider, type: UTType.pdf.identifier) == original)
        try Data("A later file at the same URL".utf8).write(to: url)
        #expect(try await fileData(provider, type: UTType.pdf.identifier) == original)
        #expect(try await data(provider, type: UTType.pdf.identifier) == original)
        #expect(try Data(contentsOf: url) != original)
    }

    @Test func imageDataAndFileReceiversGetTheOriginalEncodedImage() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 48)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 48))
        }
        for (type, bytes) in [
            (UTType.png, try #require(image.pngData())),
            (UTType.jpeg, try #require(image.jpegData(compressionQuality: 0.8))),
        ] {
            let url = folder.appending(path: "צילום original." + (type.preferredFilenameExtension ?? "img"))
            try bytes.write(to: url)
            let candidate = ChatDragPayload.file(
                ChatFile(name: url.lastPathComponent, url: url, type: type.preferredMIMEType),
                request: URLRequest(url: url), allowed: { true })
            let provider = try #require(candidate)
            for identifier in [type.identifier, UTType.image.identifier] {
                #expect(provider.hasItemConformingToTypeIdentifier(identifier))
                #expect(try await data(provider, type: identifier) == bytes)
                #expect(try await fileData(provider, type: identifier) == bytes)
            }
            #expect(try Data(contentsOf: url) == bytes)
        }
    }

    @Test func aRevokedSelectionCannotExportEvenPreparedBytes() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "selected.txt")
        let bytes = Data("Selected chat text".utf8)
        try bytes.write(to: url)
        var allowed = true
        let candidate = ChatDragPayload.file(
            ChatFile(name: url.lastPathComponent, url: url), request: URLRequest(url: url), allowed: { allowed })
        let provider = try #require(candidate)
        #expect(try await data(provider, type: UTType.plainText.identifier) == bytes)
        allowed = false
        await #expect(throws: (any Error).self) { try await fileData(provider, type: UTType.plainText.identifier) }
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func gifDragKeepsEveryEncodedFrame() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoded = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(encoded, UTType.gif.identifier as CFString, 2, nil))
        for color in [UIColor.systemRed, UIColor.systemBlue] {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
            }
            CGImageDestinationAddImage(
                destination, try #require(image.cgImage),
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        try #require(CGImageDestinationFinalize(destination))
        let bytes = encoded as Data
        let url = folder.appending(path: "animated original.gif")
        try bytes.write(to: url)
        let candidate = ChatDragPayload.file(
            ChatFile(name: url.lastPathComponent, url: url, type: "image/gif"), request: URLRequest(url: url),
            allowed: { true })
        let provider = try #require(candidate)
        #expect(try await data(provider, type: UTType.gif.identifier) == bytes)
        let dropped = try await fileData(provider, type: UTType.gif.identifier)
        #expect(dropped == bytes)
        let image = try #require(CGImageSourceCreateWithData(dropped as CFData, nil))
        #expect(CGImageSourceGetCount(image) == 2)
    }

    @Test func aRemovedAttachmentFailsWithoutCreatingAReplacement() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "removed.pdf")
        try Data("%PDF-1.7\nRemoved selection\n%%EOF".utf8).write(to: url)
        let candidate = ChatDragPayload.file(
            ChatFile(name: url.lastPathComponent, url: url), request: URLRequest(url: url), allowed: { true })
        let provider = try #require(candidate)
        try FileManager.default.removeItem(at: url)
        await #expect(throws: (any Error).self) { try await fileData(provider, type: UTType.pdf.identifier) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func sizeLimitAcceptsTheBoundaryAndRejectsTheWholeOverflow() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "bounded.bin")
        let bytes = Data(repeating: 0xa5, count: ClipboardStore.maximumRepresentationBytes)
        try bytes.write(to: url)
        let file = ChatFile(name: url.lastPathComponent, url: url, type: "application/octet-stream")
        let boundaryCandidate = ChatDragPayload.file(file, request: URLRequest(url: url), allowed: { true })
        let boundary = try #require(boundaryCandidate)
        #expect(try await data(boundary, type: UTType.data.identifier) == bytes)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0xff]))
        try handle.close()
        let overflowCandidate = ChatDragPayload.file(file, request: URLRequest(url: url), allowed: { true })
        let overflow = try #require(overflowCandidate)
        await #expect(throws: (any Error).self) { try await data(overflow, type: UTType.data.identifier) }
        await #expect(throws: (any Error).self) { try await fileData(overflow, type: UTType.data.identifier) }
        // file: verify all bytes of the temporary fixture after both rejected exports
        let remaining = try Data(contentsOf: url)
        #expect(remaining.count == bytes.count + 1)
        #expect(remaining.dropLast() == bytes)
        #expect(remaining.last == 0xff)
    }

    @Test func cancellationDoesNotPublishOrRemoveTheSelectedFile() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "cancelled.pdf")
        let bytes = Data("%PDF-1.7\nKeep the source\n%%EOF".utf8)
        try bytes.write(to: url)
        let candidate = ChatDragPayload.file(
            ChatFile(name: url.lastPathComponent, url: url), request: URLRequest(url: url), allowed: { true })
        let provider = try #require(candidate)
        await #expect(throws: (any Error).self) {
            let _: Data = try await withCheckedThrowingContinuation { continuation in
                let progress = provider.loadDataRepresentation(forTypeIdentifier: UTType.pdf.identifier) {
                    data, error in
                    if let data {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: error ?? CocoaError(.userCancelled))
                    }
                }
                progress.cancel()
            }
        }
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func unsafeFilenameCannotEscapeAndAnUnrelatedRequestIsRejected() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "original.pdf")
        let bytes = Data("%PDF-1.7\nOnly the selected file\n%%EOF".utf8)
        try bytes.write(to: url)
        let file = ChatFile(name: "../escape.pdf", url: url, type: "application/pdf")
        let candidate = ChatDragPayload.file(file, request: URLRequest(url: url), allowed: { true })
        let provider = try #require(candidate)
        #expect(provider.suggestedName == "File.pdf")
        #expect(try await fileData(provider, type: UTType.pdf.identifier) == bytes)
        #expect(
            ChatDragPayload.file(
                file, request: URLRequest(url: folder.appending(path: "other.pdf")), allowed: { true }) == nil)
    }

    private func temporaryFolder() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "NivChatDragTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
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
}
