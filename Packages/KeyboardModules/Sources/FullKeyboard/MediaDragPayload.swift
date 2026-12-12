import Foundation
import KeyboardStore
import Photos
import Synchronization
import UniformTypeIdentifiers

/// A user-initiated drag exposes only the selected item through the system item provider.
enum MediaDragPayload {
    /// A drag owns stable encoded image bytes; it does not forward an expiring clipboard provider.
    static func clipboardImage(_ payload: ClipboardStore.ImagePayload) -> NSItemProvider {
        let provider = NSItemProvider()
        let ext = UTType(payload.type)?.preferredFilenameExtension ?? "img"
        provider.suggestedName = "Image." + ext
        let identifiers =
            payload.type == UTType.image.identifier
            ? [payload.type] : [payload.type, UTType.image.identifier]
        for identifier in identifiers {
            provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                completion(payload.data, nil)
                return nil
            }
        }
        return provider
    }

    static func copied(_ data: Data, type: String, name: String? = nil) -> NSItemProvider {
        let image = UTType(type)?.conforms(to: .image) == true
        let ext = UTType(type)?.preferredFilenameExtension ?? (image ? "img" : "data")
        let fallback = (image ? "Image." : "File.") + ext
        let filename = safeName(name ?? fallback, fallback: fallback)
        let provider = NSItemProvider()
        provider.suggestedName = filename
        let identifiers = image && type != UTType.image.identifier ? [type, UTType.image.identifier] : [type]
        for identifier in identifiers {
            provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
        }
        provider.registerFileRepresentation(forTypeIdentifier: type, fileOptions: [], visibility: .all) {
            completion in
            let progress = Progress(totalUnitCount: 1)
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    guard !progress.isCancelled else { throw CancellationError() }
                    let folder = try temporaryFolder()
                    defer { try? FileManager.default.removeItem(at: folder) }
                    let url = folder.appending(path: filename)
                    // file: this drag's temporary export, removed after the provider completion returns.
                    try data.write(to: url, options: [.atomic, .completeFileProtection])
                    guard !progress.isCancelled else { throw CancellationError() }
                    completion(url, false, nil)
                } catch {
                    completion(nil, false, error)
                }
                progress.completedUnitCount = 1
            }
            return progress
        }
        return provider
    }

    static func file(_ entry: MediaShelf.Entry, shelf: MediaShelf) -> NSItemProvider {
        let provider = NSItemProvider()
        let name = safeName(entry.name, fallback: "File")
        provider.suggestedName = name
        provider.registerFileRepresentation(forTypeIdentifier: entry.type, fileOptions: [], visibility: .all) {
            completion in
            let progress = Progress(totalUnitCount: 1)
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    guard !progress.isCancelled else { throw CancellationError() }
                    let folder = try temporaryFolder()
                    defer { try? FileManager.default.removeItem(at: folder) }
                    let url = folder.appending(path: name)
                    // file: explicitly dragged immutable media shelf payload
                    try shelf.data(entry).write(to: url, options: [.atomic, .completeFileProtection])
                    guard !progress.isCancelled else { throw CancellationError() }
                    completion(url, false, nil)
                } catch {
                    completion(nil, false, error)
                }
                progress.completedUnitCount = 1
            }
            return progress
        }
        provider.registerDataRepresentation(forTypeIdentifier: entry.type, visibility: .all) { completion in
            let progress = Progress(totalUnitCount: 1)
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    guard !progress.isCancelled else { throw CancellationError() }
                    let data = try shelf.data(entry)
                    guard !progress.isCancelled else { throw CancellationError() }
                    completion(data, nil)
                } catch {
                    completion(nil, error)
                }
                progress.completedUnitCount = 1
            }
            return progress
        }
        return provider
    }

    nonisolated static let maximumPhotoBytes = 20 * 1024 * 1024

    static func photo(_ asset: PHAsset, canLoad: @escaping @MainActor @Sendable () -> Bool) -> NSItemProvider? {
        guard canLoad() else { return nil }
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard access == .authorized || access == .limited else { return nil }
        let resources = PHAssetResource.assetResources(for: asset)
        guard
            let resource = resources.first(where: { $0.type == .fullSizePhoto && $0.contentType.conforms(to: .image) })
                ?? resources.first(where: { $0.type == .photo && $0.contentType.conforms(to: .image) })
        else { return nil }
        if #available(iOS 27.0, macOS 27.0, *), let size = resource.dataSize,
            size <= 0 || size > maximumPhotoBytes
        {
            return nil
        }
        let type = resource.contentType
        let identifier = type.identifier
        let fallback = "Photo." + (type.preferredFilenameExtension ?? "img")
        let filename = photoFilename(resource)
        let name = safeName(filename ?? fallback, fallback: fallback)
        let source = PhotoDragSource(
            asset: asset.localIdentifier, modified: asset.modificationDate, kind: resource.type.rawValue,
            type: identifier, filename: filename, name: name, canLoad: canLoad)
        let provider = NSItemProvider()
        provider.suggestedName = name
        let identifiers = identifier == UTType.image.identifier ? [identifier] : [identifier, UTType.image.identifier]
        for identifier in identifiers {
            provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                let progress = Progress(totalUnitCount: 1)
                Task { @MainActor in
                    defer { progress.completedUnitCount = 1 }
                    do {
                        let data = try await source.data(progress: progress)
                        try source.validate(progress: progress)
                        completion(data, nil)
                    } catch {
                        completion(nil, error)
                    }
                }
                return progress
            }
            provider.registerFileRepresentation(forTypeIdentifier: identifier, fileOptions: [], visibility: .all) {
                completion in
                let progress = Progress(totalUnitCount: 1)
                Task { @MainActor in
                    defer { progress.completedUnitCount = 1 }
                    do {
                        let file = try await source.file(progress: progress)
                        try source.validate(progress: progress)
                        completion(file.url, false, nil)
                        withExtendedLifetime(file) {}
                    } catch {
                        completion(nil, false, error)
                    }
                }
                return progress
            }
        }
        return provider
    }

    fileprivate static func photoFilename(_ resource: PHAssetResource) -> String? {
        if #available(iOS 27.0, macOS 27.0, *) {
            return resource.filename
        } else {
            return resource.originalFilename
        }
    }

    nonisolated static func safeName(_ name: String, fallback: String) -> String {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\\"),
            !name.contains("\0")
        else { return fallback }
        return name
    }

    nonisolated private static func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "NivDrag-" + UUID().uuidString)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false,
            attributes: [.protectionKey: FileProtectionType.complete])
        return folder
    }
}

