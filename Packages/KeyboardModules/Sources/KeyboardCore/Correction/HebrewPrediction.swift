extension CorpusContextIndex {
    // The remaining probability is deliberately left to the neural/unigram prior, including truncated tails.
    func hebrewDistribution(keys: [String]) -> [String: Double] {
        guard isWeighted else { return [:] }
        let domains: [(String, Double)] = [("modern", 0.68), ("torah", 0.24), ("aramaic", 0.08)]
        let totals = domains.map { (name, prior) in
            (name, prior, evidence(for: "@" + name)?.support ?? 0)
        }
        var distribution: [String: Double] = [:]
        for key in keys {
            var rows: [(Evidence, Double)] = []
            for (domain, prior, total) in totals where total > 0 {
                if let row = evidence(for: domain + "|" + key), !row.counts.isEmpty {
                    rows.append((row, prior * row.support / total))
                }
            }
            let total = rows.reduce(0.0) { $0 + $1.1 }
            guard total > 0 else { continue }
            var trust = 0.0
            var layer: [String: Double] = [:]
            for (row, weight) in rows {
                let share = weight / total
                let reliability = min(0.80, row.support / (row.support + 1.5 * row.types + 8))
                trust += share * reliability
                for (word, count) in row.counts {
                    layer[word, default: 0] += share * reliability * count / row.support
                }
            }
            for word in distribution.keys { distribution[word]! *= 1 - trust }
            for (word, mass) in layer { distribution[word, default: 0] += mass }
        }
        return distribution
    }
}

extension Corrector {
    var usesWeightedHebrew: Bool { corpusContext?.isWeighted == true && lexicon != nil }

    static func isHebrewWord(_ text: String) -> Bool {
        let normalized = CorpusContextIndex.normalized(text)
        return !normalized.isEmpty && normalized.unicodeScalars.allSatisfy {
            (0x05D0...0x05EA).contains($0.value) || $0.value == 0x05F3 || $0.value == 0x05F4
        }
    }

    private func hebrewKeys(previous: String?, earlier: String?, context: String) -> [String] {
        guard let previous else { return [] }
        if previous.isEmpty { return ["<s>"] }
        guard Self.isHebrewWord(previous) else { return [] }
        let last = CorpusContextIndex.normalized(previous)
        var keys = [last]
        if let earlier, earlier.isEmpty || Self.isHebrewWord(earlier) {
            let second = earlier.isEmpty ? "<s>" : CorpusContextIndex.normalized(earlier)
            keys.append(second + " " + last)
            if !earlier.isEmpty {
                let head = String(context[...].dropLast { $0 == " " })
                let beforeLast = String(head[..<Words.current(in: head).startIndex])
                let head2 = String(beforeLast[...].dropLast { $0 == " " })
                if let third = Words.previous(before: Words.current(in: head2), in: head2),
                    third.isEmpty || Self.isHebrewWord(third)
                {
                    keys.append((third.isEmpty ? "<s>" : CorpusContextIndex.normalized(third)) + " " + second + " " + last)
                }
            }
        }
        return keys
    }

