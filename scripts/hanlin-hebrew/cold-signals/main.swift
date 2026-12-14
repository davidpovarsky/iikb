import Foundation
import NivNativeAdapter

@testable import KeyboardCore

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func bytes(_ name: String) throws -> Bytes {
    let data = try NSData(contentsOf: folder.appendingPathComponent(name), options: .mappedIfSafe)
    return Bytes(UnsafeRawBufferPointer(start: data.bytes, count: data.length), owner: data)
}
precondition(CommandLine.arguments.count == 3)
let modernFolder = folder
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

var rows: [[String: Any]] = []
let featureNames = [
    "full", "without_kenlm", "primary_corpus", "combined_corpus", "additional_corpus",
    "lexical", "neural", "prior", "kenlm_lift",
]
for mode in HebrewPredictionMode.allCases {
    let domainLexicon: Lexicon? =
        mode == .mixed
        ? nil
        : Lexicon(bytes: try bytes("he-" + (mode == .modern ? "modern" : "sacred") + "-expanded.lexicon"))!
    let lm: any HebrewContextSupplement
    switch mode {
    case .modern: lm = modernLM
    case .mixed: lm = MixedKenLMHebrew(modern: modernLM, sacred: sacredLM)
    case .sacred: lm = sacredLM
    }
    for (caseIndex, row) in samples.enumerated() {
        if row.domain == "modern" && mode == .sacred { continue }
        if row.domain == "torah" && mode == .modern { continue }
        let c = Corrector(
            source: lex, network: net, contextCandidates: contexts, corpusContext: corpus,
            hebrewValidity: valid, legacyHebrewCorpus: legacy, hebrewAdditionalCorpus: extra,
            hebrewContextSupplement: lm, hebrewSpellingSupplement: spelling,
            hebrewPredictionMode: mode, hebrewDomainLexicon: domainLexicon)
        let p = Words.context(before: row.context[row.context.endIndex...], in: row.context)
        let prepared = c.hebrewScoring(
            previous: p.previous, earlier: p.earlier, context: row.context,
            includeSingleObservations: true)
        let pool = c.hebrewPrefixEvidence(
            prefix: "", previous: p.previous, earlier: p.earlier, context: row.context,
            includeSingleObservations: true, prepared: prepared)
        let actual = c.predictions(after: p.previous, earlier: p.earlier, context: row.context).map(\.text)
        let keys = c.hebrewKeys(previous: p.previous, earlier: p.earlier, context: row.context)
        let primary = corpus.hebrewDistribution(keys: keys, mode: mode)
        let additional = extra.hebrewDistribution(keys: keys, mode: mode)
        var combined = primary
        if !additional.isEmpty {
            let weight = combined.isEmpty ? 0.65 : 0.40
            for word in Array(combined.keys) { combined[word]! *= 1 - weight }
            for (word, mass) in additional { combined[word, default: 0] += weight * mass }
        }
        var curated: [String: Double] = [:]
        for key in keys {
            guard mode == .mixed, let words = contexts[key], !words.isEmpty else { continue }
            let total = words.indices.reduce(0.0) { $0 + 1 / Double($1 + 1) }
            let trust = key.contains(" ") ? 0.13 : 0.06
            for word in curated.keys { curated[word]! *= 1 - trust }
            for (index, word) in words.enumerated() {
                curated[word, default: 0] += trust / (Double(index + 1) * total)
            }
        }
        let corpusMass = min(1, combined.values.reduce(0, +))
        let curatedMass = min(1, curated.values.reduce(0, +))
        let model = c.languageModel(c.lexicon!)
        let expected = mode == .mixed ? c.expected(after: row.context) : nil
        let predict = model.predictor(after: p.previous, earlier: p.earlier, expected: expected)
        precondition(c.memory.total == 0)
        var signals: [String: [String: Double]] = [:]
        var sourcePresence: [String: [String]] = [:]
        var maximumDifference = 0.0
        for item in pool {
            let word = item.word
            let lexical = max(1e-20, model.lexical(word))
            let neural = min(1, max(0, Math.exp(predict(word))))
            let prior = 0.72 * neural + 0.28 * lexical
            let fromCorpus = (1 - corpusMass) * prior + combined[word, default: 0]
            let fromCurated = (1 - curatedMass) * fromCorpus + curated[word, default: 0]
            let base = Math.log(max(1e-20, fromCurated))
            let lift = keys.last.map { lm.lift(context: $0, word: word) } ?? 0
            let boundedLift = lift.isFinite ? min(6, max(0, lift)) : 0
            let reconstructed = base + 0.25 * boundedLift
            let difference = abs(reconstructed - item.score)
            maximumDifference = max(maximumDifference, difference)
            precondition(difference < 1e-9, "Feature decomposition differs from original product scorer")
            signals[word] = [
                "full": item.score, "without_kenlm": base,
                "primary_corpus": primary[word, default: 0],
                "combined_corpus": combined[word, default: 0],
                "additional_corpus": additional[word, default: 0],
                "lexical": lexical, "neural": neural, "prior": prior, "kenlm_lift": boundedLift,
            ]
            sourcePresence[word] = item.sources.keys.map(\.rawValue).sorted()
        }
        let words = pool.map(\.word)
        var targetRanks: [String: Int] = [:]
        var topThree: [String: [String]] = [:]
        for feature in featureNames {
            let order = words.sorted {
                let a = signals[$0]![feature]!
                let b = signals[$1]![feature]!
                return a == b ? $0 < $1 : a > b
            }
            targetRanks[feature] = order.firstIndex(of: row.target).map { $0 + 1 } ?? 0
            topThree[feature] = Array(order.prefix(3))
        }
        let layers: [[String: Any]] = keys.map { key in
            let a = corpus.hebrewDistribution(keys: [key], mode: mode)
            let b = extra.hebrewDistribution(keys: [key], mode: mode)
            return [
                "order": key.split(separator: " ").count,
                "primary_mass": a.values.reduce(0, +), "additional_mass": b.values.reduce(0, +),
                "primary_target": a[row.target, default: 0], "additional_target": b[row.target, default: 0],
                "primary_count": a.count, "additional_count": b.count,
            ]
        }
        let candidateRows: [[Any]] = words.map { word in
            [word, sourcePresence[word]!] + featureNames.map { signals[word]![$0]! as Any }
        }
        rows.append([
            "case_index": caseIndex, "domain": row.domain, "mode": mode.rawValue,
            "context": row.context, "target": row.target, "actual": actual,
            "pool": words.count, "target_in_pool": words.contains(row.target),
            "target_ranks": targetRanks, "top_three_by_signal": topThree,
            "target_sources": sourcePresence[row.target] ?? [],
            "layers": layers, "corpus_mass": corpusMass, "curated_mass": curatedMass,
            "maximum_score_reconstruction_error": maximumDifference,
            "candidate_feature_rows": candidateRows,
        ])
    }
}
let result: [String: Any] = [
    "schema": "niv-cold-signal-decomposition/1",
    "candidate_columns": ["word", "sources"] + featureNames,
    "original_models_only": true, "product_mutated": false,
    "signal_only_rankings_are_diagnostics": true, "rows": rows,
]
print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self))
