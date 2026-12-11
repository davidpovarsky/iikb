/// Read-only front-coded index of Dicta spellings. The original source tables remain separate;
/// a theoretical spelling is not a frequency or an automatic correction candidate.
/// HEV1: word count, block count, offsets, then blocks of at most 32 prefix-compressed UTF-8 words.
public struct HebrewValidityIndex: Sendable {
    public let bytes: Bytes
    public let count: Int
    private let blocks: Int
    private let base: Int
    private static let blockSize = 32

    private static func u32(_ bytes: Bytes, _ at: Int) -> Int {
        (0..<4).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
    }

    public init?(bytes: Bytes) {
        guard bytes.count >= 20, Array(bytes[0..<4]) == Array("HEV1".utf8) else { return nil }
        let count = Self.u32(bytes, 4)
        let blocks = Self.u32(bytes, 8)
        guard count > 0, count <= 16_000_000, blocks == (count + Self.blockSize - 1) / Self.blockSize,
            12 + (blocks + 1) * 4 <= bytes.count
        else { return nil }
        let base = 12 + (blocks + 1) * 4
        guard Self.u32(bytes, 12) == 0, Self.u32(bytes, 12 + blocks * 4) == bytes.count - base else { return nil }
        var last = 0
        for index in 1...blocks {
            let offset = Self.u32(bytes, 12 + index * 4)
            guard offset > last, offset <= bytes.count - base else { return nil }
            last = offset
        }
        self.bytes = bytes
        self.count = count
        self.blocks = blocks
        self.base = base
    }

    private func bounds(_ block: Int) -> Range<Int> {
        (base + Self.u32(bytes, 12 + block * 4))..<(base + Self.u32(bytes, 16 + block * 4))
    }

    private func read(_ previous: [UInt8], at: inout Int, end: Int) -> [UInt8]? {
        guard at + 2 <= end else { return nil }
        let prefix = Int(bytes[at])
        let length = Int(bytes[at + 1])
        at += 2
        guard prefix <= previous.count, length > 0, at + length <= end else { return nil }
        let result = Array(previous.prefix(prefix)) + Array(bytes[at..<(at + length)])
        at += length
        return result
    }

    public func contains(_ word: String) -> Bool {
        let normalized = CorpusContextIndex.normalized(word)
        let target = Array(normalized.utf8)
        guard !target.isEmpty, target.count <= 192 else { return false }
        // First word of each block is uncompressed. Find the last block whose first word <= target.
        var lo = 0
        var hi = blocks
        while lo < hi {
            let mid = (lo + hi) / 2
            let range = bounds(mid)
            var at = range.lowerBound
            guard let first = read([], at: &at, end: range.upperBound) else { return false }
            if target.lexicographicallyPrecedes(first) { hi = mid } else { lo = mid + 1 }
        }
        guard lo > 0 else { return false }
        let range = bounds(lo - 1)
        var at = range.lowerBound
        var previous: [UInt8] = []
        for _ in 0..<Self.blockSize {
            guard at < range.upperBound, let candidate = read(previous, at: &at, end: range.upperBound) else {
                return false
            }
            if candidate == target { return true }
            if target.lexicographicallyPrecedes(candidate) { return false }
            previous = candidate
        }
        return false
    }

    /// Lookup in the complete sorted index, not an in-memory expansion of millions of spellings.
    /// The caller decides when unranked, theoretical forms may fill empty manual suggestion slots.
    public func completions(startingWith prefix: String, limit: Int = 2) -> [String] {
        let normalized = CorpusContextIndex.normalized(prefix)
        let target = Array(normalized.utf8)
        guard normalized.count >= 4, !target.isEmpty, target.count <= 192, limit > 0 else { return [] }
        let limit = min(limit, 8)
        // Lower bound of the first words of the blocks; a matching prefix may start in the preceding block.
        var lo = 0
        var hi = blocks
        while lo < hi {
            let mid = (lo + hi) / 2
            let range = bounds(mid)
            var at = range.lowerBound
            guard let first = read([], at: &at, end: range.upperBound) else { return [] }
            if first.lexicographicallyPrecedes(target) { lo = mid + 1 } else { hi = mid }
        }
        var result: [String] = []
        // Only the boundary block and the following block are needed for up to eight candidates.
        let firstBlock = max(0, lo - 1)
        for block in firstBlock..<min(blocks, firstBlock + 2) {
            let range = bounds(block)
            var at = range.lowerBound
            var previous: [UInt8] = []
            for _ in 0..<Self.blockSize where at < range.upperBound {
                guard let candidate = read(previous, at: &at, end: range.upperBound) else { return result }
                previous = candidate
                if candidate.lexicographicallyPrecedes(target) { continue }
                guard candidate.starts(with: target) else { return result }
                if candidate.count > target.count {
                    let word = String(decoding: candidate, as: UTF8.self)
                    guard Array(word.utf8) == candidate else { return result }
                    result.append(word)
                    if result.count == limit { return result }
                }
            }
        }
        return result
    }

}
