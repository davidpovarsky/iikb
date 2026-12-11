import Foundation

@testable import KeyboardCore

guard CommandLine.arguments.count == 5 else {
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

let native = LatinIMESuggestions(dictionary: folder.appendingPathComponent("iw-native.dict"))!
print("NATIVE WORD", native.probability(of: "שלום") ?? -1)
func singleEdit(_ a: String, _ b: String) -> Bool {
    let x = Array(a)
    let y = Array(b)
    if x == y || abs(x.count - y.count) > 1 { return false }
    if x.count == y.count {
        let diff = x.indices.filter { x[$0] != y[$0] }
        return diff.count == 1
            || (diff.count == 2 && diff[1] == diff[0] + 1 && x[diff[0]] == y[diff[1]] && x[diff[1]] == y[diff[0]])
    }
    let longer = x.count > y.count ? x : y
    let shorter = x.count > y.count ? y : x
    let at = shorter.indices.first { longer[$0] != shorter[$0] } ?? shorter.count
    return Array(longer[..<at]) + Array(longer[(at + 1)...]) == shorter
}
func typed(_ word: String, previous: String?) -> TypedWord {
    let taps = word.compactMap { ch -> Tap? in
        guard let f = grid.frame(of: String(ch)) else { return nil }
        return Tap(x: f.midX, y: f.midY, key: String(ch))
    }
    return TypedWord(word, taps: taps.count == word.count ? taps : [], previous: previous)
}
func percentile(_ v: [Double]) -> Double {
    let s = v.sorted()
    return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * 0.95))]
}
for domain in data.keys.sorted() {
    let c = Corrector(
        source: lex, network: net, contextCandidates: curated, corpusContext: corpus, hebrewValidity: validity,
        legacyHebrewCorpus: CorpusContextIndex(bytes: try resource("he.contexts")))
    let hybridCorrector = Corrector(
        source: lex, network: net, contextCandidates: curated, corpusContext: corpus, hebrewValidity: validity,
        legacyHebrewCorpus: CorpusContextIndex(bytes: try resource("he.contexts")), hebrewNativeSupplement: native)
    c.grid = grid
    hybridCorrector.grid = grid
    var prefixN = 0
    var oldPrefix = 0
    var nativePrefix = 0
    var hybridPrefix = 0
    var typoN = 0
    var oldTypo = 0
    var nativeTypo = 0
    var hybridTypo = 0
    var changed = 0
    var improved = 0
    var regressed = 0
    var times: [Double] = []
    func evaluate(_ word: String, _ target: String, _ ctx: String, _ prev: String?, _ isPrefix: Bool) {
        let t = typed(word, previous: prev)
        let old = Array(
            c.suggestions(for: t, context: ctx, correcting: true, applying: false, guessing: true).dropFirst().map(
                \.text))
        let start = DispatchTime.now().uptimeNanoseconds
        let all = native.candidates(for: t, grid: grid).map(\.text).filter { $0 != word && Corrector.isHebrewWord($0) }
        times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
        let standalone = Array(all.filter { isPrefix ? $0.hasPrefix(word) : singleEdit(word, $0) }.prefix(2))
        let hybrid = Array(
            hybridCorrector.suggestions(for: t, context: ctx, correcting: true, applying: false, guessing: true)
                .dropFirst().map(\.text))
        if hybrid != old { changed += 1 }
        if hybrid.contains(target) && !old.contains(target) { improved += 1 }
        if old.contains(target) && !hybrid.contains(target) { regressed += 1 }
        if isPrefix {
            prefixN += 1
            oldPrefix += old.contains(target) ? 1 : 0
            nativePrefix += standalone.contains(target) ? 1 : 0
            hybridPrefix += hybrid.contains(target) ? 1 : 0
        } else {
            typoN += 1
            oldTypo += old.contains(target) ? 1 : 0
            nativeTypo += standalone.contains(target) ? 1 : 0
            hybridTypo += hybrid.contains(target) ? 1 : 0
        }
    }
    for (i, pair) in data[domain]!.enumerated() {
        let ctx = pair[0]
        let target = pair[1]
        let prev = Words.context(before: ctx[ctx.endIndex...], in: ctx).previous
        guard Corrector.isHebrewWord(target), target.count >= 4 else { continue }
        evaluate(String(target.prefix(min(3, target.count - 1))), target, ctx, prev, true)
        var a = Array(target)
        let pos = 1 + i % (a.count - 2)
        switch i % 4 {
        case 0: a.insert(a[pos], at: pos)
        case 1: a.remove(at: pos)
        case 2: a.swapAt(pos, pos + 1)
        default: a[pos] = "א"
        }
        let typo = String(a)
        if typo != target && !lex.isWord(typo) && !validity.contains(typo) {
            evaluate(typo, target, ctx, prev, false)
        }
    }
    print(
        "RESULT", domain, "prefix", prefixN, oldPrefix, nativePrefix, hybridPrefix, "typo", typoN, oldTypo, nativeTypo,
        hybridTypo, "changed", changed, "wins", improved, "losses", regressed, "nativeP95ms", percentile(times))
}
