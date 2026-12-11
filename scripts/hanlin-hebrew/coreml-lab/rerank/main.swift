import CoreML
import Foundation

@testable import KeyboardCore

let args = CommandLine.arguments
let folder = URL(fileURLWithPath: args[1])
func bytes(_ n: String) throws -> Bytes {
    let d = try NSData(contentsOf: folder.appendingPathComponent(n), options: .mappedIfSafe)
    return Bytes(UnsafeRawBufferPointer(start: d.bytes, count: d.length), owner: d)
}
let lex = Lexicon(bytes: try bytes("he-dicta-noncommercial.lexicon"))!
let validity = HebrewValidityIndex(bytes: try bytes("he-dicta-valid.words"))!
let network = Network(bytes: try bytes("he-network-v3.network"))!
let corpus = CorpusContextIndex(bytes: try bytes("he-context-v3.contexts"))!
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
let curated = counts.mapValues { $0.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key) }
let tok = try DictaTokenizer(url: URL(fileURLWithPath: args[2]))
let cfg = MLModelConfiguration()
cfg.computeUnits = .cpuOnly
let model = try MLModel(contentsOf: URL(fileURLWithPath: args[3]), configuration: cfg)
let data = try JSONDecoder().decode([String: [[String]]].self, from: Data(contentsOf: URL(fileURLWithPath: args[4])))
let weights: [Double] = args.count > 5 ? [0, Double(args[5])!] : [0, 0.125, 0.25, 0.5, 0.75, 1, 1.5]
func p95(_ a: [Double]) -> Double {
    let s = a.sorted()
    return s[min(s.count - 1, Int(Double(s.count) * 0.95))]
}
for domain in data.keys.sorted() {
    let c = Corrector(
        source: lex, network: network, contextCandidates: curated, corpusContext: corpus, hebrewValidity: validity,
        legacyHebrewCorpus: legacy)
    var hits = Array(repeating: 0, count: weights.count)
    var first = hits
    var wins = hits
    var loss = hits
    var count = 0
    var eligible = 0
    var times: [Double] = []
    for pair in data[domain]! {
        try autoreleasepool {
            let context = pair[0]
            let target = pair[1]
            let preceding = Words.context(before: context[context.endIndex...], in: context)
            let baseline = Array(
                c.hebrewNextRanked(previous: preceding.previous, earlier: preceding.earlier, context: context).prefix(
                    12))
            let old = Array(baseline.prefix(3))
            let enc = tok.encode(context + "[MASK]")
            guard let index = enc.ids.firstIndex(of: tok.mask) else { return }
            let t = DispatchTime.now().uptimeNanoseconds
            let input = try MLDictionaryFeatureProvider(dictionary: [
                "input_ids": NativeModelProbe.tensor(enc.ids, shape: [1, 32]),
                "attention_mask": NativeModelProbe.tensor(enc.attention, shape: [1, 32]),
                "mask_index": NativeModelProbe.tensor([index], shape: [1]),
            ])
            let out = try model.prediction(from: input)
            let logits = try NativeModelProbe.floats(out.featureValue(for: "logits")!.multiArrayValue!)
            guard logits.count == 128000, logits.allSatisfy(\.isFinite) else {
                throw ProbeError.invalid("rerank logits")
            }
            var scored: [String: Float] = [:]
            for word in baseline {
                let p = tok.encode(word)
                if p.attention.reduce(0, +) == 3 && p.ids[1] > 5 { scored[word] = logits[p.ids[1]] }
            }
            for id in NativeModelProbe.top10(logits) {
                guard let word = tok.idToToken[id], Corrector.isHebrewWord(word), lex.isWord(word) else { continue }
                scored[word] = logits[id]
            }
            let neural = scored.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(12).map(
                \.key)
            let targetTokens = tok.encode(target)
            if targetTokens.attention.reduce(0, +) == 3 { eligible += 1 }
            count += 1
            for (i, weight) in weights.enumerated() {
                var score: [String: Double] = [:]
                for (rank, word) in baseline.enumerated() { score[word, default: 0] += 1 / Double(rank + 2) }
                if weight > 0 {
                    for (rank, word) in neural.enumerated() { score[word, default: 0] += weight / Double(rank + 2) }
                }
                let top = score.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(3).map(
                    \.key)
                if top.contains(target) { hits[i] += 1 }
                if top.first == target { first[i] += 1 }
                if top.contains(target) && !old.contains(target) { wins[i] += 1 }
                if !top.contains(target) && old.contains(target) { loss[i] += 1 }
            }
            times.append(NativeModelProbe.ms(t))
        }
    }
    print(
        "FUSION", domain, "n", count, "singleTokenTargets", eligible, "weights", weights, "top3", hits, "top1", first,
        "wins", wins, "losses", loss, "p95ms", p95(times))
}