@MainActor
private final class PhotoDragSource {
    private struct Waiting {
        let progress: Progress
        let result: CheckedContinuation<Data, any Error>
    }

    private let asset: String
    private let modified: Date?
    private let kind: Int
    private let type: String
    private let filename: String?
    private let name: String
    private let canLoad: @MainActor @Sendable () -> Bool
    private var cached: Data?
    private var fileTask: (id: UUID, task: Task<PhotoDragFile, any Error>)?
    private var reading: (id: UUID, request: PhotoDragRequest)?
    private var waiting: [UUID: Waiting] = [:]

    init(
        asset: String, modified: Date?, kind: Int, type: String, filename: String?, name: String,
        canLoad: @escaping @MainActor @Sendable () -> Bool
    ) {
        self.asset = asset
        self.modified = modified
        self.kind = kind
        self.type = type
        self.filename = filename
        self.name = name
        self.canLoad = canLoad
    }

    private func resource() throws -> PHAssetResource {
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard canLoad(), access == .authorized || access == .limited,
            let selected = PHAsset.fetchAssets(withLocalIdentifiers: [asset], options: nil).firstObject,
            selected.modificationDate == modified,
            let resource = PHAssetResource.assetResources(for: selected).first(where: {
                $0.type.rawValue == kind && $0.contentType.identifier == type
                    && MediaDragPayload.photoFilename($0) == filename
            })
        else { throw CocoaError(.fileReadNoPermission) }
        if #available(iOS 27.0, macOS 27.0, *), let size = resource.dataSize,
            size <= 0 || size > MediaDragPayload.maximumPhotoBytes
        {
            throw CocoaError(.fileReadTooLarge)
        }
        return resource
    }

    func data(progress: Progress) async throws -> Data {
        guard !progress.isCancelled else { throw CancellationError() }
        let selected: PHAssetResource
        do {
            selected = try resource()
        } catch {
            cached = nil
            fileTask?.task.cancel()
            fileTask = nil
            throw error
        }
        if let cached { return cached }
        guard waiting.count < 4 else { throw CocoaError(.fileReadUnknown) }
        let bytes: Data = try await withCheckedThrowingContinuation { done in
            let id = UUID()
            waiting[id] = Waiting(progress: progress, result: done)
            progress.cancellationHandler = { [weak self] in
                Task { @MainActor in self?.cancel(id) }
            }
            guard !progress.isCancelled else { return cancel(id) }
            guard reading == nil else { return }
            let batch = UUID()
            let request = PhotoDragRequest { [weak self] result in
                Task { @MainActor in self?.finished(result, batch: batch) }
            }
            reading = (batch, request)
            request.start(selected)
        }
        try validate(progress: progress)
        return bytes
    }