    // One scorer for completions, next words, touch correction and swipe context. No source can occupy the bar merely by
    // being concatenated ahead of another. Keep the literal and exact prefix behavior at the suggestion boundary.
    func hebrewScoring(previous: String?, earlier: String?, context: String)
        -> (candidates: [String], score: (String) -> Double)
    {
        guard let lexicon, let corpusContext else { return ([], { _ in -.infinity }) }
        let keys = hebrewKeys(previous: previous, earlier: earlier, context: context)
        let corpus = corpusContext.hebrewDistribution(keys: keys)
        let model = languageModel(lexicon)
        let next = expected(after: context)
        let predict = model.predictor(after: previous, earlier: earlier, expected: next)
        var curated: [String: Double] = [:]
        for key in keys {
            guard let words = contextCandidates[key], !words.isEmpty else { continue }
            let total = words.indices.reduce(0.0) { $0 + 1 / Double($1 + 1) }
            let trust = key.contains(" ") ? 0.13 : 0.06
            for word in curated.keys { curated[word]! *= 1 - trust }
            for (index, word) in words.enumerated() {
                curated[word, default: 0] += trust / (Double(index + 1) * total)
            }
        }
        let personalKeys = TypingMemory.contexts(previous, earlier)
        let learned = personalKeys.flatMap(memory.predictions(after:))
        var personal: [String: Double] = [:]
        for key in personalKeys {
            guard let counts = memory.following[key] else { continue }
            let total = counts.values.reduce(0,+)
            guard total > 0 else { continue }
            let trust = min(0.80, Double(total) / (Double(total) + 2 * Double(counts.count) + 2))
            for word in personal.keys { personal[word]! *= 1 - trust }
            for (word, count) in counts where count > 1 {
                personal[word, default: 0] += trust * Double(count) / Double(total)
            }
        }
        let corpusMass = min(1, corpus.values.reduce(0,+))
        let curatedMass = min(1, curated.values.reduce(0,+))
        let personalMass = min(1, personal.values.reduce(0,+))
        let candidates = Array(corpus.keys) + Array(curated.keys) + learned
        return (candidates, { word in
            let lexical = max(1e-20, model.lexical(word))
            let neural = min(1, max(0, Math.exp(predict(word))))
            let prior = 0.72 * neural + 0.28 * lexical
            let fromCorpus = (1 - corpusMass) * prior + corpus[word, default: 0]
            let fromCurated = (1 - curatedMass) * fromCorpus + curated[word, default: 0]
            let probability = (1 - personalMass) * fromCurated + personal[word, default: 0]
            return Math.log(max(1e-20, probability))
        })
    }

    func hebrewRanked(prefix: String = "", previous: String?, earlier: String?, context: String) -> [String] {
        guard let lexicon else { return [] }
        let prefix = CorpusContextIndex.normalized(prefix)
        let ranking = hebrewScoring(previous: previous, earlier: earlier, context: context)
        let next = expected(after: context)
        var candidates = ranking.candidates
        candidates += lexicon.mostFrequent(count: 40, startingWith: prefix)
        candidates += next?.likeliest(32, startingWith: prefix) ?? []
        if !prefix.isEmpty {
            candidates += memory.completions(for: prefix)
            candidates += names.values.filter { $0.hasPrefix(prefix) }
        }
        var seen: Set<String> = []
        return candidates.compactMap { candidate -> String? in
            let word = CorpusContextIndex.normalized(candidate)
            guard Self.isHebrewWord(word), word != prefix, word.hasPrefix(prefix),
                seen.insert(word).inserted else { return nil }
            return word
        }.map { word in
            (word, ranking.score(word))
        }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.map { $0.0 }
    }

    /// The earlier corpus is an independent ranking signal, not a fixed slot in the bar.
    /// Keep personalized ranking when the user has actually learned continuations for this context.
    func hebrewNextRanked(previous: String?, earlier: String?, context: String) -> [String] {
        let fresh = hebrewRanked(previous: previous, earlier: earlier, context: context)
        guard let legacyHebrewCorpus, !legacyHebrewCorpus.isWeighted else { return fresh }
        let keys = TypingMemory.contexts(previous, earlier).reversed()
        if keys.contains(where: { !memory.predictions(after: $0).isEmpty }) { return fresh }
        var seen: Set<String> = []
        let legacy = keys.flatMap { key -> [String] in
            let a = legacyHebrewCorpus.predictions(for: key)
            let b = contextCandidates[key] ?? []
            return Array(a.prefix(1)) + Array(b.prefix(1)) + Array(a.dropFirst()) + Array(b.dropFirst())
        }.map(CorpusContextIndex.normalized).filter { Self.isHebrewWord($0) && seen.insert($0).inserted }
        guard !legacy.isEmpty else { return fresh }
        // Reciprocal-rank fusion calibrated on development data only, not the reserved confirmation sample.
        var scores: [String: Double] = [:]
        for (rank, word) in fresh.prefix(12).enumerated() {
            scores[word, default: 0] += 1 / Double(rank + 2)
        }
        for (rank, word) in legacy.prefix(12).enumerated() {
            scores[word, default: 0] += 1.5 / Double(rank + 2)
        }
        return scores.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }

