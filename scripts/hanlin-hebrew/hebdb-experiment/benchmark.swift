import Foundation
import NivNativeAdapter

@testable import KeyboardCore

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func bytes(_ name: String) throws -> Bytes {
    let data = try NSData(contentsOf: folder.appendingPathComponent(name), options: .mappedIfSafe)
    return Bytes(UnsafeRawBufferPointer(start: data.bytes, count: data.length), owner: data)
}
precondition(CommandLine.arguments.count == 3 || CommandLine.arguments.count == 4)
let modernFolder =
    CommandLine.arguments.count == 4
    ? URL(fileURLWithPath: CommandLine.arguments[3]) : folder
func modernBytes(_ name: String) throws -> Bytes {
    let data = try NSData(contentsOf: modernFolder.appendingPathComponent(name), options: .mappedIfSafe)
    return Bytes(UnsafeRawBufferPointer(start: data.bytes, count: data.length), owner: data)
}
let modernLM = KenLMHebrew(
    url: modernFolder.appendingPathComponent("he-modern.klm"),
    proposals: CorpusContextIndex(bytes: try modernBytes("he-modern-kenlm.contexts")))!
let sacredLM = KenLMHebrew(
    url: folder.appendingPathComponent("he-sacred.klm"),
    proposals: CorpusContextIndex(bytes: try bytes("he-sacred-kenlm.contexts")))!
