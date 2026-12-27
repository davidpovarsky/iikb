import Foundation
import Testing

@testable import KeyboardStore

struct KeyboardHealthLogTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func line(_ fault: KeyboardHealthLog.Fault?, daysAgo: Double = 0) -> KeyboardHealthLog.Line {
        .init(at: now.addingTimeInterval(-daysAgo * 86_400), text: "made up", fault: fault?.rawValue)
    }

    @Test func countsEachFaultOfTheLastWeek() {
        let lines = [
            line(.stall), line(.stall, daysAgo: 6), line(.stall, daysAgo: 8), line(.lostDictation), line(.other),
        ]
        #expect(KeyboardHealthLog.count(lines, now: now) == [.stall: 2, .lostDictation: 1])
    }

    @Test func aWeekWithNothingToNoticeIsClean() {
        #expect(KeyboardHealthLog.count([], now: now) == [:])
        #expect(KeyboardHealthLog.count([line(.other), line(.stall, daysAgo: 8)], now: now) == [:])
    }

    @Test func linesFromBeforeFaultsWereKeptNeverPassForAClean() throws {
        let old = try JSONDecoder().decode(
            [KeyboardHealthLog.Line].self, from: Data(#"[{"at":800000000,"text":"made up"}]"#.utf8))
        #expect(KeyboardHealthLog.count(old, now: now) == nil)
        #expect(KeyboardHealthLog.count(old + [line(.stall)], now: now) == [.stall: 1])
    }
}
