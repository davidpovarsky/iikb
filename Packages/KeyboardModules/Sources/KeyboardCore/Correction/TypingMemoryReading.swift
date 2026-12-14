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

    private static func readingContext(_ context: String) -> String {
        guard hasReadingQuote(context) else { return context }
        return context.split(separator: " ", omittingEmptySubsequences: false).map { readingWord(String($0)) }
            .joined(separator: " ")
    }

    static func hasHebrewReadingContext(_ context: String) -> Bool {
        hasReadingQuote(context)
            && context.split(separator: " ").contains(where: { hebrewReadingKey(String($0)) != nil })
    }

    static func readingFollowing(after context: String, in following: [String: [String: Int]]) -> [String: Int] {
        guard hasHebrewReadingContext(context) else {
            return readingCounts(following[context] ?? [:])
        }
        let key = readingContext(context)
        var counts: [String: Int] = [:]
        for (raw, next) in following where readingContext(raw) == key {
            for (word, count) in next { counts[readingWord(word), default: 0] += count }
        }
        return counts
    }

    func followingCounts(after context: String) -> [String: Int] {
        Self.readingFollowing(after: context, in: following)
    }
}
