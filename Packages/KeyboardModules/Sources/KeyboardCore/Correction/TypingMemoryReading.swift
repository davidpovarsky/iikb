extension TypingMemory {
    /// Read Hebrew quote spellings through the corpus key without rewriting saved words.
    /// Latin apostrophes and every unquoted word retain their original lookup behavior.
    static func hebrewReadingKey(_ word: String) -> String? {
        let scalars = word.unicodeScalars
        guard scalars.contains(where: { (0x05D0...0x05EA).contains($0.value) }),
            scalars.contains(where: {
                [0x22, 0x27, 0x05F3, 0x05F4, 0x2018, 0x2019, 0x201C, 0x201D].contains($0.value)
            }), Corrector.isHebrewWord(word)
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
        guard counts.keys.contains(where: { hebrewReadingKey($0) != nil }) else { return counts }
        return counts.reduce(into: [:]) { result, item in
            result[readingWord(item.key), default: 0] += item.value
        }
    }

    static func readingContains(_ word: String, in kept: Set<String>) -> Bool {
        guard let key = hebrewReadingKey(word) else { return kept.contains(word) }
        return kept.contains { readingWord($0) == key }
    }

    private static func readingContext(_ context: String) -> String {
        context.split(separator: " ", omittingEmptySubsequences: false).map { readingWord(String($0)) }
            .joined(separator: " ")
    }

    static func readingFollowing(after context: String, in following: [String: [String: Int]]) -> [String: Int] {
        guard context.split(separator: " ").contains(where: { hebrewReadingKey(String($0)) != nil }) else {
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
