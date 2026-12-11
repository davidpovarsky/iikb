import Foundation

@testable import KeyboardCore

struct Sample: Decodable {
    let id: String
    let kind: String
    let context: String
    let typed: String
    let expected: String
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func bytes(_ name: String) throws -> Bytes {
    let data = try NSData(contentsOf: folder.appendingPathComponent(name), options: .mappedIfSafe)
    return Bytes(UnsafeRawBufferPointer(start: data.bytes, count: data.length), owner: data)
}
let lex = Lexicon(bytes: try bytes("he-dicta-noncommercial.lexicon"))!
let valid = HebrewValidityIndex(bytes: try bytes("he-dicta-valid.words"))!
let net = Network(bytes: try bytes("he-network-v3.network"))!
let corpus = CorpusContextIndex(bytes: try bytes("he-context-v3.contexts"))!
let legacy = CorpusContextIndex(bytes: try bytes("he.contexts"))!
var counts: [String: [String: Int]] = [:]
for line in try String(contentsOf: folder.appendingPathComponent("he-context.txt"), encoding: .utf8).split(
    whereSeparator: \.isNewline)
{
    let w = line.split(separator: " ").map(String.init)
    for i in w.indices where i > 0 {
        counts[w[i - 1], default: [:]][w[i], default: 0] += 1
        if i > 1 { counts[w[i - 2] + " " + w[i - 1], default: [:]][w[i], default: 0] += 1 }
    }
}
let contexts = counts.mapValues {
    $0.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
}
let samples = try JSONDecoder().decode(
    [Sample].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
for mode in HebrewPredictionMode.allCases {
    let domain =
        mode == .mixed ? nil : Lexicon(bytes: try bytes(mode == .modern ? "he-modern.lexicon" : "he-sacred.lexicon"))!
    let c = Corrector(
        source: lex, network: net, contextCandidates: contexts, corpusContext: corpus, hebrewValidity: valid,
        legacyHebrewCorpus: legacy, hebrewPredictionMode: mode, hebrewDomainLexicon: domain)
    var settings = KeyboardSettings.initial
    settings.languages = [.hebrew]
    let layout = Layouts.layout(
        for: LayoutContext(device: .pad, layer: .letters, screen: Size(width: 834, height: 1194), settings: settings))
    c.grid = KeyGrid(
        layout, width: 834,
        metrics: GridMetrics(
            columns: 12, sideInset: 4, keyGap: 5, rowGap: 8, keyHeight: 53, numberRowHeight: 35, topInset: 0),
        signature: "niv-core-probe")
    for s in samples where s.kind != "sentence" {
        let preceding = Words.context(before: s.context[s.context.endIndex...], in: s.context)
        let word = TypedWord(s.typed, previous: preceding.previous)
        let suggestions: [Suggestion]
        let correction: String?
        if s.kind == "next" {
            let ctx = s.context + s.typed
            let p = Words.context(before: ctx[ctx.endIndex...], in: ctx)
            suggestions = c.predictions(after: p.previous, earlier: p.earlier, context: ctx)
            correction = nil
        } else {
            suggestions = c.suggestions(for: word, context: s.context, correcting: true, applying: true, guessing: true)
            correction = s.kind == "typo" ? c.correction(for: word, context: s.context) : nil
        }
        let row: [String: Any] = [
            "mode": mode.rawValue, "id": s.id, "kind": s.kind, "target": s.expected,
            "suggestions": suggestions.map(\.text), "correction": correction ?? "",
        ]
        print(
            String(
                decoding: try JSONSerialization.data(
                    withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self))
    }
}