    // Only unambiguous local orthographic operations: a repeated key or misplaced final form. Valid Dicta words are
    // never silently changed; these alternatives may still be offered explicitly.
    func hebrewOrthographicAlternatives(_ typed: String, context: String?, previous: String?) -> [String] {
        guard let lexicon, Self.isHebrewWord(typed), typed.count >= 3 else { return [] }
        let chars = Array(typed)
        var candidates: Set<String> = []
        for i in chars.indices.dropFirst() where chars[i] == chars[i - 1] {
            var word = chars
            word.remove(at: i)
            candidates.insert(String(word))
        }
        let finals: [Character: Character] = ["כ":"ך","מ":"ם","נ":"ן","פ":"ף","צ":"ץ"]
        let ordinary = Dictionary(uniqueKeysWithValues: finals.map { ($0.value, $0.key) })
        var word = chars
        for i in word.indices.dropLast() { if let regular = ordinary[word[i]] { word[i] = regular } }
        if let last = word.last, let final = finals[last] { word[word.count - 1] = final }
        candidates.insert(String(word))
        candidates.remove(typed)
        let known = candidates.filter { lexicon.isWord($0) }
        guard !known.isEmpty else { return [] }
        let text = context ?? ""
        let earlier = Words.context(before: text[text.endIndex...], in: text).earlier
        let score = hebrewScoring(previous: previous, earlier: earlier, context: text).score
        return known
            .map { ($0, score($0)) }
            .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.map { $0.0 }
    }

    func hebrewSuggestions(for word: TypedWord, context: String?, correcting: Bool, applying: Bool, guessing: Bool)
        -> [Suggestion]
    {
        let text = context ?? ""
        let preceding = Words.context(before: text[text.endIndex...], in: text)
        let previous = word.previous ?? preceding.previous
        let prefix = CorpusContextIndex.normalized(word.text)
        let exact = hebrewRanked(prefix: prefix, previous: previous, earlier: preceding.earlier, context: text)
        var result = [Suggestion(word.text, .literal)]
        var seen: Set<String> = [prefix]
        func add(_ candidate: String, _ kind: Suggestion.Kind) {
            if result.count < 3, seen.insert(CorpusContextIndex.normalized(candidate)).inserted {
                result.append(Suggestion(candidate, kind))
            }
        }
        if correcting, let replacement = replacements[word.text.lowercased()], replacement != word.text {
            add(replacement, applying ? .correction : .candidate)
        }
        let known = source.isWord(word.text) || hebrewValidity?.contains(word.text) == true || memory.isKept(word.text)
        let edits = guessing ? hebrewOrthographicAlternatives(word.text, context: context, previous: previous) : []
        if correcting && !known, let first = edits.first, edits.count == 1 {
            add(first, applying ? .correction : .candidate)
        }
        // When the literal is a prefix, a real completion must be visible, not crowded out by unrelated corrections.
        if let first = exact.first { add(first, .candidate) }
        if correcting && !source.isWord(word.text), let first = edits.first { add(first, .candidate) }
        for candidate in exact { add(candidate, .candidate) }
        if correcting && guessing && result.count < 3,
            let fix = correction(for: word, context: context, guessing: guessing) {
            add(fix, applying ? .correction : .candidate)
        }
        if guessing && result.count < 3 {
            for candidate in completions(for: word, context: context) { add(candidate, .candidate) }
        }
        if correcting && guessing && !known && prefix == word.text && prefix.count >= 3 && prefix.count < 48,
            replacements[word.text.lowercased()] == nil, names[word.text.lowercased()] == nil,
            let supplement = hebrewNativeSupplement, HebrewNativeFusion.needsSupplement(result, for: prefix) {
            return HebrewNativeFusion.merge(result, word: prefix,
                native: supplement.candidates(for: word, grid: grid), isValid: source.isWord)
        }
        return result
    }
}
