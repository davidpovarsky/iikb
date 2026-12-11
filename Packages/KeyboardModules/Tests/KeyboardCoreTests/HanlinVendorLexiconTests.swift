import Testing

@testable import KeyboardCore

struct HanlinVendorLexiconTests {
    func packed(_ words: [String]) -> Bytes {
        func u32(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
        let sorted = words.map { Array($0.utf8) }.sorted { $0.lexicographicallyPrecedes($1) }
        var data: [UInt8] = []
        var offsets = [0]
        for i in stride(from: 0, to: sorted.count, by: 32) {
            var previous: [UInt8] = []
            for word in sorted[i..<min(sorted.count, i + 32)] {
                let common = zip(previous, word).prefix { $0.0 == $0.1 }.count
                let suffix = Array(word.dropFirst(common))
                data += [UInt8(common), UInt8(suffix.count)] + suffix
                previous = word
            }
            offsets.append(data.count)
        }
        return Bytes(Array("HEV1".utf8) + u32(sorted.count) + u32(offsets.count - 1) + offsets.flatMap(u32) + data)
    }

    @Test func frontCodedLookup() throws {
        let words =
            ["הרחבות", "רמב״ם", "דלא", "באפליקציה"] + (0..<40).map { "בדיקה" + String(repeating: "א", count: $0 + 1) }
        let index = try #require(HebrewValidityIndex(bytes: packed(words)))
        #expect(index.count == words.count)
        for word in words { #expect(index.contains(word)) }
        #expect(index.contains("רמב\"ם"))
        #expect(index.contains("דְלָא"))
        #expect(!index.contains("שגיאתכתיב"))
        #expect(!index.contains("אפליקצ"))
        #expect(HebrewValidityIndex(bytes: Bytes([1, 2, 3])) == nil)
        #expect(HebrewValidityIndex(bytes: Bytes(Array(packed(words).dropLast()))) == nil)
    }

    @Test func completeIndexCanFillManualPrefixSlotsAcrossBlocks() throws {
        let words =
            (0..<35).map { "אברהם" + String(repeating: "א", count: $0 + 1) }
            + ["השתלשלות", "השתלשלותו", "השתלשלויות", "השתלשלותם", "התרחבות"]
        let index = try #require(HebrewValidityIndex(bytes: packed(words)))
        #expect(index.completions(startingWith: "השתלשל").count == 2)
        #expect(index.completions(startingWith: "השתלשל", limit: 8).count == 4)
        #expect(index.completions(startingWith: "השתלשלות", limit: 8).allSatisfy { $0 != "השתלשלות" })
        #expect(index.completions(startingWith: "אברהם", limit: 100).count == 8)
        #expect(index.completions(startingWith: "ה").isEmpty)
        #expect(index.completions(startingWith: "תתתת").isEmpty)
    }

    @Test func theoreticalWordNotAutoReplaced() throws {
        let index = try #require(HebrewValidityIndex(bytes: packed(["במקומן"])))
        let counts: [(word: String, count: Double)] = [("במקום", 100), ("במקומו", 50)]
        let corrector = Corrector(source: Lexicon(counts: counts), hebrewValidity: index)
        #expect(corrector.correction(for: TypedWord("במקומן", taps: [])) == nil)
        #expect(corrector.snapshot().correction(for: TypedWord("במקומן", taps: [])) == nil)
    }
}
