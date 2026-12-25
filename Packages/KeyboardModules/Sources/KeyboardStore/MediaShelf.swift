import Foundation
import UniformTypeIdentifiers

/// Only files explicitly chosen in Niv's native document picker are imported.
nonisolated public struct MediaShelf: Sendable {
    public struct Entry: Codable, Identifiable, Sendable, Equatable {
        public let id: UUID
        public let name: String
        public let type: String
        public let bytes: Int
        public let added: Date
    }

    public enum Failure: Error {
        case unavailable, invalidFile, tooLarge, full, missing
    }

    public static let maximumBytes = 8 * 1024 * 1024
    public static let maximumFiles = 20
    private let folder: URL?

    public init(folder: URL? = AppGroup.library?.appending(path: "media-shelf")) {
        self.folder = folder
    }

    public func entries() -> [Entry] {
        guard let folder,
            let dirs = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        else { return [] }
        return dirs.compactMap { dir in
            guard let id = UUID(uuidString: dir.lastPathComponent),
                let entry = StoredFile<Entry>(dir.appending(path: "entry.json")).read().value,
                entry.id == id, entry.bytes > 0, entry.bytes <= Self.maximumBytes
            else { return nil }
            return entry
        }.sorted { $0.added > $1.added }
    }

    public func availableEntries() -> [Entry] {
        guard let folder else { return [] }
        return entries().filter { entry in
            let file = folder.appending(path: entry.id.uuidString).appending(path: "payload")
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            else { return false }
            return values.isRegularFile == true && values.isSymbolicLink != true && values.fileSize == entry.bytes
        }
    }

    @discardableResult public func add(_ source: URL) throws -> Entry {
        guard let folder else { throw Failure.unavailable }
        guard entries().count < Self.maximumFiles else { throw Failure.full }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<(Data, String), Error>?
        NSFileCoordinator().coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinationError) {
            url in
            result = Result {
                let values = try url.resourceValues(forKeys: [
                    .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentTypeKey,
                ])
                guard values.isRegularFile == true, values.isSymbolicLink != true else { throw Failure.invalidFile }
                guard (values.fileSize ?? 0) <= Self.maximumBytes else { throw Failure.tooLarge }
                // file: user-selected security-scoped source, bounded binary read
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                let data = try input.read(upToCount: Self.maximumBytes + 1) ?? Data()
                guard !data.isEmpty else { throw Failure.invalidFile }
                guard data.count <= Self.maximumBytes else { throw Failure.tooLarge }
                return (data, (values.contentType ?? UTType(filenameExtension: url.pathExtension) ?? .data).identifier)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw Failure.invalidFile }
        let (data, type) = try result.get()
        let entry = Entry(
            id: UUID(), name: source.lastPathComponent, type: type,
            bytes: data.count, added: .now)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var privateFolder = folder
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try privateFolder.setResourceValues(attributes)
        let stage = folder.appending(path: ".stage-" + entry.id.uuidString)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: stage) }
        // file: immutable staged binary payload, atomically written with complete protection
        try data.write(to: stage.appending(path: "payload"), options: [.atomic, .completeFileProtection])
        guard StoredFile<Entry>(stage.appending(path: "entry.json")).save(entry, completeProtection: true)
        else { throw Failure.invalidFile }
        try FileManager.default.moveItem(at: stage, to: folder.appending(path: entry.id.uuidString))
        return entry
    }

    public func data(_ entry: Entry) throws -> Data {
        guard let folder, entries().contains(entry) else { throw Failure.missing }
        let file = folder.appending(path: entry.id.uuidString).appending(path: "payload")
        // file: bounded read of imported immutable binary payload
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        let bytes = try input.read(upToCount: Self.maximumBytes + 1) ?? Data()
        guard bytes.count == entry.bytes else { throw Failure.invalidFile }
        return bytes
    }

    public func remove(_ entry: Entry) throws {
        guard let folder, entries().contains(entry) else { throw Failure.missing }
        try FileManager.default.removeItem(at: folder.appending(path: entry.id.uuidString))
    }
}
