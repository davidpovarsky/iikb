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
        let rule = try #require(
            lines[loop..<copy].first { $0.hasPrefix("case $name in (") && $0.contains(") continue") })
        let patterns = rule.dropFirst("case $name in (".count).prefix { $0 != ")" }.split(separator: "|")
        func skipped(_ name: String) -> Bool {
            patterns.contains { fnmatch(String($0), name, 0) == 0 }
        }
        for name in ["SessionLogs", ".session-log-consent", ".session-log.lock", ".session-log.writer"] {
            #expect(skipped(name))
        }
        #expect(!skipped("Preferences"))
        #expect(!skipped("touches.json"))
    }
}
