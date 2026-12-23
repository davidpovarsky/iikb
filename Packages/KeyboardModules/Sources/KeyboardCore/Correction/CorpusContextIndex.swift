/// Ranked corpus continuations in a mapped, immutable index. Each record is UTF-8:
/// HXC1: context, TAB, next words. HXC2: domain|context, TAB, support, types, word/count pairs;
/// @domain metadata stores token totals. Offsets are little-endian UInt32s.
public struct CorpusContextIndex: Sendable {
    public let bytes: Bytes
    public let count: Int
    private let base: Int
    public let isWeighted: Bool
    private let acceptsLegacyGeresh: Bool

    private static func u32(_ bytes: Bytes, _ at: Int) -> Int {
        (0..<4).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
    }

    public init?(bytes: Bytes, acceptsLegacyGeresh: Bool = false) {
        guard bytes.count >= 12 else { return nil }
        let header = Array(bytes[0..<4])
        guard header == Array("HXC1".utf8) || header == Array("HXC2".utf8) else { return nil }
        isWeighted = header == Array("HXC2".utf8)
        self.acceptsLegacyGeresh = isWeighted && acceptsLegacyGeresh
        let count = Self.u32(bytes, 4)
        guard count > 0, count <= 1_000_000, 8 + (count + 1) * 4 <= bytes.count else { return nil }
        let base = 8 + (count + 1) * 4
        guard Self.u32(bytes, 8) == 0,
            Self.u32(bytes, 8 + count * 4) == bytes.count - base
        else { return nil }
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
            if n == 0x27 || n == 0x2019 || n == 0x2018 {
                out.append("׳")
            } else if n == 0x22 || n == 0x201C || n == 0x201D {
                out.append("״")
            } else {
                out.append(scalar)
            }
        }
        return String(out)
    }

    private func lookup(_ key: [UInt8]) -> Range<Int>? {
        var lo = 0
        var hi = count
        while lo < hi {
            let mid = (lo + hi) / 2
            if compare(mid, key) < 0 { lo = mid + 1 } else { hi = mid }
        }
        guard lo < count, compare(lo, key) == 0 else { return nil }
        return record(lo)
    }

    /// `he-context-v3` keeps some older keys with an apostrophe for the final geresh, while lookups are normalized to the
    /// geresh; without this those words get no context.
    private func legacyRow(for key: String) -> Range<Int>? {
        guard acceptsLegacyGeresh, key.unicodeScalars.contains("׳"),
            let separator = key.firstIndex(of: "|"),
            ["modern", "torah", "aramaic"].contains(String(key[..<separator]))
        else { return nil }
        let context = key[key.index(after: separator)...]
        let words = context.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: false)
        guard words.count <= 3, words.allSatisfy({ !$0.isEmpty && !$0.contains("|") }) else { return nil }
        let positions = words.indices.filter { index in
            let scalars = words[index].unicodeScalars
            guard scalars.last == "׳", let previous = scalars.dropLast().last else { return false }
            return (0x05D0...0x05EA).contains(previous.value)
        }
        for mask in 1..<(1 << positions.count) {
            var variant = words
            for (bit, index) in positions.enumerated() where mask & (1 << bit) != 0 {
                variant[index].removeLast()
                variant[index].append("'")
            }
            let alternate = String(key[...separator]) + variant.joined(separator: " ")
            if let row = lookup(Array(alternate.utf8)) { return row }
        }
        return nil
    }

    private func fields(for context: String) -> [String] {
        let key = Self.normalized(context)
        guard let row = lookup(Array(key.utf8)) ?? legacyRow(for: key) else { return [] }
        guard let tab = row.first(where: { bytes[$0] == 9 }) else { return [] }
        return String(decoding: bytes[(tab + 1)..<row.upperBound], as: UTF8.self)
            .split(separator: "\t").map(String.init)
    }

    struct Evidence {
        let support: Double
        let types: Double
        let counts: [(String, Double)]
    }

    func evidence(for context: String) -> Evidence? {
        guard isWeighted else { return nil }
        let values = fields(for: context)
        guard values.count >= 2, let support = Double(values[0]), let types = Double(values[1]),
            support.isFinite, types.isFinite, support > 0, types > 0, types <= support,
            (values.count - 2).isMultiple(of: 2)
        else { return nil }
        var counts: [(String, Double)] = []
        var seen: Set<String> = []
        var sum = 0.0
        for i in stride(from: 2, to: values.count, by: 2) {
            guard let count = Double(values[i + 1]), count.isFinite, count > 0,
                seen.insert(values[i]).inserted
            else { return nil }
            counts.append((values[i], count))
            sum += count
        }
        guard sum <= support, Double(counts.count) <= types else { return nil }
        return Evidence(support: support, types: types, counts: counts)
    }

    public func predictions(for context: String) -> [String] {
        if !isWeighted { return fields(for: context) }
        return evidence(for: context)?.counts.map { $0.0 } ?? []
    }
}
