import Foundation
import KeyboardStore
import Photos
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

    static func photo(_ asset: PHAsset) -> NSItemProvider? {
        let resources = PHAssetResource.assetResources(for: asset)
        guard
            let resource = resources.first(where: { $0.type == .fullSizePhoto && $0.contentType.conforms(to: .image) })
                ?? resources.first(where: { $0.type == .photo && $0.contentType.conforms(to: .image) })
        else { return nil }
        let type = resource.contentType
        let assetID = asset.localIdentifier
        let resourceKind = resource.type.rawValue
        let identifier = type.identifier
        let fallback = "Photo." + (type.preferredFilenameExtension ?? "img")
        let filename: String?
        if #available(iOS 27.0, macOS 27.0, *) { filename = resource.filename } else { filename = nil }
        let name = safeName(filename ?? fallback, fallback: fallback)
        let provider = NSItemProvider()
        provider.suggestedName = name
        provider.registerFileRepresentation(forTypeIdentifier: identifier, fileOptions: [], visibility: .all) {
            completion in
            let progress = Progress(totalUnitCount: 1)
            Task { @MainActor in
                do {
                    guard !progress.isCancelled else { throw CancellationError() }
                    let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                    guard access == .authorized || access == .limited,
                        let selected = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject,
                        let resource = PHAssetResource.assetResources(for: selected).first(where: {
                            $0.type.rawValue == resourceKind && $0.contentType.identifier == identifier
                        })
                    else { throw CocoaError(.fileReadNoPermission) }
                    let folder = try temporaryFolder()
                    let url = folder.appending(path: name)
                    let options = PHAssetResourceRequestOptions()
                    options.isNetworkAccessAllowed = true
                    // Stream the selected representation to disk: no full-size image decode in the keyboard.
                    PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                        defer {
                            try? FileManager.default.removeItem(at: folder)
                            progress.completedUnitCount = 1
                        }
                        if let error {
                            completion(nil, false, error)
                        } else if progress.isCancelled {
                            completion(nil, false, CancellationError())
                        } else {
                            completion(url, false, nil)
                        }
                    }
                } catch {
                    completion(nil, false, error)
                    progress.completedUnitCount = 1
                }
            }
            return progress
        }
        return provider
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
