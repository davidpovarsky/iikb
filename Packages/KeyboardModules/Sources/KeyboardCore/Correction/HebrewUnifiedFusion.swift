/// The legacy policy exists for reproducible A/B testing and a rollback route.
/// The unified policy collects proposals before reserving the two manual slots.
public enum HebrewFusionPolicy: Sendable {
    case legacy, unified, calibrated
}

public enum HebrewFusionSource: String, Hashable, Sendable {
    case lexicon, corpus, additionalCorpus, curated, neural, personal, name
    case kenLM, appleCompletion, appleSpelling, dictaValidity, symSpell, latinIME
    case touch, orthography, automatic, replacement
}

/// An in-memory explanation for tests and local diagnostics, never persisted or uploaded.
struct HebrewFusionEvidence {
    let word: String
    var sources: [HebrewFusionSource: Int]
    var score: Double
    var validated: Bool

    mutating func merge(_ source: HebrewFusionSource, rank: Int) {
        sources[source] = min(rank, sources[source] ?? rank)
    }
}

struct HebrewFusionPool {
    private(set) var values: [String: HebrewFusionEvidence] = [:]

    mutating func add(
        _ word: String, source: HebrewFusionSource, rank: Int,
        validated: Bool = true
    ) {
        let normalized = CorpusContextIndex.normalized(word)
        guard !normalized.isEmpty else { return }
        var entry =
            values[normalized]
            ?? HebrewFusionEvidence(
                word: normalized, sources: [:], score: -.infinity, validated: validated)
        entry.merge(source, rank: rank)
        entry.validated = entry.validated || validated
        values[normalized] = entry
    }

    mutating func include(_ evidence: HebrewFusionEvidence) {
        for (source, rank) in evidence.sources {
            add(evidence.word, source: source, rank: rank, validated: evidence.validated)
        }
    }

    static func ordered(_ a: HebrewFusionEvidence, _ b: HebrewFusionEvidence) -> Bool {
        if a.validated != b.validated { return a.validated }
        return a.score == b.score ? a.word < b.word : a.score > b.score
    }
}

struct HebrewFusionResult {
    let suggestions: [Suggestion]
    let ranked: [HebrewFusionEvidence]
}

extension Corrector {
    /// Scope all external candidates to the selected register. A personal word may be
    /// kept in its learned register without needing to exist in a vendor dictionary.
    private func hebrewFusionEligible(_ word: String) -> Bool {
        guard Self.isHebrewWord(word), word.count <= 48 else { return false }
        return hebrewPredictionMode == .mixed || hebrewDomainLexicon?.isWord(word) == true
            || rankingHistory.count(of: word) > 1 || names[word.lowercased()] != nil
            || rankingHistory.isKept(word, including: memory.kept)
    }

