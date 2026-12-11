import Foundation

@testable import KeyboardCore

guard CommandLine.arguments.count == 4 || CommandLine.arguments.count == 5 else {
    fatalError("usage: benchmark_v3 <language-directory> <cases.json> <legacy|weighted> [network-file]")
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let cases = URL(fileURLWithPath: CommandLine.arguments[2])
let mode = CommandLine.arguments[3]
func bytes(_ url: URL) throws -> Bytes {
    let d = try NSData(contentsOf: url, options: .mappedIfSafe)
    return Bytes(UnsafeRawBufferPointer(start: d.bytes, count: d.length), owner: d)
}
func resource(_ file: String) throws -> Bytes { try bytes(folder.appendingPathComponent(file)) }
let lex = Lexicon(bytes: try resource("he-dicta-noncommercial.lexicon"))!
let validity = HebrewValidityIndex(bytes: try resource("he-dicta-valid.words"))!
let net = Network(
    bytes: CommandLine.arguments.count == 5
        ? try bytes(URL(fileURLWithPath: CommandLine.arguments[4]))
        : try resource("he.network"))!
let corpus = CorpusContextIndex(bytes: try resource(mode == "weighted" ? "he-context-v3.contexts" : "he.contexts"))!
precondition(corpus.isWeighted == (mode == "weighted"))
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
var settings = KeyboardSettings.initial
settings.languages = [.hebrew]
let layout = Layouts.layout(
    for: LayoutContext(device: .pad, layer: .letters, screen: Size(width: 834, height: 1194), settings: settings))
let grid = KeyGrid(
    layout, width: 834,
    metrics: GridMetrics(
        columns: 12, sideInset: 4, keyGap: 5, rowGap: 8, keyHeight: 53, numberRowHeight: 35, topInset: 0),
    signature: "hebrew-benchmark-v3")
let data = try JSONDecoder().decode([String: [[String]]].self, from: Data(contentsOf: cases))
print("PACK", mode, lex.wordCount, validity.count, net.words, corpus.count)
func p95(_ v: [Double]) -> Double {
    let s = v.sorted()
    return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * 0.95))]
}
for domain in data.keys.sorted() {
    let corrector = Corrector(
        source: lex, network: net, contextCandidates: curated, corpusContext: corpus, hebrewValidity: validity,
        legacyHebrewCorpus: mode == "weighted" ? CorpusContextIndex(bytes: try resource("he.contexts")) : nil)
    corrector.grid = grid
    var n1 = 0
    var n3 = 0
    var p1 = 0
    var p2 = 0
    var pc = 0
    var covered = 0
    var valid = 0
    var nLatency: [Double] = []
    var pLatency: [Double] = []
    for pair in data[domain]! {
        precondition(pair.count == 2)
        let context = pair[0]
        let target = pair[1]
        let preceding = Words.context(before: context[context.endIndex...], in: context)
        let prev = preceding.previous
        let earlier = preceding.earlier
        if lex.isWord(target) { covered += 1 }
        if validity.contains(target) { valid += 1 }
        let t = DispatchTime.now().uptimeNanoseconds
        let next = corrector.predictions(after: prev, earlier: earlier, context: context).map(\.text)
        nLatency.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
        if next.first == target { n1 += 1 }
        if next.contains(target) { n3 += 1 }
        if target.count > 1 {
            let prefix = String(target.prefix(min(2, target.count - 1)))
            pc += 1
            let t = DispatchTime.now().uptimeNanoseconds
            let options = corrector.suggestions(
                for: TypedWord(prefix, previous: prev), context: context, correcting: true, applying: false,
                guessing: true
            ).dropFirst().map(\.text)
            pLatency.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
            if options.first == target { p1 += 1 }
            if options.contains(target) { p2 += 1 }
        }
    }
    print(
        "METRIC", domain, "next1", n1, "next3", n3, "nextN", data[domain]!.count, "prefix1", p1, "prefix2", p2,
        "prefixN", pc, "ranked", covered, "valid", valid, "nextP95ms", p95(nLatency), "prefixP95ms", p95(pLatency))
}
