/// Optional offline supplemental engines. KeyboardCore stays independent of files and native runtimes.
public protocol HebrewContextSupplement: Sendable {
    /// Nonnegative, bounded contextual lift in natural-log units.
    func lift(context: String, word: String) -> Double
    /// Bounded direct continuation proposals from the same trained model.
    func continuations(context: String, limit: Int) -> [String]
    /// Extra bounded proposals used only for an unlearned manual next-word prediction.
    func coldContinuations(context: String, limit: Int) -> [String]
    /// Conditional mass, including zero for an OOV word; nil when context scoring is unavailable.
    func probability(context: String, word: String) -> Double?
}

extension HebrewContextSupplement {
    public func continuations(context: String, limit: Int) -> [String] { [] }
    public func coldContinuations(context: String, limit: Int) -> [String] {
        continuations(context: context, limit: limit)
    }
    public func probability(context: String, word: String) -> Double? { nil }
}

public protocol HebrewSpellingSupplement: Sendable {
    /// Manual, single-word suggestions; no automatic replacement or learning side effects.
    func candidates(for word: String) -> [HebrewNativeCandidate]
}

/// Immutable disk index of ranked-word deletion keys. Hashes are only a candidate routing hint;
/// the actual SymSpell library verifies edit distance, including possible hash collisions.
public struct HebrewDeleteIndex: Sendable {
    public let wordCount: Int
    public let entryCount: Int
    private let bytes: Bytes
    private let rows: Int
    private let payload: Int

    private static func u32(_ b: Bytes, _ p: Int) -> UInt32 {
        UInt32(b[p]) | UInt32(b[p + 1]) << 8 | UInt32(b[p + 2]) << 16 | UInt32(b[p + 3]) << 24
    }

    public init?(bytes: Bytes) {
        guard bytes.count >= 24, Array(bytes[0..<4]) == Array("NSS1".utf8) else { return nil }
        let n = Int(Self.u32(bytes, 4))
        let m = Int(Self.u32(bytes, 8))
        let size = Int(Self.u32(bytes, 12))
        guard n > 0, n <= 3_000_000, m > 0, m <= 24_000_000 else { return nil }
        let rows = 16 + (n + 1) * 4
        let payload = rows + m * 8
        guard payload <= bytes.count, size == bytes.count - payload,
            Self.u32(bytes, 16) == 0, Int(Self.u32(bytes, 16 + n * 4)) == size
        else { return nil }
        self.bytes = bytes
        self.wordCount = n
        self.entryCount = m
        self.rows = rows
        self.payload = payload
    }

    public static func key(_ prefix: String, length: Int) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for b in prefix.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return (h ^ UInt32(length)) &* 16_777_619
    }

    private func hash(at index: Int) -> UInt32 { Self.u32(bytes, rows + index * 8) }

    public struct Term: Sendable {
        public let word: String
        public let frequency: Int
    }

    /// Fixed work budget; all forms are present on disk, but only a bounded frequency-ranked
    /// pool is considered on each keystroke. The existing ranked trie remains available.
    public func terms(for input: String, limit: Int = 192) -> [Term] {
        let word = CorpusContextIndex.normalized(input)
        guard Corrector.isHebrewWord(word), (3...48).contains(word.count), limit > 0 else { return [] }
        let maxResults = min(limit, 384)
        let prefix = Array(word.prefix(7))
        var prefixes = Set([String(prefix)])
        for i in prefix.indices {
            var deleted = prefix
            deleted.remove(at: i)
            prefixes.insert(String(deleted))
        }
        var ids = Set<Int>()
        for p in prefixes {
            for n in (word.count - 1)...(word.count + 1) {
                let k = Self.key(p, length: n)
                var lo = 0
                var hi = entryCount
                while lo < hi {
                    let mid = (lo + hi) / 2
                    if hash(at: mid) < k { lo = mid + 1 } else { hi = mid }
                }
                // Per-key scan cap avoids pathological short-prefix/collision fan-out.
                for i in lo..<min(entryCount, lo + 256) {
                    if hash(at: i) != k { break }
                    let id = Int(Self.u32(bytes, rows + i * 8 + 4))
                    if id < wordCount { ids.insert(id) }
                }
            }
        }
        var result: [Term] = []
        for id in ids.sorted().prefix(maxResults) {
            let start = payload + Int(Self.u32(bytes, 16 + id * 4))
            let end = payload + Int(Self.u32(bytes, 20 + id * 4))
            guard start >= payload, end <= bytes.count, end - start >= 6, end - start <= 100 else { continue }
            let value = String(decoding: bytes[(start + 4)..<end], as: UTF8.self)
            guard Corrector.isHebrewWord(value), abs(value.count - word.count) <= 1 else { continue }
            result.append(Term(word: value, frequency: max(1, Int(Self.u32(bytes, start)))))
        }
        return result
    }
}
