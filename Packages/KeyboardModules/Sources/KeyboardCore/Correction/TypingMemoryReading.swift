extension TypingMemory {
    /// Read Hebrew quote spellings through the corpus key without rewriting saved words.
    /// Latin apostrophes and every unquoted word retain their original lookup behavior.
    fileprivate static func hasReadingQuote(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            switch $0.value {
            case 0x22, 0x27, 0x05F3, 0x05F4, 0x2018, 0x2019, 0x201C, 0x201D: true
            default: false
            }
        }
    }

    static func hebrewReadingKey(_ word: String) -> String? {
        guard hasReadingQuote(word),
            word.unicodeScalars.contains(where: { (0x05D0...0x05EA).contains($0.value) }),
            Corrector.isHebrewWord(word)
        else { return nil }
        return CorpusContextIndex.normalized(word)
    }

    static func readingWord(_ word: String) -> String {
        hebrewReadingKey(word) ?? word
    }

    static func readingCount(of word: String, in counts: [String: Int]) -> Int {
        if let key = hebrewReadingKey(word) {
            return counts.reduce(0) { $0 + (readingWord($1.key) == key ? $1.value : 0) }
        }
        let capitalized =
            word.first?.isLowercase == true ? counts[word.prefix(1).uppercased() + word.dropFirst(), default: 0] : 0
        return counts[word, default: 0] + capitalized
    }

    static func readingCounts(_ counts: [String: Int]) -> [String: Int] {
        let changes = counts.compactMap { item -> (String, String, Int)? in
            guard let key = hebrewReadingKey(item.key), key != item.key else { return nil }
            return (item.key, key, item.value)
        }
        guard !changes.isEmpty else { return counts }
        var result = counts
        for (raw, key, count) in changes {
            result[raw] = nil
            result[key, default: 0] += count
        }
        return result
    }

    static func readingContains(_ word: String, in kept: Set<String>) -> Bool {
        guard let key = hebrewReadingKey(word) else { return kept.contains(word) }
        return kept.contains { readingWord($0) == key }
    }

    static func readingContext(_ context: String) -> String {
        guard hasReadingQuote(context) else { return context }
        return context.split(separator: " ", omittingEmptySubsequences: false).map { readingWord(String($0)) }
            .joined(separator: " ")
    }

    static func hasHebrewReadingContext(_ context: String) -> Bool {
        hasReadingQuote(context)
            && context.split(separator: " ").contains(where: { hebrewReadingKey(String($0)) != nil })
    }

    func followingCounts(after context: String) -> [String: Int] {
        readings.followingCounts(after: context, in: following)
    }

    func hebrewContinuations(after context: String) -> [String: Int] {
        readings.frequent(after: context) ?? followingCounts(after: context)
    }
}

struct HebrewReadings: Hashable, Sendable {
    private struct Row: Hashable, Sendable {
        var counts: [String: Int] = [:]
        var total = 0
        private var heap: [String] = []
        private var positions: [String: Int] = [:]

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.counts == rhs.counts }

        func hash(into hasher: inout Hasher) { hasher.combine(counts) }

        private func precedes(_ a: Int, _ b: Int) -> Bool {
            let x = heap[a]
            let y = heap[b]
            return TypingMemory.frequent((x, counts[x]!), (y, counts[y]!))
        }

        private mutating func swap(_ a: Int, _ b: Int) {
            heap.swapAt(a, b)
            positions[heap[a]] = a
            positions[heap[b]] = b
        }

        mutating func add(_ word: String, by step: Int, rank: Bool) {
            let next = counts[word, default: 0] + step
            counts[word] = next > 0 ? next : nil
            total += step
            guard rank else { return }
            if counts.count <= 48 {
                if !heap.isEmpty {
                    heap = []
                    positions = [:]
                }
            } else if heap.isEmpty {
                for key in counts.keys { update(key) }
            } else {
                update(word)
            }
        }

        private mutating func update(_ word: String) {
            guard !word.isEmpty, word.count <= 48 else { return }
            var i = positions[word] ?? heap.count
            if counts[word] == nil {
                swap(i, heap.count - 1)
                heap.removeLast()
                positions[word] = nil
                if i == heap.count { return }
            } else if i == heap.count {
                positions[word] = i
                heap.append(word)
            }
            while i > 0, precedes(i, (i - 1) / 2) {
                swap(i, (i - 1) / 2)
                i = (i - 1) / 2
            }
            while 2 * i + 1 < heap.count {
                let left = 2 * i + 1
                let child = left + 1 < heap.count && precedes(left + 1, left) ? left + 1 : left
                guard precedes(child, i) else { break }
                swap(i, child)
                i = child
            }
        }