    /// Exact-prefix and next-word proposals, gathered independently. Corpus, lexical,
    /// neural and KenLM evidence share the established probability scorer; overlap
    /// is not counted as independent votes for words from the same training data.
    func hebrewPrefixEvidence(
        prefix input: String, previous: String?, earlier: String?, context: String,
        includeSingleObservations: Bool = false,
        prepared: (
            candidates: [String], score: (String) -> Double,
            sources: [(HebrewFusionSource, [String])]
        )? = nil
    )
        -> [HebrewFusionEvidence]
    {
        guard rankingAvailable, let lexicon else { return [] }
        let prefix = CorpusContextIndex.normalized(input)
        let history = memory.hebrewHistory(hebrewPredictionMode)
        let ranking =
            prepared
            ?? hebrewScoring(
                previous: previous, earlier: earlier, context: context,
                includeSingleObservations: includeSingleObservations && prefix.isEmpty)
        let coldNextWord =
            includeSingleObservations && prefix.isEmpty && hebrewPredictionMode == .modern
            && hebrewFusionPolicy == .calibrated
            && !TypingMemory.contexts(previous, earlier).contains {
                history.followingCounts(after: $0).values.contains { $0 > 0 }
            }
        var pool = HebrewFusionPool()
        func collect(_ words: [String], from source: HebrewFusionSource, validated: Bool = true) {
            for (rank, raw) in words.enumerated() {
                let word = CorpusContextIndex.normalized(raw)
                let observedNextWord =
                    includeSingleObservations && prefix.isEmpty && source == .personal
                    && Self.isHebrewWord(word) && word.count <= 48 && history.count(of: word) > 0
                guard word != prefix, word.hasPrefix(prefix),
                    hebrewFusionEligible(word) || observedNextWord
                else { continue }
                pool.add(word, source: source, rank: rank, validated: validated)
            }
        }
        for (source, words) in ranking.sources { collect(words, from: source) }
        collect(lexicon.mostFrequent(count: 40, startingWith: prefix), from: .lexicon)
        if hebrewPredictionMode == .mixed {
            collect(expected(after: context)?.likeliest(32, startingWith: prefix) ?? [], from: .neural)
        }
        if let provider = hebrewContextSupplement {
            for key in hebrewKeys(previous: previous, earlier: earlier, context: context).reversed() {
                // MixedKenLM interleaves two bounded twelve-word streams.
                // Keep both streams available to the shared scorer.
                let proposed =
                    coldNextWord
                    ? provider.coldContinuations(context: key, limit: 24)
                    : provider.continuations(context: key, limit: hebrewPredictionMode == .mixed ? 24 : 12)
                let words = proposed.filter { source.isWord($0) || history.count(of: $0) > 1 }
                collect(words, from: .kenLM)
            }
        }
        if !prefix.isEmpty {
            collect(history.completions(for: prefix, including: memory.kept), from: .personal)
            collect(names.values.filter { $0.hasPrefix(prefix) }.sorted(), from: .name)
            if hebrewPredictionMode != .sacred, let system = hebrewSystemCandidates,
                CorpusContextIndex.normalized(system.prefix) == prefix
            {
                for (rank, raw) in system.completions.enumerated() {
                    let word = CorpusContextIndex.normalized(raw)
                    guard word != prefix, word.hasPrefix(prefix), hebrewFusionEligible(word) else { continue }
                    let valid = source.isWord(word) || hebrewValidity?.contains(word) == true
                    pool.add(word, source: .appleCompletion, rank: rank, validated: valid)
                }
            }
            if pool.values.values.filter({ $0.validated }).count < 2,
                hebrewPredictionMode == .mixed, prefix.count >= 4
            {
                collect(
                    hebrewValidity?.completions(startingWith: prefix, limit: 4) ?? [],
                    from: .dictaValidity, validated: false)
            }
        }
        return pool.values.values.map { entry in
            var item = entry
            item.score = ranking.score(item.word)
            return item
        }.filter { $0.score.isFinite }.sorted(by: HebrewFusionPool.ordered)
    }

