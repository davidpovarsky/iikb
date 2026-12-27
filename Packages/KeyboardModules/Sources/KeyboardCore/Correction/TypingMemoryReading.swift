extension TypingMemory {
    /// Read Hebrew quote spellings through the corpus key without rewriting saved words.
    /// Latin apostrophes and every unquoted word retain their original lookup behavior.
    private static func hasReadingQuote(_ text: String) -> Bool {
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
        var frequent: HebrewWordIndex?

        mutating func add(_ word: String, by step: Int) {
            let next = counts[word, default: 0] + step
            counts[word] = next > 0 ? next : nil
            total += step
            if counts.count <= 48 {
                frequent = nil
            } else if frequent == nil {
                frequent = HebrewWordIndex()
                for (word, count) in counts { frequent?.update(word, count: count) }
            } else {
                frequent?.update(word, count: next)
            }
        }
    }

    private var quoted: [String: Int] = [:]
    private var rows: [String: Row] = [:]

    init(counts: [String: Int] = [:], following: [String: [String: Int]] = [:]) {
        for (word, count) in counts { add(word, by: count) }
        for (context, next) in following {
            for (word, count) in next { add(word, after: context, by: count) }
        }
    }

    mutating func add(_ word: String, by step: Int) {
        guard let key = TypingMemory.hebrewReadingKey(word) else { return }
        let count = quoted[key, default: 0] + step
        quoted[key] = count > 0 ? count : nil
    }

    mutating func add(_ word: String, after context: String, by step: Int) {
        guard context.isEmpty || context.unicodeScalars.contains(where: { (0x05D0...0x05EA).contains($0.value) }) else {
            return
        }
        let key = TypingMemory.readingContext(context)
        rows[key, default: Row()].add(TypingMemory.readingWord(word), by: step)
        if rows[key]?.total == 0 { rows[key] = nil }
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
        guard let row = rows[TypingMemory.readingContext(context)], let index = row.frequent else { return nil }
        return Dictionary(uniqueKeysWithValues: index.completions("").map { ($0, row.counts[$0, default: 0]) })
    }

    func followingCounts(after context: String, in following: [String: [String: Int]]) -> [String: Int] {
        rows[TypingMemory.readingContext(context)]?.counts ?? TypingMemory.readingCounts(following[context] ?? [:])
    }
}