precondition(modernLM.order == 5 && sacredLM.order == 5)
let spelling = SymSpellHebrew(index: HebrewDeleteIndex(bytes: try bytes("he-symspell.nss"))!)
let lex = Lexicon(bytes: try bytes("he-mixed-expanded.lexicon"))!
let valid = HebrewValidityIndex(bytes: try bytes("he-dicta-valid.words"))!
let net = Network(bytes: try bytes("he-network-v3.network"))!
let corpus = CorpusContextIndex(bytes: try bytes("he-context-v3.contexts"))!
let extra = CorpusContextIndex(bytes: try bytes("he-context-expanded.contexts"))!
let legacy = CorpusContextIndex(bytes: try bytes("he.contexts"))!
var counts: [String: [String: Int]] = [:]
for line in try String(contentsOf: folder.appendingPathComponent("he-context.txt"), encoding: .utf8).split(
    whereSeparator: \.isNewline)
{
    let words = line.split(separator: " ").map(String.init)
    for i in words.indices where i > 0 {
        counts[words[i - 1], default: [:]][words[i], default: 0] += 1
        if i > 1 { counts[words[i - 2] + " " + words[i - 1], default: [:]][words[i], default: 0] += 1 }
    }
}
let contexts = counts.mapValues {
    $0.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
}
struct Sample: Codable {
    let domain: String
    let context: String
    let target: String
}
let samples = try JSONDecoder().decode(
    [Sample].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
var results: [[String: Any]] = []
for mode in HebrewPredictionMode.allCases {
    let domainLexicon: Lexicon? =
        mode == .mixed
        ? nil
        : Lexicon(
            bytes: try bytes(
                "he-" + (mode == .modern ? "modern" : "sacred") + "-expanded.lexicon"))!
    let lm: any HebrewContextSupplement
    switch mode {
    case .modern: lm = modernLM
    case .sacred: lm = sacredLM
    case .mixed: lm = MixedKenLMHebrew(modern: modernLM, sacred: sacredLM)
    }
    for domain in Set(samples.map(\.domain)).sorted() {
        let rows = samples.filter { $0.domain == domain }
        if domain == "modern" && mode == .sacred { continue }
        if domain == "torah" && mode == .modern { continue }
        var cold = 0
        var prefix2Hits = 0
        var prefix2Eligible = 0
        var prefix3Hits = 0
        var prefix3Eligible = 0
        var literalLosses = 0
        var coldSeconds: [Double] = []
        var once = 0
        var twice = 0
        var missing = 0
        var eligible = 0
        var prefixLeaks = 0
        var autoChanges = 0
        var sourcePresence: [String: Int] = [:]
        var kenLMExpected = 0
        var kenLMMissing = 0
        var interleavingWitness: [String: Any] = [:]
        var diagnostics: [[String: Any]] = []
        for row in rows {
            let c = Corrector(
                source: lex, network: net, contextCandidates: contexts, corpusContext: corpus,
                hebrewValidity: valid, legacyHebrewCorpus: legacy, hebrewAdditionalCorpus: extra,
                hebrewContextSupplement: lm, hebrewSpellingSupplement: spelling,
                hebrewPredictionMode: mode, hebrewDomainLexicon: domainLexicon)
            let p = Words.context(before: row.context[row.context.endIndex...], in: row.context)
            let began = ProcessInfo.processInfo.systemUptime
            let baseline = c.predictions(after: p.previous, earlier: p.earlier, context: row.context).map(\.text)
            coldSeconds.append(ProcessInfo.processInfo.systemUptime - began)
            for length in [2, 3] where row.target.count > length {
                let prefix = String(row.target.prefix(length))
                let bar = c.suggestions(
                    for: TypedWord(prefix, previous: p.previous), context: row.context,
                    correcting: true, applying: false, guessing: true)
                if bar.first != Suggestion(prefix, .literal) { literalLosses += 1 }
                let hit = bar.dropFirst().contains { $0.text == row.target }
                if length == 2 {
                    prefix2Eligible += 1
                    if hit { prefix2Hits += 1 }
                } else {
                    prefix3Eligible += 1
                    if hit { prefix3Hits += 1 }
                }
            }
            let evidence = c.hebrewPrefixEvidence(
                prefix: "", previous: p.previous, earlier: p.earlier, context: row.context)
            var expectedKenLM: Set<String> = []
            for key in c.hebrewKeys(previous: p.previous, earlier: p.earlier, context: row.context) {
                for raw in lm.continuations(context: key, limit: mode == .mixed ? 24 : 12) {
                    let proposal = CorpusContextIndex.normalized(raw)
                    if Corrector.isHebrewWord(proposal), proposal.count <= 48, lex.isWord(proposal),
                        mode == .mixed || domainLexicon?.isWord(proposal) == true
                    {
                        expectedKenLM.insert(proposal)
                    }
                }
            }
            if mode == .mixed && interleavingWitness.isEmpty {
                for key in c.hebrewKeys(previous: p.previous, earlier: p.earlier, context: row.context) {
                    let a = modernLM.continuations(context: key, limit: 12)
                    let b = sacredLM.continuations(context: key, limit: 12)
                    let modernTail = Set(a.dropFirst(6)).subtracting(b).filter { lex.isWord($0) }
                    let sacredTail = Set(b.dropFirst(6)).subtracting(a).filter { lex.isWord($0) }
                    if a.count == 12 && b.count == 12 && !modernTail.isEmpty && !sacredTail.isEmpty {
                        let full = lm.continuations(context: key, limit: 24)
                        precondition(Set(full) == Set(a).union(b))
                        precondition(full.count > 12)
                        interleavingWitness = [
                            "context": key, "modern": a, "sacred": b,
                            "modern_tail": modernTail.sorted(), "sacred_tail": sacredTail.sorted(),
                            "full": full, "truncated": lm.continuations(context: key, limit: 12),
                        ]
                        break
                    }
                }
            }
            let collectedKenLM = Set(evidence.filter { $0.sources[.kenLM] != nil }.map(\.word))
            kenLMExpected += expectedKenLM.count
            kenLMMissing += expectedKenLM.subtracting(collectedKenLM).count
            if baseline.contains(row.target) { cold += 1 }
            if !(domainLexicon ?? lex).isWord(row.target) { missing += 1 }
            if let target = evidence.first(where: { $0.word == row.target }) {
                eligible += 1
                for source in target.sources.keys { sourcePresence[source.rawValue, default: 0] += 1 }
            }
            c.record(row.target, after: p.previous, earlier: p.earlier)
            let learned = c.predictions(after: p.previous, earlier: p.earlier, context: row.context).map(\.text)
            if learned.contains(row.target) { once += 1 }
            if !(domainLexicon ?? lex).isWord(row.target),
                c.hebrewRanked(
                    prefix: String(row.target.prefix(2)), previous: p.previous, earlier: p.earlier, context: row.context
                ).contains(row.target)
            {
                prefixLeaks += 1
            }
            if c.correction(for: TypedWord(row.target, previous: p.previous), context: row.context) != nil {
                autoChanges += 1
            }
            c.record(row.target, after: p.previous, earlier: p.earlier)
            if c.predictions(after: p.previous, earlier: p.earlier, context: row.context).contains(where: {
                $0.text == row.target
            }) {
                twice += 1
            }
            if domain == "modern" {
                diagnostics.append([
                    "context": row.context, "target": row.target,
                    "cold": baseline, "once": learned, "candidate": evidence.contains { $0.word == row.target },
                ])
            }
        }
        let sortedSeconds = coldSeconds.sorted()
        func percentile(_ q: Double) -> Double {
            sortedSeconds[min(sortedSeconds.count - 1, Int(Double(sortedSeconds.count - 1) * q))]
        }
        results.append([
            "cold_prefix2_hits": prefix2Hits, "cold_prefix2_eligible": prefix2Eligible,
            "cold_prefix3_hits": prefix3Hits, "cold_prefix3_eligible": prefix3Eligible,
            "cold_prefix_literal_losses": literalLosses,
            "cold_host_p50_seconds": percentile(0.5), "cold_host_p95_seconds": percentile(0.95),
            "domain": domain, "mode": mode.rawValue, "total": rows.count, "cold3": cold,
            "after_one3": once, "after_two3": twice, "domain_oov": missing, "cold_candidate_coverage": eligible,
            "sources": sourcePresence, "kenlm_expected": kenLMExpected, "kenlm_missing": kenLMMissing,
            "prefix_weak_learning": prefixLeaks, "automatic_changes": autoChanges,
            "interleaving_witness": interleavingWitness, "diagnostics": diagnostics,
        ])
    }
}
print(String(decoding: try JSONSerialization.data(withJSONObject: results, options: [.sortedKeys]), as: UTF8.self))
