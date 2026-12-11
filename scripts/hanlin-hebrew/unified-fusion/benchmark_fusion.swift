import Foundation
import NivNativeAdapter

@testable import KeyboardCore

// Run against the actual compiled KeyboardCore. Development and frozen evaluation splits
// are separate. No UIKit system candidates, learned text, or device latency are measured.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func bytes(_ name: String) throws -> Bytes {
    let data = try NSData(contentsOf: folder.appendingPathComponent(name), options: .mappedIfSafe)
    return Bytes(UnsafeRawBufferPointer(start: data.bytes, count: data.length), owner: data)
}
let modernLM = KenLMHebrew(
    url: folder.appendingPathComponent("he-modern.klm"),
    proposals: CorpusContextIndex(bytes: try bytes("he-modern-kenlm.contexts")))!
let sacredLM = KenLMHebrew(
    url: folder.appendingPathComponent("he-sacred.klm"),
    proposals: CorpusContextIndex(bytes: try bytes("he-sacred-kenlm.contexts")))!
precondition(modernLM.order == 5 && sacredLM.order == 5)
let spelling = SymSpellHebrew(index: HebrewDeleteIndex(bytes: try bytes("he-symspell.nss"))!)
print("LOADED", modernLM.order, sacredLM.order, spelling.index.wordCount, spelling.index.entryCount)
print(
    "SMOKE", modernLM.lift(context: "חברי", word: "הכנסת"), sacredLM.lift(context: "אמר", word: "רב"),
    spelling.candidates(for: "מקלדט").map(\.text))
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
    CommandLine.arguments.count > 3 ? Array(CommandLine.arguments.dropFirst(3)) : ["legacy", "unified"]

