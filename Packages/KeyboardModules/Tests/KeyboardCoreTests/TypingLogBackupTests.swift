import Foundation
import Testing

struct TypingLogBackupTests {
    @Test func manualBackupExcludesTypingLogsBeforeDeviceCopy() throws {
        let root = URL(filePath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent()
            .appending(path: "../../../..").standardized
        let script = try String(contentsOf: root.appending(path: "scripts/backup"), encoding: .utf8)
        let lines = script.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let copies = lines.indices.filter { lines[$0].hasPrefix("copy appGroupDataContainer ") }
        #expect(copies.count == 1)
        let copy = try #require(copies.first)
        #expect(lines[copy].contains(#""Library/$name""#))
        let loop = try #require(
            lines[..<copy].lastIndex { $0.hasPrefix("for name in $(list Library appGroupDataContainer ") })
        #expect(lines[loop..<copy].contains { $0.contains("SessionLogs") && $0.contains("continue") })
    }
}