        func frequent() -> [String: Int]? {
            guard counts.count > 48 else { return nil }
            var pending = heap.isEmpty ? [] : [0]
            var result: [String: Int] = [:]
            while result.count < 48, let i = pending.popLast() {
                result[heap[i]] = counts[heap[i]]
                for child in [2 * i + 1, 2 * i + 2] where child < heap.count {
                    var low = 0
                    var high = pending.count
                    while low < high {
                        let mid = (low + high) / 2
                        if precedes(child, pending[mid]) {
                            low = mid + 1
                        } else {
                            high = mid
                        }
                    }
                    pending.insert(child, at: low)
                }
            }
            return result
        }
    }

    private var quoted: [String: Int] = [:]
    private var rows: [String: Row] = [:]

    init(counts: [String: Int] = [:], following: [String: [String: Int]] = [:], rank: Bool = true) {
        for (word, count) in counts { add(word, by: count) }
        for (context, next) in following {
            guard Self.needsIndex(context, next) else { continue }
            let key = TypingMemory.readingContext(context)
            for (word, count) in next {
                rows[key, default: Row()].add(TypingMemory.readingWord(word), by: count, rank: rank)
            }
        }
    }

    mutating func add(_ word: String, by step: Int) {
        guard let key = TypingMemory.hebrewReadingKey(word) else { return }
        let count = quoted[key, default: 0] + step
        quoted[key] = count > 0 ? count : nil
    }

    private static func needsIndex(_ context: String, _ row: [String: Int]) -> Bool {
        guard
            row.count > 48 || TypingMemory.hasReadingQuote(context)
                || row.keys.contains(where: { TypingMemory.readingWord($0) != $0 })
        else { return false }
        return context.isEmpty || context.unicodeScalars.contains { (0x05D0...0x05EA).contains($0.value) }
    }

    mutating func add(_ word: String, after context: String, row: [String: Int], by step: Int, rank: Bool = true) {
        let key = TypingMemory.readingContext(context)
        if rows[key] == nil {
            guard row.count > 48 || TypingMemory.hasReadingQuote(context) || TypingMemory.readingWord(word) != word,
                Self.needsIndex(context, row)
            else { return }
            for (word, count) in row {
                rows[key, default: Row()].add(TypingMemory.readingWord(word), by: count, rank: rank)
            }
        } else if step < 0, !Self.needsIndex(context, row) {
            rows[key] = nil
        } else {
            rows[key, default: Row()].add(TypingMemory.readingWord(word), by: step, rank: rank)
            if rows[key]?.total == 0 { rows[key] = nil }
        }
    }

    func count(_ word: String, in counts: [String: Int]) -> Int {
        if let key = TypingMemory.hebrewReadingKey(word) { return quoted[key, default: 0] }
        return TypingMemory.readingCount(of: word, in: counts)
    }

    func count(_ word: String, after context: String, in following: [String: [String: Int]]) -> (Int, Int, Int) {
        if let row = rows[TypingMemory.readingContext(context)], Corrector.isHebrewWord(word) {
            return (row.counts[TypingMemory.readingWord(word), default: 0], row.total, row.counts.count)
        }
        let next =
            TypingMemory.hebrewReadingKey(word) != nil || TypingMemory.hasHebrewReadingContext(context)
            ? followingCounts(after: context, in: following) : following[context] ?? [:]
        return (TypingMemory.readingCount(of: word, in: next), next.values.reduce(0, +), next.count)
    }

    func frequent(after context: String) -> [String: Int]? {
        rows[TypingMemory.readingContext(context)]?.frequent()
    }

    func followingCounts(after context: String, in following: [String: [String: Int]]) -> [String: Int] {
        if let row = rows[TypingMemory.readingContext(context)] { return row.counts }
        let next = following[context] ?? [:]
        if context.isEmpty || context.unicodeScalars.contains(where: { (0x05D0...0x05EA).contains($0.value) }) {
            return next
        }
        return TypingMemory.readingCounts(next)
    }
}
