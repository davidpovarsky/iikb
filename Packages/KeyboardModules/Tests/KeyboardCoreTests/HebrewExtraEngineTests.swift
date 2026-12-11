import Testing

@testable import KeyboardCore

struct HebrewExtraEngineTests {
    private func append(_ n: UInt32, to bytes: inout [UInt8]) {
        for i in 0..<4 { bytes.append(UInt8(truncatingIfNeeded: n >> (8 * i))) }
    }

    @Test func mappedDeleteIndexUsesLengthAndBounds() throws {
        let term = "מקלדת"
        let input = "מקלדט"
        let key = HebrewDeleteIndex.key("מקלד", length: term.count)
        var bytes = Array("NSS1".utf8)
        append(1, to: &bytes)
        append(1, to: &bytes)
        append(UInt32(4 + term.utf8.count), to: &bytes)
        append(0, to: &bytes)
        append(UInt32(4 + term.utf8.count), to: &bytes)
        append(key, to: &bytes)
        append(0, to: &bytes)
        append(42, to: &bytes)
        bytes += term.utf8
        let index = try #require(HebrewDeleteIndex(bytes: Bytes(bytes)))
        #expect(index.wordCount == 1)
        #expect(index.terms(for: input).map(\.word) == [term])
        #expect(index.terms(for: input).first?.frequency == 42)
        #expect(index.terms(for: "א").isEmpty)
        #expect(index.terms(for: "hello").isEmpty)
        #expect(HebrewDeleteIndex(bytes: Bytes(Array(bytes.dropLast()))) == nil)
    }
}