    func file(progress: Progress) async throws -> PhotoDragFile {
        let bytes = try await data(progress: progress)
        if fileTask == nil {
            let name = name
            fileTask = (
                UUID(),
                Task.detached(priority: .userInitiated) {
                    try Task.checkCancellation()
                    let file = try PhotoDragFile(bytes, name: name)
                    try Task.checkCancellation()
                    return file
                }
            )
        }
        guard let task = fileTask else { throw CocoaError(.fileReadUnknown) }
        let file: PhotoDragFile
        do {
            file = try await task.task.value
        } catch {
            if fileTask?.id == task.id { fileTask = nil }
            throw error
        }
        try validate(progress: progress)
        return file
    }

    func validate(progress: Progress) throws {
        guard !progress.isCancelled else { throw CancellationError() }
        do {
            _ = try resource()
        } catch {
            cached = nil
            fileTask?.task.cancel()
            fileTask = nil
            throw error
        }
    }

    private func cancel(_ id: UUID) {
        guard let reader = waiting.removeValue(forKey: id) else { return }
        reader.progress.cancellationHandler = nil
        reader.result.resume(throwing: CancellationError())
        if waiting.isEmpty {
            let request = reading?.request
            reading = nil
            request?.cancel()
        }
    }

    private func finished(_ result: Result<Data, any Error>, batch: UUID) {
        guard reading?.id == batch else { return }
        reading = nil
        let readers = waiting
        waiting.removeAll()
        let checked: Result<Data, any Error>
        do {
            _ = try resource()
            checked = result
        } catch {
            checked = .failure(error)
        }
        if case .success(let bytes) = checked, readers.values.contains(where: { !$0.progress.isCancelled }) {
            cached = bytes
        }
        for reader in readers.values {
            reader.progress.cancellationHandler = nil
            if reader.progress.isCancelled {
                reader.result.resume(throwing: CancellationError())
            } else {
                reader.result.resume(with: checked)
            }
        }
    }
}

nonisolated struct PhotoDragBuffer {
    let limit: Int
    private(set) var data = Data()

    init(limit: Int = MediaDragPayload.maximumPhotoBytes) { self.limit = limit }

    mutating func append(_ chunk: Data) throws {
        guard data.count <= limit, chunk.count <= limit - data.count else { throw CocoaError(.fileReadTooLarge) }
        data.append(chunk)
    }
}

nonisolated final class PhotoDragRequest: Sendable {
    private struct State {
        var buffer = PhotoDragBuffer()
        var request: PHAssetResourceDataRequestID?
        var failure: (any Error)?
        var finished = false
        var stopped = false
    }

    private let state = Mutex(State())
    private let completion: @Sendable (Result<Data, any Error>) -> Void

    init(completion: @escaping @Sendable (Result<Data, any Error>) -> Void) {
        self.completion = completion
    }

    func start(_ resource: PHAssetResource) {
        guard state.withLock({ !$0.finished }) else { return }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        let id = PHAssetResourceManager.default().requestData(
            for: resource, options: options,
            dataReceivedHandler: { [self] chunk in
                let error: (any Error)? = state.withLock { state in
                    guard !state.finished, state.failure == nil else { return nil }
                    do {
                        try state.buffer.append(chunk)
                        return nil
                    } catch {
                        state.failure = error
                        return error
                    }
                }
                if let error { finish(error, stop: true) }
            },
            completionHandler: { [self] error in finish(error, stop: false) })
        let stopped = state.withLock { state in
            state.request = id
            return state.stopped
        }
        if stopped { PHAssetResourceManager.default().cancelDataRequest(id) }
    }

    func cancel() { finish(CancellationError(), stop: true) }

    private func finish(_ error: (any Error)?, stop: Bool) {
        let finished: (Result<Data, any Error>, PHAssetResourceDataRequestID?)? = state.withLock { state in
            guard !state.finished else { return nil }
            state.finished = true
            state.stopped = stop || state.failure != nil
            let result: Result<Data, any Error>
            if let error = state.failure ?? error {
                result = .failure(error)
            } else if state.buffer.data.isEmpty {
                result = .failure(CocoaError(.fileReadCorruptFile))
            } else {
                result = .success(state.buffer.data)
            }
            state.buffer = PhotoDragBuffer()
            return (result, state.stopped ? state.request : nil)
        }
        guard let finished else { return }
        if let request = finished.1 { PHAssetResourceManager.default().cancelDataRequest(request) }
        completion(finished.0)
    }
}

nonisolated final class PhotoDragFile: Sendable {
    let directory: URL
    let url: URL

    init(_ data: Data, name: String) throws {
        guard !data.isEmpty, data.count <= MediaDragPayload.maximumPhotoBytes,
            MediaDragPayload.safeName(name, fallback: "") == name, !name.isEmpty
        else { throw CocoaError(.fileWriteInvalidFileName) }
        directory = URL.temporaryDirectory.appending(path: "NivPhotoDrag-" + UUID().uuidString)
        url = directory.appending(path: name)
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false,
                attributes: [.protectionKey: FileProtectionType.complete])
            // file: this photo provider's bounded temporary export, removed when the provider releases it.
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}
