/// Ephemeral candidates from the platform's public spelling API; never learned or persisted.
public struct HebrewSystemCandidates: Sendable {
    public let prefix: String
    public let completions: [String]
    public let guesses: [String]

    public init(prefix: String, completions: [String], guesses: [String]) {
        self.prefix = prefix
        self.completions = Array(completions.prefix(12))
        self.guesses = Array(guesses.prefix(12))
    }
}

extension CorpusContextIndex {
    // The remaining probability is deliberately left to the neural/unigram prior, including truncated tails.
    func hebrewDistribution(keys: [String], mode: HebrewPredictionMode = .mixed) -> [String: Double] {
        guard isWeighted else { return [:] }
        let domains: [(String, Double)]
        switch mode {
        case .modern: domains = [("modern", 1)]
        case .mixed: domains = [("modern", 0.68), ("torah", 0.24), ("aramaic", 0.08)]
        case .sacred: domains = [("torah", 0.75), ("aramaic", 0.25)]
        }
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
    typealias HebrewScoring = (
        candidates: [String], score: (String) -> Double, sources: [(HebrewFusionSource, [String])],
        completionScore: (String) -> Double
    )

    var usesWeightedHebrew: Bool { corpusContext?.isWeighted == true && lexicon != nil }

    static func isHebrewWord(_ text: String) -> Bool {
        let normalized = CorpusContextIndex.normalized(text)
        return normalized.unicodeScalars.contains { (0x05D0...0x05EA).contains($0.value) }
            && normalized.unicodeScalars.allSatisfy {
                (0x05D0...0x05EA).contains($0.value) || $0.value == 0x05F3 || $0.value == 0x05F4
            }
    }

    // Hebrew has no lowercase distinction. A contact in the dictionary blocks an edit without gaining a bar slot.
    func offersHebrewName(_ word: String) -> Bool {
        names[word.lowercased()] != nil && (source as? Lexicon)?.canonical(word) != word.lowercased()
    }

    func hebrewKeys(previous: String?, earlier: String?, context: String) -> [String] {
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
                    let three =
                        (third.isEmpty ? "<s>" : CorpusContextIndex.normalized(third)) + " " + second + " " + last
                    keys.append(three)
                    if !third.isEmpty {
                        let beforeThird = String(head2[..<Words.current(in: head2).startIndex])
                        let head3 = String(beforeThird[...].dropLast { $0 == " " })
                        if let fourth = Words.previous(before: Words.current(in: head3), in: head3),
                            fourth.isEmpty || Self.isHebrewWord(fourth)
                        {
                            keys.append((fourth.isEmpty ? "<s>" : CorpusContextIndex.normalized(fourth)) + " " + three)
                        }
                    }
                }
            }
        }
        return keys
    }

    // One scorer for completions, next words, touch correction and swipe context. No source can occupy the bar merely by
    // being concatenated ahead of another. Keep the literal and exact prefix behavior at the suggestion boundary.
    func hebrewScoring(
        previous: String?, earlier: String?, context: String, includeSingleObservations: Bool = false,
        useNetwork: Bool = true
    ) -> HebrewScoring {
        guard let lexicon, let corpusContext else { return ([], { _ in -.infinity }, [], { _ in -.infinity }) }
        let keys = hebrewKeys(previous: previous, earlier: earlier, context: context)
        var corpus = corpusContext.hebrewDistribution(keys: keys, mode: hebrewPredictionMode)
        let originalWords = Array(corpus.keys)
        var additionalWords: [String] = []
        if let additional = hebrewAdditionalCorpus?.hebrewDistribution(keys: keys, mode: hebrewPredictionMode),
            !additional.isEmpty
        {
            // The independently counted corpus adds evidence without erasing the original contexts.
            additionalWords = Array(additional.keys)
            let weight = corpus.isEmpty ? 0.65 : 0.40
            for word in Array(corpus.keys) { corpus[word]! *= 1 - weight }
            for (word, mass) in additional { corpus[word, default: 0] += weight * mass }
        }
        let strict = hebrewPredictionMode != .mixed
        guard !strict || hebrewDomainLexicon != nil else { return ([], { _ in -.infinity }, [], { _ in -.infinity }) }
        let history = memory.hebrewHistory(hebrewPredictionMode)
        // A lone uncorrected slip must not supply its own prior on Space. Repeated choices still enter below.
        let model = useNetwork ? languageModel(lexicon) : LanguageModel(lexicon: lexicon, memory: TypingMemory())
        let next = strict || !useNetwork ? nil : expected(after: context)
        let predict = model.predictor(after: previous, earlier: earlier, expected: next)
        var curated: [String: Double] = [:]
        for key in keys {
            guard !strict, let words = contextCandidates[key], !words.isEmpty else { continue }
            let total = words.indices.reduce(0.0) { $0 + 1 / Double($1 + 1) }
            let trust = key.contains(" ") ? 0.13 : 0.06
            for word in curated.keys { curated[word]! *= 1 - trust }
            for (index, word) in words.enumerated() {
                curated[word, default: 0] += trust / (Double(index + 1) * total)
            }
        }
        let personalKeys = TypingMemory.contexts(previous, earlier)
        var learned: [String] = []
        var personal: [String: Double] = [:]
        // Contexts seen once: a single use must not lift a rare completion over a far more common word.
        var singleContexts: Set<String> = []
        for key in personalKeys {
            let counts = indexesHebrew ? history.hebrewContinuations(after: key) : history.followingCounts(after: key)
            learned += counts.filter { $0.value >= (includeSingleObservations ? 1 : 2) }
                .sorted(by: TypingMemory.frequent).map(\.key)
            let total = counts.values.reduce(0, +)
            guard total > 0 else { continue }
            if hebrewPredictionMode == .modern, total == 1, let previous, let word = counts.keys.first,
                !history.isKept(word), !memory.isKept(word),
                (model.app?.count(of: word, after: previous).count ?? 0) == 0
            {
                singleContexts.insert(key)
            }
            let trust = min(0.80, Double(total) / (Double(total) + 2 * Double(counts.count) + 2))
            for word in personal.keys { personal[word]! *= 1 - trust }
            for (word, count) in counts where count > 1 || (includeSingleObservations && count == 1) {
                // A single observation is a weak next-word signal, not evidence for an automatic edit.
                let weight = count > 1 ? Double(count) : 0.25
                personal[word, default: 0] += trust * weight / Double(total)
            }
        }
        let corpusMass = min(1, corpus.values.reduce(0, +))
        let curatedMass = min(1, curated.values.reduce(0, +))
        let personalMass = min(1, personal.values.reduce(0, +))
        let candidates = Array(corpus.keys) + Array(curated.keys) + learned
        func scorer(_ prediction: @escaping (String) -> Double) -> (String) -> Double {
            { word in
                let lexical = max(1e-20, model.lexical(word))
                let neural = min(1, max(0, Math.exp(prediction(word))))
                let prior = 0.72 * neural + 0.28 * lexical
                let fromCorpus = (1 - corpusMass) * prior + corpus[word, default: 0]
                let fromCurated = (1 - curatedMass) * fromCorpus + curated[word, default: 0]
                let probability = (1 - personalMass) * fromCurated + personal[word, default: 0]
                let base = Math.log(max(1e-20, probability))
                // Only contextual evidence above the model's unigram prior can adjust the rank.
                // Personal typing history retains precedence; no added automatic edit authority.
                guard let key = keys.last, let supplement = self.hebrewContextSupplement,
                    personalMass < 0.8
                else { return base }
                let lift = supplement.lift(context: key, word: word)
                return lift.isFinite ? base + 0.25 * min(6, max(0, lift)) * (1 - personalMass) : base
            }
        }
        let score = scorer(predict)
        let completion =
            singleContexts.isEmpty
            ? score
            : scorer { word in
                model.completionLogProbability(word, after: previous, earlier: earlier, skipping: singleContexts)
            }
        return (
            candidates, score,
            [
                (.corpus, originalWords), (.additionalCorpus, additionalWords),
                (.curated, Array(curated.keys)), (.personal, learned),
            ], completion
        )
    }

    func hebrewRanked(
        prefix: String = "", previous: String?, earlier: String?, context: String,
        includeSingleObservations: Bool = false
    ) -> [String] {
        let includeSingles = includeSingleObservations && prefix.isEmpty
        if hebrewFusionPolicy != .legacy {
            let prepared = hebrewScoring(
                previous: previous, earlier: earlier, context: context,
                includeSingleObservations: includeSingles)
            return hebrewPrefixEvidence(
                prefix: prefix, previous: previous, earlier: earlier, context: context,
                includeSingleObservations: includeSingles, prepared: prepared
            ).map(\.word)
        }
        guard let lexicon else { return [] }
        let strict = hebrewPredictionMode != .mixed
        guard !strict || hebrewDomainLexicon != nil else { return [] }
        let rankingLexicon = hebrewDomainLexicon ?? lexicon
        let history = memory.hebrewHistory(hebrewPredictionMode)
        let prefix = CorpusContextIndex.normalized(prefix)
        let ranking = hebrewScoring(
            previous: previous, earlier: earlier, context: context,
            includeSingleObservations: includeSingles)
        let next = strict ? nil : expected(after: context)
        var candidates = ranking.candidates
        candidates += rankingLexicon.mostFrequent(count: 40, startingWith: prefix)
        candidates += next?.likeliest(32, startingWith: prefix) ?? []
        if !prefix.isEmpty {
            candidates += indexesHebrew ? hebrewCompletions(prefix) : history.completions(for: prefix)
            candidates += hebrewNames(startingWith: prefix)
        }
        var seen: Set<String> = []
        let ranked = candidates.compactMap { candidate -> String? in
            let word = CorpusContextIndex.normalized(candidate)
            guard Self.isHebrewWord(word), word != prefix, word.hasPrefix(prefix),
                !strict || rankingLexicon.isWord(word) || history.count(of: word) > 1
                    || offersHebrewName(word),
                seen.insert(word).inserted
            else { return nil }
            return word
        }.map { word in
            (word, ranking.score(word))
        }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.map { $0.0 }
        guard hebrewPredictionMode != .sacred, !prefix.isEmpty,
            let system = hebrewSystemCandidates, CorpusContextIndex.normalized(system.prefix) == prefix
        else { return ranked }
        let offered = system.completions.map(CorpusContextIndex.normalized).filter {
            Self.isHebrewWord($0) && $0 != prefix && $0.hasPrefix(prefix)
        }.uniqued
        guard !offered.isEmpty else { return ranked }
        let validated = offered.filter { source.isWord($0) || hebrewValidity?.contains($0) == true }
        // Rank both sources with the same context probability. Unvalidated system completions can fill
        // empty manual slots, but cannot displace a ranked word or become automatic corrections.
        let fused = (ranked + validated).uniqued.map { ($0, ranking.score($0)) }
            .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.map(\.0)
        return (fused + offered).uniqued
    }

    /// The earlier corpus is an independent ranking signal, not a fixed slot in the bar.
    /// Keep personalized ranking when the user has actually learned continuations for this context.
    func hebrewNextRanked(previous: String?, earlier: String?, context: String) -> [String] {
        let fresh = hebrewRanked(
            previous: previous, earlier: earlier, context: context,
            includeSingleObservations: true)
        guard hebrewPredictionMode == .mixed, let legacyHebrewCorpus, !legacyHebrewCorpus.isWeighted else {
            return fresh
        }
        let keys = TypingMemory.contexts(previous, earlier).reversed()
        if keys.contains(where: { memory.hebrewContinuations(after: $0).values.contains { $0 > 1 } }) { return fresh }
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
            let weight = hebrewFusionPolicy == .legacy ? 1.5 : 1.0
            scores[word, default: 0] += weight / Double(rank + 2)
        }
        var fused = scores.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
        // Only preserve a one-shot continuation if it already won the contextual ranking
        // and matches the most specific history key. Keep legacy fusion for the other slots.
        if let leader = fresh.first, leader != fused.first, let exact = keys.first,
            memory.followingCounts(after: exact)[leader] == 1,
            let index = fused.firstIndex(of: leader)
        {
            fused.remove(at: index)
            fused.insert(leader, at: 0)
        }
        return fused
    }

    // Bound the contact check by spelling length rather than the size of the address book.
    func resemblesHebrewName(_ text: String) -> Bool {
        let readings = contacts.readings
        guard !readings.isEmpty else { return false }
        let plain = Self.contactKey(text)
        if readings.contains(plain) { return true }
        let letters = Array(plain)
        for i in 0...letters.count {
            let left = String(letters[..<i])
            let right = String(letters[i...])
            let rest = String(right.dropFirst())
            if i < letters.count, readings.contains(left + rest) { return true }
            if i + 1 < letters.count {
                let swap = String([letters[i + 1], letters[i]])
                if readings.contains(left + swap + rest.dropFirst()) { return true }
            }
            for scalar in 0x05D0...0x05EA {
                guard let letter = Unicode.Scalar(scalar) else { continue }
                let start = left + String(letter)
                if readings.contains(start + right) || readings.contains(start + rest) { return true }
            }
        }
        return false
    }

    // A valid word or a missing space needs a common target. Unlisted spellings can also recover less frequent words.
    private static let commonHebrew = Math.log(1e-5)
    private static let rareHebrew = Math.log(1e-7)
    private static let hebrewPrefixes = "משהוכלב"

    private func preservesHebrewAffixes(_ text: String, repaired: String) -> Bool {
        guard repaired.count + 1 == text.count else { return true }
        if text.dropFirst() == repaired, let first = text.first {
            if Self.hebrewPrefixes.contains(first) || "איתן".contains(first) { return false }
        }
        if text.dropLast() == repaired, let last = text.last, let end = repaired.last {
            if "ךםןףץ".contains(end) || (end == last && !"יהו".contains(last)) { return true }
            guard repaired.count >= 4, !"יהותךםן".contains(last),
                let a = grid.index(of: String(end)), let b = grid.index(of: String(last))
            else { return false }
            return a.row == b.row && abs(a.key - b.key) == 1
        }
        return true
    }

    func needsHebrewKeep(_ text: String, context: String) -> Bool {
        guard indexesHebrew, rankingAvailable, let lexicon, Self.isHebrewWord(text),
            (2...Self.longestWord).contains(text.count), memory.count(of: text) == 0,
            rankingHistory.count(of: text) == 0, !memory.isKept(text), replacements[text] == nil
        else { return false }
        let domain = lexicon.logProbability(of: text)
        let prior = max(domain ?? -.infinity, (source as? Lexicon)?.logProbability(of: text) ?? -.infinity)
        guard prior < Self.commonHebrew, !resemblesHebrewName(text) else { return false }
        let valid = domain != nil || source.isWord(text) || hebrewValidity?.contains(text) == true
        if !valid, hebrewCommit(TypedWord(text), context: context, known: false) != nil { return true }
        guard text.unicodeScalars.allSatisfy({ (0x05D0...0x05EA).contains($0.value) }) else { return false }
        return hebrewEdits(text, in: lexicon).contains { edit in
            guard edit.count == text.count, zip(text, edit).count(where: { $0 != $1 }) == 1,
                let frequency = lexicon.logProbability(of: edit)
            else { return false }
            return frequency >= max(valid ? Self.commonHebrew : Self.rareHebrew, prior + Self.nearTouchLogOdds)
        }
    }

    func hebrewCommit(_ word: TypedWord, context: String?, known: Bool) -> String? {
        guard rankingAvailable, let lexicon, (2...Self.longestWord).contains(word.text.count),
            memory.count(of: word.text) <= 1, rankingHistory.count(of: word.text) <= 1
        else { return nil }
        let domain = lexicon.logProbability(of: word.text)
        let valid = known || domain != nil
        let prior = max(domain ?? -.infinity, (source as? Lexicon)?.logProbability(of: word.text) ?? -.infinity)
        guard prior < Self.commonHebrew else { return nil }
        if !word.text.unicodeScalars.allSatisfy({ (0x05D0...0x05EA).contains($0.value) }) {
            guard !valid, word.text.contains(where: { "׳״'\"".contains($0) }) else { return nil }
            let local = hebrewOrthographicForms(word.text)
            guard local.count == 1, let form = local.first, preservesHebrewAffixes(word.text, repaired: form)
            else { return nil }
            return form
        }
        let text = context ?? ""
        let preceding = context.map { Words.context(before: $0[$0.endIndex...], in: $0) }
        let previous = word.previous ?? preceding?.previous
        // The network's cold vocabulary scan is too expensive on Space. Only score plausible edits.
        lazy var scoring = hebrewScoring(
            previous: previous, earlier: preceding?.earlier, context: text, useNetwork: false)
        if !valid {
            switch hebrewSplit(word.text, in: lexicon, context: text, previous: previous, scoring: scoring) {
            case .split(let phrase): return phrase
            case .attached(let prefix):
                guard word.taps.isEmpty || word.taps.count == word.text.count else { return nil }
                let edit =
                    hebrewNeighbor(word, in: lexicon, valid: false, prior: prior, prepare: scoring)
                    ?? hebrewOneEdit(word.text, in: lexicon, scoring: scoring)
                guard let edit, edit.count == word.text.count, edit.hasPrefix(prefix),
                    (lexicon.logProbability(of: edit) ?? -.infinity) >= Self.commonHebrew
                else { return nil }
                return edit
            case .keep: return nil
            case .none: break
            }
            let local = hebrewOrthographicForms(word.text)
            if local.count == 1, let form = local.first, preservesHebrewAffixes(word.text, repaired: form),
                word.taps.isEmpty
                    || form.count == word.text.count && form.dropLast() == word.text.dropLast()
                        && (lexicon.logProbability(of: form) ?? -.infinity)
                            >= (form.count >= 5 ? Self.rareHebrew : Self.commonHebrew)
                    || (lexicon.logProbability(of: form) ?? -.infinity) >= Self.commonHebrew
                        && scoring.candidates.contains(form)
            {
                return form
            }
        }
        guard word.taps.isEmpty || word.taps.count == word.text.count else { return nil }
        if let edit = hebrewNeighbor(word, in: lexicon, valid: valid, prior: prior, prepare: scoring) {
            return edit
        }
        return valid ? nil : hebrewOneEdit(word.text, in: lexicon, scoring: scoring)
    }

    private func hebrewNeighbor(
        _ word: TypedWord, in lexicon: Lexicon, valid: Bool, prior: Double, prepare: @autoclosure () -> HebrewScoring
    ) -> String? {
        var letters = Array(word.text)
        let touches = memory.touches.layout(grid)
        var options: [(word: String, fit: Double)] = []
        for (i, tap) in word.taps.enumerated() {
            let original = letters[i]
            guard tap.key == String(original), let frame = grid.frame(of: tap.key) else { return nil }
            let (x, y) = TouchModel.offset(x: tap.x, y: tap.y, in: grid.cell(of: frame))
            guard max(abs(x), abs(y)) >= 0.25,
                let hit = touches.logLikelihood(x: tap.x, y: tap.y, for: tap.key)
            else { continue }
            // Only one ambiguous key may change. The other taps cancel in the likelihood ratio.
            for key in lexicon.letters where key != tap.key && grid.reaches(key, x: tap.x, y: tap.y) {
                guard let letter = key.first, ("א"..."ת").contains(letter),
                    let fit = touches.logLikelihood(x: tap.x, y: tap.y, for: key),
                    fit >= hit - Self.nearTouchLogOdds
                else { continue }
                letters[i] = letter
                let candidate = String(letters)
                let floor = fit >= hit - Math.log(4) ? Self.rareHebrew : Math.log(1e-6)
                guard let frequency = lexicon.logProbability(of: candidate),
                    frequency >= (valid ? Self.commonHebrew : floor),
                    frequency >= prior + Self.nearTouchLogOdds
                else { continue }
                options.append((candidate, fit - hit))
            }
            letters[i] = original
        }
        guard !options.isEmpty else { return nil }
        let scoring = prepare()
        let literal = scoring.score(word.text)
        let ranked = options.map { (word: $0.word, score: scoring.score($0.word) + $0.fit) }
            .sorted { $0.score > $1.score }
        guard let best = ranked.first, best.score >= literal + Self.contextLogOdds,
            ranked.count == 1 || best.score >= ranked[1].score + Self.nearTouchLogOdds
        else { return nil }
        if valid || letters.count == 2 {
            guard scoring.candidates.contains(best.word) else { return nil }
        }
        return best.word
    }

    // A single centered typo needs a clear winner even among edits the touch decoder did not consider.
    private func hebrewOneEdit(_ text: String, in lexicon: Lexicon, scoring: @autoclosure () -> HebrewScoring)
        -> String?
    {
        guard text.count >= 4 else { return nil }
        let edits = hebrewEdits(text, in: lexicon)
        guard !edits.isEmpty else { return nil }
        let context = scoring()
        // A swap preserves every letter and has only one possible reversal at each position.
        let sorted = text.sorted()
        let ranked = edits.map { edit in
            let swap = edit.sorted() == sorted
            return (word: edit, swap: swap, score: context.score(edit) + (swap ? Self.wordsAroundLogOdds : 0))
        }.sorted { $0.score > $1.score }
        guard let best = ranked.first, let frequency = lexicon.logProbability(of: best.word),
            best.score >= context.score(text) + Self.contextLogOdds,
            ranked.count == 1 || best.score >= ranked[1].score + Self.nearTouchLogOdds
        else { return nil }
        guard preservesHebrewAffixes(text, repaired: best.word) else { return nil }
        if best.word.count >= 4, context.candidates.contains(best.word) { return best.word }
        guard best.word.count >= 4 else { return nil }
        // Dropping an edge letter can strip a real prefix or suffix. An internal stray beside the previous key
        // is better evidence of a typo, as is a transposition that preserves every letter.
        let floor: Double
        if best.word.count < text.count {
            let letters = Array(text)
            let stray =
                !text.hasPrefix(best.word)
                && (1..<(letters.count - 1)).contains { i in
                    guard let before = grid.index(of: String(letters[i - 1])),
                        let current = grid.index(of: String(letters[i])),
                        before.row == current.row, abs(before.key - current.key) <= 1
                    else { return false }
                    return String(letters[..<i]) + String(letters[(i + 1)...]) == best.word
                }
            guard stray || best.word.count >= 5 else { return nil }
            floor = stray ? Self.rareHebrew : Math.log(1e-6) + Self.nearTouchLogOdds
        } else {
            guard best.swap || best.word.count >= 5 else { return nil }
            floor = best.swap ? Self.rareHebrew : Math.log(1e-6)
        }
        return frequency >= floor ? best.word : nil
    }

    // Walk only the matching prefix and one edit, then require the rest to match exactly.
    private func hebrewEdits(_ text: String, in lexicon: Lexicon) -> Set<String> {
        let letters = Array(text)
        let indices = letters.map { lexicon.index(of: $0) }
        var edits: Set<String> = []
        var prefix = lexicon.root
        for i in 0...letters.count {
            func finish(_ node: Lexicon.Node, skipping count: Int, with replacement: String, neighbor: Bool = false) {
                var end = node
                for index in indices[(i + count)...] {
                    guard let index, let next = lexicon.child(end, index) else { return }
                    end = next
                }
                if lexicon.logWord(end) != nil, !neighbor || grid.touches(String(letters[i]), replacement) {
                    edits.insert(String(letters[..<i]) + replacement + String(letters[(i + count)...]))
                }
            }
            if i < letters.count { finish(prefix, skipping: 1, with: "") }
            if i + 1 < letters.count, let a = indices[i], let b = indices[i + 1], a != b,
                let next = lexicon.child(prefix, b), let swapped = lexicon.child(next, a)
            {
                finish(swapped, skipping: 2, with: String([letters[i + 1], letters[i]]))
            }
            for child in lexicon.children(prefix) {
                let key = lexicon.letters[Int(lexicon.letter(child))]
                guard let letter = key.first, ("א"..."ת").contains(letter) else { continue }
                finish(child, skipping: 0, with: key)
                if i < letters.count, letter != letters[i] {
                    finish(child, skipping: 1, with: key, neighbor: true)
                }
            }
            guard i < letters.count, let index = indices[i], let next = lexicon.child(prefix, index) else { break }
            prefix = next
        }
        return edits
    }

    private enum HebrewBoundary {
        case none, keep
        case attached(Substring)
        case split(String)
    }

    private func hebrewSplit(
        _ text: String, in lexicon: Lexicon, context: String, previous: String?,
        scoring: @autoclosure () -> HebrewScoring
    ) -> HebrewBoundary {
        let letters = Array(text)
        guard letters.count >= 4 else { return .none }
        func common(_ part: String) -> Bool {
            (lexicon.logProbability(of: part) ?? -.infinity) >= Self.commonHebrew
        }
        func recognized(_ part: String) -> Bool {
            source.isWord(part) || lexicon.isWord(part) || hebrewValidity?.contains(part) == true
                || names[part] != nil || memory.isKept(part) || memory.count(of: part) > 1
        }
        var result: String?
        var secondary: [HebrewBoundary] = []
        for cut in 2...(letters.count - 2) {
            var left = String(letters[..<cut])
            let doubled = !common(left) && cut > 2 && letters[cut - 1] == letters[cut - 2]
            if doubled { left.removeLast() }
            guard common(left) else { continue }
            let right = String(letters[cut...])
            let pair = common(right)
            let triple = !pair && !doubled && right.count >= 4 && !recognized(right)
            guard pair || triple else { continue }
            // Hebrew clitics stay attached, including a chain of prefixes on a single stem.
            var stem = text[...]
            while let prefix = stem.first, Self.hebrewPrefixes.contains(prefix), stem.count > 2 {
                stem.removeFirst()
                if recognized(String(stem)) { return .attached(text[..<stem.startIndex]) }
            }
            let first = scoring()
            guard !first.candidates.contains(text) else { continue }
            let head = context + left + " "
            let second = hebrewScoring(previous: left, earlier: previous, context: head, useNetwork: false)
            let lead = first.score(left) + Decoder.editLogProbability - first.score(text)
            if pair {
                let odds = lead + second.score(right) + (doubled ? Decoder.editLogProbability : 0)
                let supported = second.candidates.contains(right)
                let ordinary = [left, right].allSatisfy {
                    (lexicon.logProbability(of: $0) ?? -.infinity) >= Math.log(1e-3)
                }
                guard odds >= Self.splitLogOdds,
                    supported || (!doubled && odds >= 2 * Self.splitLogOdds)
                else { continue }
                if supported {
                    guard result == nil else { return .keep }
                    result = left + " " + right
                } else {
                    secondary.append(ordinary ? .split(left + " " + right) : .keep)
                }
            } else {
                // A second missing space needs evidence for both links and no competing segmentation.
                for end in (cut + 2)...(letters.count - 2) {
                    let middle = String(letters[cut..<end])
                    let last = String(letters[end...])
                    guard common(middle), common(last), second.candidates.contains(middle),
                        !recognized(String(letters[..<end]))
                    else { continue }
                    let third = hebrewScoring(
                        previous: middle, earlier: left, context: head + middle + " ", useNetwork: false)
                    guard third.candidates.contains(last),
                        lead + second.score(middle) + third.score(last) + Decoder.editLogProbability
                            >= Self.splitLogOdds
                    else { continue }
                    secondary.append(.split(left + " " + middle + " " + last))
                }
            }
        }
        if let result { return .split(result) }
        if secondary.count > 1 { return .keep }
        return secondary.first ?? .none
    }

    // Only unambiguous local orthographic operations: a repeated key or misplaced final form.
    private func hebrewOrthographicForms(_ typed: String) -> Set<String> {
        guard let lexicon, Self.isHebrewWord(typed), typed.count >= 3 else { return [] }
        let chars = Array(typed)
        var candidates: Set<String> = []
        for i in chars.indices.dropFirst() where chars[i] == chars[i - 1] {
            var word = chars
            word.remove(at: i)
            candidates.insert(String(word))
        }
        let finals: [Character: Character] = ["כ": "ך", "מ": "ם", "נ": "ן", "פ": "ף", "צ": "ץ"]
        let ordinary = Dictionary(uniqueKeysWithValues: finals.map { ($0.value, $0.key) })
        var word = chars
        for i in word.indices.dropLast() { if let regular = ordinary[word[i]] { word[i] = regular } }
        if let last = word.last, let final = finals[last] { word[word.count - 1] = final }
        candidates.insert(String(word))
        candidates.remove(typed)
        return candidates.filter {
            lexicon.isWord($0) && (hebrewPredictionMode == .mixed || hebrewDomainLexicon?.isWord($0) == true)
        }
    }

    func hebrewOrthographicAlternatives(_ typed: String, context: String?, previous: String?) -> [String] {
        let known = hebrewOrthographicForms(typed)
        guard !known.isEmpty else { return [] }
        let text = context ?? ""
        let earlier = Words.context(before: text[text.endIndex...], in: text).earlier
        let score = hebrewScoring(previous: previous, earlier: earlier, context: text).score
        return
            known
            .map { ($0, score($0)) }
            .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.map { $0.0 }
    }

    func hebrewSuggestions(
        for word: TypedWord, context: String?, correcting: Bool, applying: Bool, guessing: Bool,
        allowHebrewTouch: Bool = true
    )
        -> [Suggestion]
    {
        if hebrewFusionPolicy != .legacy {
            return hebrewFusedSuggestions(
                for: word, context: context, correcting: correcting, applying: applying, guessing: guessing,
                allowHebrewTouch: allowHebrewTouch
            ).suggestions
        }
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
        let usesCommit = allowHebrewTouch && hebrewPredictionMode != .sacred
        if usesCommit, correcting, let fix = correction(for: word, context: context, guessing: guessing) {
            add(fix, applying ? .correction : .candidate)
        } else if correcting, let replacement = replacements[word.text.lowercased()], replacement != word.text {
            add(replacement, applying ? .correction : .candidate)
        }
        let known = source.isWord(word.text) || hebrewValidity?.contains(word.text) == true || memory.isKept(word.text)
        let edits = guessing ? hebrewOrthographicAlternatives(word.text, context: context, previous: previous) : []
        if correcting && !known, let first = edits.first, edits.count == 1 {
            add(first, applying && !usesCommit ? .correction : .candidate)
        }
        // When the literal is a prefix, a real completion must be visible, not crowded out by unrelated corrections.
        if let first = exact.first { add(first, .candidate) }
        if correcting && !source.isWord(word.text), let first = edits.first { add(first, .candidate) }
        for candidate in exact { add(candidate, .candidate) }
        if result.count < 3 && correcting && guessing && hebrewPredictionMode != .sacred && !memory.isKept(word.text),
            let system = hebrewSystemCandidates, CorpusContextIndex.normalized(system.prefix) == prefix
        {
            // System spelling guesses are manual alternatives only, never automatic replacements.
            let alternatives = system.guesses.map(CorpusContextIndex.normalized).filter {
                Self.isHebrewWord($0) && HebrewNativeFusion.singleEdit(prefix, $0)
                    && (source.isWord($0) || hebrewValidity?.contains($0) == true)
            }
            if let first = alternatives.first(where: { !seen.contains($0) }) { add(first, .candidate) }
        }
        if !usesCommit && correcting && guessing && result.count < 3,
            let fix = correction(for: word, context: context, guessing: guessing, allowHebrewTouch: false)
        {
            add(fix, applying ? .correction : .candidate)
        }
        if guessing && result.count < 3 && hebrewPredictionMode == .mixed {
            for candidate in completions(for: word, context: context) { add(candidate, .candidate) }
        }
        if result.count < 3, exact.isEmpty, hebrewPredictionMode == .mixed, prefix.count >= 4,
            let validity = hebrewValidity
        {
            for candidate in validity.completions(startingWith: prefix, limit: 4) {
                if Self.isHebrewWord(candidate) { add(candidate, .candidate) }
            }
        }
        if correcting && guessing && !known && prefix == word.text && prefix.count >= 3 && prefix.count < 48,
            replacements[word.text.lowercased()] == nil, names[word.text.lowercased()] == nil,
            let spelling = hebrewSpellingSupplement, HebrewNativeFusion.needsSupplement(result, for: prefix)
        {
            let rank = hebrewScoring(previous: previous, earlier: preceding.earlier, context: text).score
            let candidates = spelling.candidates(for: prefix).sorted {
                let a = rank($0.text)
                let b = rank($1.text)
                return a == b ? $0.score > $1.score : a > b
            }
            result = HebrewNativeFusion.merge(
                result, word: prefix, native: candidates,
                isValid: { candidate in
                    self.source.isWord(candidate)
                        && (self.hebrewPredictionMode == .mixed || self.hebrewDomainLexicon?.isWord(candidate) == true)
                })
        }
        if correcting && guessing && !known && prefix == word.text && prefix.count >= 3 && prefix.count < 48,
            replacements[word.text.lowercased()] == nil, names[word.text.lowercased()] == nil,
            let supplement = hebrewNativeSupplement, HebrewNativeFusion.needsSupplement(result, for: prefix)
        {
            return HebrewNativeFusion.merge(
                result, word: prefix,
                native: supplement.candidates(for: word, grid: grid),
                isValid: { candidate in
                    self.source.isWord(candidate)
                        && (self.hebrewPredictionMode == .mixed || self.hebrewDomainLexicon?.isWord(candidate) == true)
                })
        }
        return result
    }
}