    /// One manual candidate pool. Explicit substitutions and the old automatic
    /// correction safety decision remain separate; supplemental engines cannot
    /// make an automatic edit. A valid Dicta surface form is protected on commit,
    /// but is not prevented from having manual alternatives.
    func hebrewFusedSuggestions(
        for word: TypedWord, context: String?, correcting: Bool,
        applying: Bool, guessing: Bool
    ) -> HebrewFusionResult {
        let text = context ?? ""
        let preceding = Words.context(before: text[text.endIndex...], in: text)
        let previous = word.previous ?? preceding.previous
        let prefix = CorpusContextIndex.normalized(word.text)
        let literal = Suggestion(word.text, .literal)
        guard rankingAvailable, lexicon != nil else {
            return HebrewFusionResult(suggestions: [literal], ranked: [])
        }
        let prepared = hebrewScoring(previous: previous, earlier: preceding.earlier, context: text)
        let exact = hebrewPrefixEvidence(
            prefix: prefix, previous: previous,
            earlier: preceding.earlier, context: text, prepared: prepared)
        let contextScore = prepared.score
        let exactScores = Dictionary(uniqueKeysWithValues: exact.map { ($0.word, $0.score) })
        // Short text with several attested completions is normally a partial word,
        // not a misspelling. Keep that intent separate from source priority.
        let shortPrefixIntent = prefix.count <= 3 && exact.filter(\.validated).count >= 2
        let isKnown = source.isWord(prefix)
        let protected = isKnown || hebrewValidity?.contains(prefix) == true || memory.isKept(prefix)
        let replacement = replacements[word.text.lowercased()]
        let name = names[word.text.lowercased()]
        var pool = HebrewFusionPool()
        for entry in exact.prefix(48) { pool.include(entry) }
        let canEdit =
            correcting && guessing && !memory.isKept(prefix) && replacement == nil
            && name == nil && prefix == word.text && (3...47).contains(prefix.count)
        func collect(_ words: [String], from provider: HebrewFusionSource) {
            for (rank, raw) in words.prefix(24).enumerated() {
                let candidate = CorpusContextIndex.normalized(raw)
                guard candidate != prefix, hebrewFusionEligible(candidate),
                    HebrewNativeFusion.useful(candidate, for: prefix),
                    source.isWord(candidate) || hebrewValidity?.contains(candidate) == true
                        || rankingHistory.count(of: candidate) > 1
                else { continue }
                pool.add(candidate, source: provider, rank: rank)
            }
        }
        let edits = canEdit ? hebrewOrthographicAlternatives(word.text, context: text, previous: previous) : []
        collect(edits, from: .orthography)
        // Both real providers run before selecting slots; never gate either on the
        // other provider's output. Preserve original geometry and bounded lookup.
        if canEdit {
            if !isKnown || prefix.count >= 4 {
                collect(hebrewSpellingSupplement?.candidates(for: prefix).map(\.text) ?? [], from: .symSpell)
                collect(hebrewNativeSupplement?.candidates(for: word, grid: grid).map(\.text) ?? [], from: .latinIME)
            }
            if hebrewPredictionMode != .sacred, let system = hebrewSystemCandidates,
                CorpusContextIndex.normalized(system.prefix) == prefix
            {
                collect(system.guesses, from: .appleSpelling)
            }
            if !isKnown && hebrewPredictionMode == .mixed {
                // The original touch decoder supplies distinct candidates; use its
                // rank as evidence rather than adding the uncalibrated native scores.
                collect(completions(for: word, context: text), from: .touch)
            }
        }
        var pinned: Suggestion?
        if correcting, let replacement, replacement != word.text {
            pinned = Suggestion(replacement, applying ? .correction : .candidate)
        } else if correcting && guessing && !protected {
            if edits.count == 1, let edit = edits.first {
                pinned = Suggestion(edit, applying ? .correction : .candidate)
            } else if !isKnown && (exact.count < 2 || prefix.count >= 4),
                let fix = correction(for: word, context: text, guessing: guessing)
            {
                pinned = Suggestion(fix, applying ? .correction : .candidate)
            }
        }
        // Calibrated on within-source rank, not integer magnitudes across engines.
        // A bounded bonus for agreement may help a correction, but overlapping
        // lexical/corpus sources are not counted as independent.
        let ranked = pool.values.values.map { entry -> HebrewFusionEvidence in
            var item = entry
            let completion = item.word.hasPrefix(prefix)
            let correctionSources: [HebrewFusionSource] = [.symSpell, .latinIME, .appleSpelling, .touch, .orthography]
            let ranks = correctionSources.compactMap { item.sources[$0] }
            let bestRank = ranks.min()
            let rankBonus = bestRank.map { 0.7 / Double($0 + 1) } ?? 0
            let agreement = min(0.35, Double(max(0, ranks.count - 1)) * 0.12)
            let editCost = completion ? 0.0 : (protected ? 2.5 : 0.6)
            // Exact completions get modest preference, stronger for a known prefix.
            let prefixBonus = completion ? (isKnown ? 1.0 : 0.3) : 0.0
            item.score =
                (exactScores[item.word] ?? contextScore(item.word)) + rankBonus + agreement + prefixBonus - editCost
            if item.sources[.orthography] != nil && !protected { item.score += 0.5 }
            // The original touch decoder ranks with actual touch likelihood and
            // context. In mixed mode its non-prefix evidence needs its own
            // bounded influence, not only a vote shared with spelling engines.
            if hebrewFusionPolicy == .calibrated, hebrewPredictionMode == .mixed,
                !completion, let rank = item.sources[.touch]
            {
                item.score += hebrewTouchRankWeight / Double(rank + 1)
            }
            return item
        }.filter { $0.score.isFinite }.sorted(by: HebrewFusionPool.ordered)
        var result = [literal]
        var seen: Set<String> = [prefix]
        func append(_ s: Suggestion) {
            guard result.count < 3, seen.insert(CorpusContextIndex.normalized(s.text)).inserted else { return }
            result.append(s)
        }
        if let pinned { append(pinned) }
        // Reserve a legitimate completion when the text is a plausible prefix.
        // No native provider is entitled to a slot merely because it ran first.
        if shortPrefixIntent {
            // We still collected and ranked every eligible correction provider.
            // In completion intent, select exact continuations before non-prefix
            // edits; explicit/high-confidence automatic decisions remain pinned.
            // Exact-prefix intent uses the language ranking, without spelling
            // rank bonuses intended for a different class of candidates.
            let completions = hebrewFusionPolicy == .calibrated && hebrewPredictionMode == .mixed ? exact : ranked
            for item in completions where item.word.hasPrefix(prefix) && item.validated {
                append(Suggestion(item.word, .candidate))
            }
        } else if let first = exact.first(where: { $0.validated }) {
            if isKnown || prefix.count < 4 || pinned != nil { append(Suggestion(first.word, .candidate)) }
        }
        for item in ranked { append(Suggestion(item.word, .candidate)) }
        // Trace includes scores and all participating sources without ever logging the user's text.
        return HebrewFusionResult(suggestions: result, ranked: ranked)
    }
}
