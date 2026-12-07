/// Ranked corpus continuations in a mapped, immutable index. Each record is UTF-8:
/// context, TAB, next words separated by TAB. Offsets are little-endian UInt32s.
public struct CorpusContextIndex: Sendable {
    public let bytes: Bytes
    public let count: Int
    private let base: Int

    private static func u32(_ bytes: Bytes, _ at: Int) -> Int {
        (0..<4).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
    }

    public init?(bytes: Bytes) {
        guard bytes.count >= 12, Array(bytes[0..<4]) == Array("HXC1".utf8) else { return nil }
        let count = Self.u32(bytes, 4)
        guard count > 0, count <= 1_000_000, 8 + (count + 1) * 4 <= bytes.count else { return nil }
        let base = 8 + (count + 1) * 4
        guard Self.u32(bytes, 8) == 0,
            Self.u32(bytes, 8 + count * 4) == bytes.count - base else { return nil }
        var previous = 0
        for index in 1...count {
            let offset = Self.u32(bytes, 8 + index * 4)
            guard offset > previous, offset <= bytes.count - base else { return nil }
            previous = offset
        }
        self.bytes = bytes
        self.count = count
        self.base = base
    }

    private func record(_ index: Int) -> Range<Int> {
        let start = base + Self.u32(bytes, 8 + index * 4)
        let end = base + Self.u32(bytes, 12 + index * 4)
        return start..<end
    }

    private func compare(_ index: Int, _ key: [UInt8]) -> Int {
        let row = record(index)
        var at = row.lowerBound
        for byte in key {
            guard at < row.upperBound, bytes[at] != 9 else { return -1 }
            if bytes[at] != byte { return bytes[at] < byte ? -1 : 1 }
            at += 1
        }
        return at == row.upperBound || bytes[at] == 9 ? 0 : 1
    }

    /// Lookup normalization is only for Hebrew text. It never changes text inserted into the host.
    public static func normalized(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { (0x05D0...0x05EA).contains($0.value) }) else { return text }
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            let n = scalar.value
            if (0x0591...0x05BD).contains(n) || [0x05BF, 0x05C1, 0x05C2, 0x05C4, 0x05C5, 0x05C7].contains(n) {
                continue
            }
            if n == 0x27 || n == 0x2019 || n == 0x2018 { out.append("׳") }
            else if n == 0x22 || n == 0x201C || n == 0x201D { out.append("״") }
            else { out.append(scalar) }
        }
        return String(out)
    }

    public func predictions(for context: String) -> [String] {
        let key = Array(Self.normalized(context).utf8)
        var lo = 0
        var hi = count
        while lo < hi {
            let mid = (lo + hi) / 2
            if compare(mid, key) < 0 { lo = mid + 1 } else { hi = mid }
        }
        guard lo < count, compare(lo, key) == 0 else { return [] }
        let row = record(lo)
        guard let tab = row.first(where: { bytes[$0] == 9 }) else { return [] }
        return String(decoding: bytes[(tab + 1)..<row.upperBound], as: UTF8.self)
            .split(separator: "\t").map(String.init)
    }
}
