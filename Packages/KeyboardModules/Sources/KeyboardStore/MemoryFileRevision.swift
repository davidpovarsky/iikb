import Foundation

nonisolated struct MemoryFileRevision: Equatable {
    private let modified: Date
    private let number: UInt64?

    init?(_ url: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)),
            let date = attributes[.modificationDate] as? Date
        else { return nil }
        modified = date
        number = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
    }

    func reset<Value>(_ file: StoredFile<Value>, to empty: Value) -> MemoryFileRevision? {
        guard MemoryFileRevision(file.url) == self else { return self }
        // WARNING: A full disk can prevent atomic replacement even when the old file can still be removed.
        if !file.save(empty), MemoryFileRevision(file.url) == self { file.remove() }
        return MemoryFileRevision(file.url)
    }
}
