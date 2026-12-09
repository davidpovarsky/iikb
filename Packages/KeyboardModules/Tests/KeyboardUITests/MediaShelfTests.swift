import Foundation
import KeyboardStore
import Testing

struct MediaShelfTests {
    @Test func explicitImportKeepsOriginalBytesAndNameAndCanBeRemoved() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "report.pdf")
        let bytes = Data("%PDF-test-content".utf8)
        try bytes.write(to: file)
        let shelf = MediaShelf(folder: root.appending(path: "shelf"))
        #expect(shelf.entries().isEmpty)
        let entry = try shelf.add(file)
        #expect(entry.name == "report.pdf")
        #expect(entry.bytes == bytes.count)
        #expect(entry.type == "com.adobe.pdf")
        #expect(try shelf.data(entry) == bytes)
        #expect(shelf.entries() == [entry])
        try shelf.remove(entry)
        #expect(shelf.entries().isEmpty)
        #expect(throws: MediaShelf.Failure.self) { try shelf.data(entry) }
    }

    @Test func rejectsDirectoriesEmptyAndOverLimitWithoutCreatingAnEntry() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let shelf = MediaShelf(folder: root.appending(path: "shelf"))
        let empty = root.appending(path: "empty.txt")
        try Data().write(to: empty)
        let large = root.appending(path: "large.bin")
        try Data(count: MediaShelf.maximumBytes + 1).write(to: large)
        #expect(throws: MediaShelf.Failure.self) { try shelf.add(root) }
        #expect(throws: MediaShelf.Failure.self) { try shelf.add(empty) }
        #expect(throws: MediaShelf.Failure.self) { try shelf.add(large) }
        #expect(shelf.entries().isEmpty)
    }

    @Test func sameNamedFilesDoNotOverwriteEachOther() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "file.txt")
        let shelf = MediaShelf(folder: root.appending(path: "shelf"))
        try Data("first".utf8).write(to: file)
        let first = try shelf.add(file)
        try Data("second".utf8).write(to: file)
        let second = try shelf.add(file)
        #expect(first.id != second.id)
        #expect(try shelf.data(first) == Data("first".utf8))
        #expect(try shelf.data(second) == Data("second".utf8))
    }

    @Test func unavailableAppGroupDoesNotSilentlySaveElsewhere() throws {
        let shelf = MediaShelf(folder: nil)
        #expect(shelf.entries().isEmpty)
        #expect(throws: MediaShelf.Failure.self) { try shelf.add(URL.temporaryDirectory) }
    }
}
