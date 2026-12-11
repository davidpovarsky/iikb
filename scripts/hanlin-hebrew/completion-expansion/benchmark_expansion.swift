import Foundation

@testable import KeyboardCore

// Run against the actual compiled KeyboardCore. Development and frozen evaluation splits
// are separate. No UIKit system candidates, learned text, or device latency are measured.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func bytes(_ name: String) throws -> Bytes {
    let data = try NSData(contentsOf: folder.appendingPathComponent(name), options: .mappedIfSafe)
    return Bytes(UnsafeRawBufferPointer(start: data.bytes, count: data.length), owner: data)
}
let old = Lexicon(bytes: try bytes("he-dicta-noncommercial.lexicon"))!
let new = Lexicon(bytes: try bytes("he-mixed-expanded.lexicon"))!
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
let samples = try JSONDecoder().decode(
    [String: [[String]]].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
let configurations =
    CommandLine.arguments.count > 3 ? Array(CommandLine.arguments.dropFirst(3)) : ["base", "lex", "full"]

for configuration in configurations {
    let expanded = configuration != "base"
    for domain in samples.keys.sorted() {
        let rows = samples[domain]!
        let strict: HebrewPredictionMode = domain == "modern" ? .modern : .sacred
        for mode: HebrewPredictionMode in [strict, .mixed] {
            let suffix = expanded ? "-expanded" : ""
            let domainLexicon =
                mode == .mixed
                ? nil
                : Lexicon(bytes: try bytes("he-" + (mode == .modern ? "modern" : "sacred") + suffix + ".lexicon"))!
            let lex = expanded ? new : old
            let c = Corrector(
                source: lex, network: net, contextCandidates: contexts, corpusContext: corpus, hebrewValidity: valid,
                legacyHebrewCorpus: legacy, hebrewAdditionalCorpus: configuration == "full" ? extra : nil,
                hebrewPredictionMode: mode, hebrewDomainLexicon: domainLexicon)
            var next1 = 0
            var next3 = 0
            var nextTotal = 0
            var coverage = 0
            var hits = [0, 0, 0]
            var first = [0, 0, 0]
            var totals = [0, 0, 0]
            var elapsed: [Double] = []
            for row in rows {
                let ctx = row[0]
                let target = CorpusContextIndex.normalized(row[1])
                guard Corrector.isHebrewWord(target), !target.isEmpty else { continue }
                let p = Words.context(before: ctx[ctx.endIndex...], in: ctx)
                let rankingLex = domainLexicon ?? lex
                if rankingLex.isWord(target) { coverage += 1 }
                let next = c.hebrewNextRanked(previous: p.previous, earlier: p.earlier, context: ctx)
                nextTotal += 1
                if next.first == target { next1 += 1 }
                if next.prefix(3).contains(target) { next3 += 1 }
                for k in 1...3 where target.count > k {
                    let prefix = String(target.prefix(k))
                    let start = DispatchTime.now().uptimeNanoseconds
                    let rank = c.hebrewRanked(prefix: prefix, previous: p.previous, earlier: p.earlier, context: ctx)
                    elapsed.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
                    totals[k - 1] += 1
                    if rank.first == target { first[k - 1] += 1 }
                    if rank.prefix(2).contains(target) { hits[k - 1] += 1 }
                }
            }
            elapsed.sort()
            let p95 = elapsed.isEmpty ? 0 : elapsed[min(elapsed.count - 1, Int(Double(elapsed.count) * 0.95))]
            let result: [String: Any] = [
                "configuration": configuration, "domain": domain, "mode": mode.rawValue, "coverage": coverage,
                "next_total": nextTotal, "next1": next1, "next3": next3, "prefix1": first, "prefix2": hits,
                "prefix_total": totals, "prefix_p95_ms": p95,
            ]
            print(
                String(
                    decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self)
            )
            fflush(stdout)
        }
    }
}
