import Foundation
import Testing

@testable import KeyboardStore

struct ClipboardBackupTests {
    @Test func backupEnumerationLeavesClipboardHistoryPayloadsAndExportsOnDevice() throws {
        let root = URL.temporaryDirectory.appending(path: "clipboard-backup-enumeration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let files = [
            "clipboard/history.json", "clipboard/original.clipboard",
            "clipboard/representations-exports/hash/0/document.pdf", "clipboard/image.png",
            "nested/clipboard/history.json", "settings.json", "clipboards/readme.txt",
        ]
        for name in files {
            let url = root.appending(path: name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("synthetic".utf8).write(to: url)
        }
        let listed = Backup.contents(of: ("group/Library", root))
        #expect(Set(listed.map(\.name)) == ["group/Library/settings.json", "group/Library/clipboards/readme.txt"])
        #expect(Backup.contents(of: ("clipboard", root.appending(path: "clipboard"))).isEmpty)
        #expect(try Data(contentsOf: root.appending(path: "clipboard/original.clipboard")) == Data("synthetic".utf8))
    }
}
