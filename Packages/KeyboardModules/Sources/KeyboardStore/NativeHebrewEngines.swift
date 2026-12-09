import Foundation
import KeyboardCore
import NivKenLM
import NivSymSpellSwift

/// Original KenLM query engine on a lazily memory-mapped, quantized trie.
nonisolated public final class KenLMHebrew: HebrewContextSupplement, @unchecked Sendable {
    private let handle: OpaquePointer
    public init?(url: URL) {
        guard let model = url.withUnsafeFileSystemRepresentation({ p in p.flatMap(niv_kenlm_open) })
        else { return nil }
        handle = model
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
        self.modern=modern; self.sacred=sacred
    }
    public func lift(context: String, word: String) -> Double {
        0.68*(modern?.lift(context:context,word:word) ?? 0)
        + 0.32*(sacred?.lift(context:context,word:word) ?? 0)
    }
}

/// Unmodified pinned SymSpellSwift's actual dictionary and lookup run on a small ephemeral
/// pool fetched from a mapped index of every ranked form. No large persistent heap table.
nonisolated public struct SymSpellHebrew: HebrewSpellingSupplement {
    public let index: HebrewDeleteIndex
    public init(index: HebrewDeleteIndex) { self.index=index }
    public func candidates(for word: String) -> [HebrewNativeCandidate] {
        let normalized=CorpusContextIndex.normalized(word)
        let terms=index.terms(for: normalized)
        guard !terms.isEmpty else { return [] }
        let engine=SymSpell(maxDictionaryEditDistance:1,prefixLength:7)
        for term in terms { engine.createDictionaryEntry(key:term.word,count:term.frequency) }
        return Array(engine.lookup(normalized,verbosity:.all,maxEditDistance:1).lazy
            .filter { $0.distance==1 && $0.term != normalized }
            .prefix(16).map { HebrewNativeCandidate(text:$0.term,score:$0.count,flags:0) })
    }
}
