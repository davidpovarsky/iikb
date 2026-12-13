import Foundation
import KeyboardStore
import KeyboardUI
import UniformTypeIdentifiers

/// Original chat attachments, frozen to the selected file and account for one explicit drag.
enum ChatDragPayload {
    static func file(
        _ file: ChatFile, request: URLRequest, allowed: @escaping @MainActor @Sendable () -> Bool
    ) -> NSItemProvider? {
        guard request.url == file.url,
            file.url.isFileURL || ["https", "http"].contains(file.url.scheme?.lowercased() ?? "")
        else { return nil }
        let type =
            file.type.flatMap { UTType(mimeType: $0) }
            ?? UTType(filenameExtension: (file.name as NSString).pathExtension) ?? .data
        let fallback = "File." + (type.preferredFilenameExtension ?? "data")
        let name = MediaDragPayload.safeName(file.name, fallback: fallback)
        let source = Source(request: request, allowed: allowed)
        let provider = NSItemProvider()
        provider.suggestedName = name
        let identifiers =
            type.conforms(to: .image) && type != .image
            ? [type.identifier, UTType.image.identifier] : [type.identifier]
        for identifier in identifiers {
            provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                load(source) { data, _ in
                    completion(data, nil)
                } failed: {
                    completion(nil, $0)
                }
            }
            provider.registerFileRepresentation(forTypeIdentifier: identifier, fileOptions: [], visibility: .all) {
                completion in
                load(source) { data, progress in
                    let folder = FileManager.default.temporaryDirectory.appending(
                        path: "NivChatDrag-" + UUID().uuidString)
                    // file: one temporary export, owned only by this item-provider callback
                    try FileManager.default.createDirectory(
                        at: folder, withIntermediateDirectories: false,
                        attributes: [.protectionKey: FileProtectionType.complete])
                    // file: remove only this callback's export after the receiver has copied it
                    defer { try? FileManager.default.removeItem(at: folder) }
                    let url = folder.appending(path: name)
                    // file: original selected attachment bytes, never a decoded preview
                    try data.write(to: url, options: [.atomic, .completeFileProtection])
                    guard !progress.isCancelled else { throw CancellationError() }
                    completion(url, false, nil)
                } failed: {
                    completion(nil, false, $0)
                }
            }
        }
        return provider
    }

    nonisolated private static func load(
        _ source: Source, perform: @escaping @Sendable (Data, Progress) throws -> Void,
        failed: @escaping @Sendable (any Error) -> Void
    ) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        let task = Task.detached {
            defer { progress.completedUnitCount = 1 }
            do {
                try Task.checkCancellation()
                let data = try await source.data()
                guard !progress.isCancelled else { throw CancellationError() }
                try perform(data, progress)
            } catch {
                failed(error)
            }
        }
        progress.cancellationHandler = {
            task.cancel()
            Task { await source.cancel() }
        }
        return progress
    }

    private actor Source {
        let request: URLRequest
        let allowed: @MainActor @Sendable () -> Bool
        var prepared: Task<Data, any Error>?
        var cancelled = false

        init(request: URLRequest, allowed: @escaping @MainActor @Sendable () -> Bool) {
            self.request = request
            self.allowed = allowed
        }

        deinit { prepared?.cancel() }

        func data() async throws -> Data {
            guard await allowed(), !cancelled else { throw CocoaError(.fileReadNoPermission) }
            try Task.checkCancellation()
            let task: Task<Data, any Error>
            if let prepared {
                task = prepared
            } else {
                task = Task { [request] in try await ChatDragPayload.read(request) }
                prepared = task
            }
            let data = try await task.value
            guard await allowed(), !cancelled else { throw CocoaError(.fileReadNoPermission) }
            try Task.checkCancellation()
            return data
        }

        func cancel() {
            cancelled = true
            prepared?.cancel()
        }
    }

    @concurrent nonisolated private static func read(_ request: URLRequest) async throws -> Data {
        guard let url = request.url else { throw CocoaError(.fileReadUnsupportedScheme) }
        let limit = ClipboardStore.maximumRepresentationBytes
        var result = Data()
        if url.isFileURL {
            // file: inspect only the explicitly selected local attachment before its bounded read
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, let size = values.fileSize, size <= limit else {
                throw CocoaError(.fileReadTooLarge)
            }
            // file: bounded original bytes of the explicitly dragged attachment
            let handle = try FileHandle(forReadingFrom: url)
            // file: release this attachment's read handle on every exit
            defer { try? handle.close() }
            while true {
                try Task.checkCancellation()
                // file: read at most one chunk plus the overflow byte, with no unbounded Data(contentsOf:)
                guard let chunk = try handle.read(upToCount: min(64 * 1024, limit - result.count + 1)), !chunk.isEmpty
                else { break }
                guard chunk.count <= limit - result.count else { throw CocoaError(.fileReadTooLarge) }
                result.append(chunk)
            }
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            // timer: source answer, bounded while a selected attachment is being transferred
            configuration.timeoutIntervalForRequest = 30
            // timer: source answer, bounds the whole transfer even if the server keeps sending
            configuration.timeoutIntervalForResource = 60
            configuration.httpCookieStorage = nil
            configuration.urlCredentialStorage = nil
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            let (bytes, response) = try await session.bytes(for: request)
            guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
                throw URLError(.badServerResponse)
            }
            guard response.expectedContentLength <= Int64(limit) else { throw CocoaError(.fileReadTooLarge) }
            for try await byte in bytes {
                try Task.checkCancellation()
                guard result.count < limit else { throw CocoaError(.fileReadTooLarge) }
                result.append(byte)
            }
        }
        try Task.checkCancellation()
        return result
    }
}
