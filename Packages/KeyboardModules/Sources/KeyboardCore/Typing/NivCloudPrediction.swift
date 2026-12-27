/// A local-only snapshot. Only context and prefix may enter the explicitly authorized cloud request.
public struct NivCloudPlan: Sendable {
    public let context: String
    public let prefix: String
    let revision: SuggestionRevision
    let baseline: [Suggestion]
    let ranked: [String]
}

public enum NivCloudFusion {
    static func hebrew(_ word: String) -> Bool {
        !word.isEmpty && word.unicodeScalars.allSatisfy { (0x05D0...0x05EA).contains($0.value) }
    }

    static func rank(local: [String], remote: [String], prefix: String, eligible: (String) -> Bool) -> [String] {
        var localRanks: [String: Int] = [:]
        var cloudRanks: [String: Int] = [:]
        for word in local.prefix(12) where localRanks[word] == nil && word != prefix && word.hasPrefix(prefix) {
            localRanks[word] = localRanks.count
        }
        let limit = prefix.isEmpty ? 3 : 2
        for word in remote.prefix(limit)
        where hebrew(word) && word != prefix && word.hasPrefix(prefix)
            && eligible(word) && cloudRanks[word] == nil
        {
            cloudRanks[word] = cloudRanks.count
        }
        let words = Set(localRanks.keys).union(cloudRanks.keys)
        func score(_ w: String) -> Double {
            let a = localRanks[w].map { 1.0 / Double($0 + 1) } ?? 0
            let b = cloudRanks[w].map { 1.25 / Double($0 + 1) } ?? 0
            return a + b
        }
        return Array(
            words.sorted { a, b in
                let sa = score(a)
                let sb = score(b)
                if sa != sb { return sa > sb }
                let ra = localRanks[a] ?? Int.max
                let rb = localRanks[b] ?? Int.max
                return ra == rb ? a < b : ra < rb
            }.prefix(limit))
    }
}

extension TypingEngine {
    /// Only the Hebrew suffix owned by this keyboard, never the surrounding host document or selection.
    func makeCloudPlan() -> NivCloudPlan? {
        guard settings.cloudHebrewPrediction, settings.predictiveText, settings.letters == .hebrew,
            settings.hebrewPredictionMode == .modern, layer == .letters, panel == nil,
            traits.kind == .text, traits.content == .other, traits.allowsCorrection, !traits.isPrivate,
            text.selected.isEmpty, text.owned > 0, !suggestionsAreStale,
            let corrector, corrector.usesWeightedHebrew, corrector.hebrewDomainLexicon != nil
        else { return nil }
        let (word, tail) = suggested
        let prefix = String(word)
        guard tail.isEmpty, prefix.count <= 3, text.owned >= max(prefix.count, 1),
            prefix.isEmpty || NivCloudFusion.hebrew(prefix)
        else { return nil }
        // A suggestion may never displace a local correction, literal, revert, snippet or calculation.
        let manual: [Suggestion]
        if prefix.isEmpty {
            guard suggestions.allSatisfy({ $0.kind == .candidate }) else { return nil }
            manual = suggestions
        } else {
            guard suggestions.first == Suggestion(prefix, .literal) else { return nil }
            manual = Array(suggestions.dropFirst())
            guard manual.allSatisfy({ $0.kind == .candidate && $0.text.hasPrefix(prefix) }) else { return nil }
        }
        let head = String(text.before.dropLast(prefix.count))
        let owned = max(0, min(head.count, text.owned - prefix.count))
        guard owned > 0 else { return nil }
        var suffix = String(head.suffix(owned))
        // An owned window beginning inside a word must not reconstruct a host word.
        if owned < head.count && head.dropLast(owned).last?.isWhitespace != true {
            guard let space = suffix.firstIndex(where: { $0.isWhitespace }) else { return nil }
            suffix = String(suffix[suffix.index(after: space)...])
        }
        // Do not carry context across a line, tab or other non-space whitespace boundary.
        if let boundary = suffix.lastIndex(where: { $0.isWhitespace && $0 != " " }) {
            suffix = String(suffix[suffix.index(after: boundary)...])
        }
        // Earlier punctuation or another language must not disable a later Hebrew run.
        let pieces = suffix.split(separator: " ").reversed()
            .prefix(while: { NivCloudFusion.hebrew(String($0)) }).prefix(8)
        guard !pieces.isEmpty else { return nil }
        let context = pieces.reversed().joined(separator: " ")
        guard context.count <= 160 else { return nil }
        let preceding = Words.context(before: word, in: text.before)
        let candidates =
            prefix.isEmpty
            ? corrector.hebrewNextRanked(previous: preceding.previous, earlier: preceding.earlier, context: head)
            : corrector.hebrewRanked(
                prefix: prefix, previous: preceding.previous, earlier: preceding.earlier, context: head)
        var ranked: [String] = []
        for candidate in manual.map(\.text) + Array(candidates.prefix(12)) where !ranked.contains(candidate) {
            ranked.append(candidate)
        }
        return NivCloudPlan(
            context: context, prefix: prefix, revision: revision,
            baseline: suggestions, ranked: Array(ranked.prefix(12)))
    }

    public func canApplyCloud(_ plan: NivCloudPlan) -> Bool {
        settings.cloudHebrewPrediction && settings.hebrewPredictionMode == .modern
            && settings.predictiveText && settings.letters == .hebrew && layer == .letters
            && traits.kind == .text && traits.content == .other && traits.allowsCorrection && !traits.isPrivate
            && panel == nil
            && text.selected.isEmpty && !suggestionsAreStale && revision === plan.revision
            && suggestions == plan.baseline
    }

    /// Only changes the manual bar; the Corrector, learning and automatic commit remain local.
    @discardableResult
    public mutating func applyCloud(_ words: [String], to plan: NivCloudPlan) -> Bool {
        guard canApplyCloud(plan), let lexicon = corrector?.hebrewDomainLexicon,
            words.contains(where: {
                NivCloudFusion.hebrew($0) && $0 != plan.prefix && $0.hasPrefix(plan.prefix) && lexicon.isWord($0)
            })
        else { return false }
        let ranked = NivCloudFusion.rank(
            local: plan.ranked, remote: words, prefix: plan.prefix, eligible: { lexicon.isWord($0) })
        let pinned = plan.prefix.isEmpty ? [] : [Suggestion(plan.prefix, .literal)]
        let result = pinned + ranked.map { Suggestion($0, .candidate) }
        guard result != suggestions else { return false }
        // Kept so that turning the cloud off can put the local ranking back at once.
        let logged = begins(.ranked)
        defer { if logged { ends() } }
        let local = localBeforeCloud ?? plan.baseline
        suggestions = result
        localBeforeCloud = local
        return true
    }
}