for configuration in configurations {
    let enabled = configuration != "no-kenlm"
    let policy: HebrewFusionPolicy =
        configuration == "legacy" ? .legacy : configuration.hasPrefix("cal-") ? .calibrated : .unified
    let touchWeight = configuration.hasPrefix("cal-") ? Double(configuration.dropFirst(4))! : 1.2
    for domain in samples.keys.sorted() {
        let rows = samples[domain]!
        let strict: HebrewPredictionMode = domain == "modern" ? .modern : .sacred
        for mode: HebrewPredictionMode in [strict, .mixed] {
            let suffix = "-expanded"
            let domainLexicon =
                mode == .mixed
                ? nil
                : Lexicon(bytes: try bytes("he-" + (mode == .modern ? "modern" : "sacred") + suffix + ".lexicon"))!
            let lex = new
            let lm: (any HebrewContextSupplement)?
            if !enabled {
                lm = nil
            } else {
                switch mode {
                case .modern: lm = modernLM
                case .sacred: lm = sacredLM
                case .mixed: lm = MixedKenLMHebrew(modern: modernLM, sacred: sacredLM)
                }
            }
            let c = Corrector(
                source: lex, network: configuration == "no-neural" ? nil : net,
                contextCandidates: contexts, corpusContext: corpus, hebrewValidity: valid,
                legacyHebrewCorpus: configuration == "no-legacy" ? nil : legacy,
                hebrewAdditionalCorpus: configuration == "no-expanded-context" ? nil : extra,
                hebrewContextSupplement: lm, hebrewSpellingSupplement: configuration == "no-symspell" ? nil : spelling,
                hebrewPredictionMode: mode, hebrewDomainLexicon: domainLexicon, hebrewFusionPolicy: policy,
                hebrewTouchRankWeight: touchWeight)
            var next1 = 0
            var next3 = 0
            var nextTotal = 0
            var coverage = 0
            var hits = [0, 0, 0]
            var first = [0, 0, 0]
            var totals = [0, 0, 0]
            var barHits = [0, 0, 0]
            var barElapsed: [Double] = []
            var validBarChanges = 0
            var typoTraceTotal = 0
            var typoTraceHit = 0
            var typoTraceBoth = 0
            var elapsed: [Double] = []
            var typoTotal = 0
            var typoBar = 0
            var typoNative = 0
            var typoAuto = 0
            var validAuto = 0
            var spellingElapsed: [Double] = []
            let typoLetters = Array("אבגדהוזחטיכלמנסעפצקרשת")
            for row in rows {
                let ctx = row[0]
                let target = CorpusContextIndex.normalized(row[1])
                guard Corrector.isHebrewWord(target), !target.isEmpty else { continue }
                let p = Words.context(before: ctx[ctx.endIndex...], in: ctx)
                let rankingLex = domainLexicon ?? lex
                if rankingLex.isWord(target) { coverage += 1 }
                if target.count >= 4 && target.count <= 14 && rankingLex.isWord(target) {
                    // Fixed, reproducible edit types; do not choose them based on results.
                    var chars = Array(target)
                    let at = (row[0].utf8.count + target.count) % chars.count
                    switch row[0].utf8.count % 4 {
                    case 0: chars.remove(at: at)
                    case 1: chars.insert(chars[at], at: at)
                    case 2:
                        let i = min(at, chars.count - 2)
                        chars.swapAt(i, i + 1)
                    default: chars[at] = typoLetters[(row[0].utf8.count + at) % typoLetters.count]
                    }
                    let typo = String(chars)
                    if typo != target && !lex.isWord(typo) && !valid.contains(typo) {
                        typoTotal += 1
                        if enabled {
                            let start = DispatchTime.now().uptimeNanoseconds
                            let guesses = spelling.candidates(for: typo)
                            spellingElapsed.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
                            if guesses.contains(where: { $0.text == target }) { typoNative += 1 }
                        }
                        let w = TypedWord(typo, previous: p.previous)
                        let r = c.suggestions(for: w, context: ctx, correcting: true, applying: true, guessing: true)
                        if r.contains(where: { $0.text == target }) { typoBar += 1 }
                        if policy != .legacy {
                            let trace = c.hebrewFusedSuggestions(
                                for: w, context: ctx, correcting: true, applying: true, guessing: true)
                            typoTraceTotal += 1
                            if let item = trace.ranked.first(where: { $0.word == target }) {
                                typoTraceHit += 1
                                if item.sources[.symSpell] != nil && item.sources[.touch] != nil { typoTraceBoth += 1 }
                            }
                        }
                        if c.correction(for: w, context: ctx) == target { typoAuto += 1 }
                    }
                    if c.correction(for: TypedWord(target, previous: p.previous), context: ctx) != nil {
                        validAuto += 1
                    }
                }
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
                    let begin = DispatchTime.now().uptimeNanoseconds
                    let bar = c.suggestions(
                        for: TypedWord(prefix, previous: p.previous), context: ctx, correcting: true, applying: true,
                        guessing: true)
                    barElapsed.append(Double(DispatchTime.now().uptimeNanoseconds - begin) / 1e6)
                    if bar.dropFirst().contains(where: { $0.text == target }) { barHits[k - 1] += 1 }
                    if bar.first?.text != prefix { validBarChanges += 1 }
                }
            }
            elapsed.sort()
            let p95 = elapsed.isEmpty ? 0 : elapsed[min(elapsed.count - 1, Int(Double(elapsed.count) * 0.95))]
            spellingElapsed.sort()
            let spellP95 =
                spellingElapsed.isEmpty
                ? 0 : spellingElapsed[min(spellingElapsed.count - 1, Int(Double(spellingElapsed.count) * 0.95))]
            barElapsed.sort()
            let barP95 =
                barElapsed.isEmpty ? 0 : barElapsed[min(barElapsed.count - 1, Int(Double(barElapsed.count) * 0.95))]
            let result: [String: Any] = [
                "bar_prefix2": barHits, "bar_p95_ms": barP95, "literal_errors": validBarChanges,
                "typo_pool_total": typoTraceTotal, "typo_pool_hit": typoTraceHit,
                "typo_pool_symspell_touch": typoTraceBoth, "typo_total": typoTotal, "typo_bar": typoBar,
                "typo_symspell_top16": typoNative, "typo_auto": typoAuto, "valid_auto_changes": validAuto,
                "spelling_p95_ms": spellP95, "configuration": configuration, "domain": domain, "mode": mode.rawValue,
                "coverage": coverage, "next_total": nextTotal, "next1": next1, "next3": next3, "prefix1": first,
                "prefix2": hits, "prefix_total": totals, "prefix_p95_ms": p95,
            ]
            print(
                String(
                    decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self)
            )
            fflush(stdout)
        }
    }
}
