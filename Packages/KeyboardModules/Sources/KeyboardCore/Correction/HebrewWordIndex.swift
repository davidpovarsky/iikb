struct HebrewWordIndex: Hashable, Sendable {
    private struct Entry: Comparable, Hashable, Sendable {
        var word: String
        var count: Int

        static func < (a: Entry, b: Entry) -> Bool {
            a.count == b.count ? a.word > b.word : a.count < b.count
        }
    }

    private var word: Entry?
    private var best: Entry?
    private var children: [Character: HebrewWordIndex] = [:]

    mutating func update(_ text: String, count: Int) {
        guard !text.isEmpty, text.count <= 48 else { return }
        update(text[...], entry: count > 0 ? Entry(word: text, count: count) : nil)
    }

    private mutating func update(_ suffix: Substring, entry: Entry?) {
        if let first = suffix.first {
            children[first, default: HebrewWordIndex()].update(suffix.dropFirst(), entry: entry)
            if children[first]?.best == nil { children[first] = nil }
        } else {
            word = entry
        }
        best = children.values.compactMap(\.best).max()
        if let word, best.map({ $0 < word }) ?? true { best = word }
    }

    func completions(_ prefix: String, limit: Int = 48) -> [String] {
        var node = self
        for letter in prefix {
            guard let child = node.children[letter] else { return [] }
            node = child
        }
        var pending = Array(node.children.values)
        var result: [String] = []
        while !pending.isEmpty, result.count < limit {
            let i = pending.indices.max { pending[$0].best! < pending[$1].best! }!
            let next = pending.remove(at: i)
            if let word = next.word {
                if word == next.best {
                    result.append(word.word)
                } else {
                    pending.append(HebrewWordIndex(word: word, best: word))
                }
            }
            pending += next.children.values
        }
        return result
    }
}

extension Corrector {
    static func contactKey(_ word: String) -> String {
        CorpusContextIndex.normalized(word).filter { $0 != "׳" && $0 != "״" }
    }

    struct Contacts {
        var names: [String: String] = [:]
        var readings: Set<String> = []
        var offers = HebrewWordIndex()
    }

    func hebrewNames(startingWith prefix: String) -> [String] {
        if hebrewPredictionMode == .sacred {
            return names.values.filter { $0.hasPrefix(prefix) && offersHebrewName($0) }.sorted()
        }
        return contacts.offers.completions(prefix)
    }

    func hebrewCompletions(_ prefix: String) -> [String] {
        if hebrewPredictionMode == .sacred {
            return rankingHistory.completions(for: prefix, including: memory.kept)
        }
        return personalWords.completions(prefix)
    }

    func indexPersonalWord(_ raw: String) {
        guard indexesHebrew, Self.isHebrewWord(raw) else { return }
        let word = TypingMemory.readingWord(raw)
        let history = rankingHistory
        let count = history.count(of: word)
        personalWords.update(word, count: count > 1 || history.isKept(word) || memory.isKept(word) ? count : 0)
    }

    func rebuildPersonalWords() {
        guard indexesHebrew, let lexicon else { return }
        let history = rankingHistory
        personalWords = HebrewWordIndex()
        for word in history.counts.keys { indexPersonalWord(word) }
        novel = LanguageModel.novel(in: history, lexicon: lexicon)
    }
}
