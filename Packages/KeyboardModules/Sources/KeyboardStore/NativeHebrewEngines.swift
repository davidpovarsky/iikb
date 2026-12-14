import Foundation
import KeyboardCore
import NivKenLM
import NivSymSpellSwift

/// Original KenLM query engine on a lazily memory-mapped, quantized trie.
nonisolated public final class KenLMHebrew: HebrewContextSupplement, @unchecked Sendable {
    private let handle: OpaquePointer
    public let proposalIndex: CorpusContextIndex?
    public let coldPredictionModel: KenLMHebrew?
    public init?(
        url: URL, proposals: CorpusContextIndex? = nil, coldPredictionModel: KenLMHebrew? = nil
    ) {
        guard let model = url.withUnsafeFileSystemRepresentation({ p in p.flatMap(niv_kenlm_open) })
        else { return nil }
        handle = model
        proposalIndex = proposals?.isWeighted == false ? proposals : nil
        self.coldPredictionModel = coldPredictionModel
    }

    public func continuations(context: String, limit: Int) -> [String] {
        guard limit > 0, context.utf8.count <= 512 else { return [] }
        return Array((proposalIndex?.predictions(for: context) ?? []).prefix(min(12, limit)))
    }
    public func coldContinuations(context: String, limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        let conversation = coldPredictionModel?.continuations(context: context, limit: 12) ?? []
        let original = continuations(context: context, limit: 12)
        var seen: Set<String> = []
        return Array((conversation + original).filter { seen.insert($0).inserted }.prefix(min(24, limit)))
    }
    public func probability(context: String, word: String) -> Double? {
        if let value = coldPredictionModel?.probability(context: context, word: word) { return value }
        guard !context.isEmpty, context.utf8.count <= 512, word.utf8.count <= 192,
            !context.utf8.contains(0), !word.utf8.contains(0)
        else { return nil }
        let value = context.withCString { context in
            word.withCString { word in niv_kenlm_probability(handle, context, word) }
        }
        return value.isFinite && (0...1).contains(value) ? value : nil
    }
    deinit { niv_kenlm_close(handle) }
    public var order: Int { Int(niv_kenlm_order(handle)) }

    public func lift(context: String, word: String) -> Double {
        guard context.utf8.count <= 512, word.utf8.count <= 192 else { return 0 }
        return context.withCString { context in
            word.withCString { word in niv_kenlm_boost(handle, context, word) }
        }
    }
}

nonisolated public struct MixedKenLMHebrew: HebrewContextSupplement {
    let modern: KenLMHebrew?
    let sacred: KenLMHebrew?
    public init(modern: KenLMHebrew?, sacred: KenLMHebrew?) {
        self.modern = modern
        self.sacred = sacred
    }
    public func continuations(context: String, limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        let a = modern?.continuations(context: context, limit: limit) ?? []
        let b = sacred?.continuations(context: context, limit: limit) ?? []
        // Interleave so a long list from one register cannot starve the other.
        var result: [String] = []
        var seen: Set<String> = []
        for i in 0..<max(a.count, b.count) {
            if i < a.count, seen.insert(a[i]).inserted { result.append(a[i]) }
            if i < b.count, seen.insert(b[i]).inserted { result.append(b[i]) }
        }
        return Array(result.prefix(min(24, limit)))
    }
    public func lift(context: String, word: String) -> Double {
        0.68 * (modern?.lift(context: context, word: word) ?? 0)
            + 0.32 * (sacred?.lift(context: context, word: word) ?? 0)
    }
}

/// Unmodified pinned SymSpellSwift's actual dictionary and lookup run on a small ephemeral
/// pool fetched from a mapped index of every ranked form. No large persistent heap table.
nonisolated public struct SymSpellHebrew: HebrewSpellingSupplement {
    public let index: HebrewDeleteIndex
    public init(index: HebrewDeleteIndex) { self.index = index }
    public func candidates(for word: String) -> [HebrewNativeCandidate] {
        let normalized = CorpusContextIndex.normalized(word)
        let terms = index.terms(for: normalized)
        guard !terms.isEmpty else { return [] }
        let engine = SymSpell(maxDictionaryEditDistance: 1, prefixLength: 7)
        for term in terms { engine.createDictionaryEntry(key: term.word, count: term.frequency) }
        return Array(
            engine.lookup(normalized, verbosity: .all, maxEditDistance: 1).lazy
                .filter { $0.distance == 1 && $0.term != normalized }
                .prefix(16).map { HebrewNativeCandidate(text: $0.term, score: $0.count, flags: 0) })
    }
}
