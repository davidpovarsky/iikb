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
let index = try DictaMorphologyIndex(url: URL(fileURLWithPath: args[2]))
let cases = try JSONDecoder().decode([String: [[String]]].self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
struct Agreement {
    let genders: Set<String>?
    let numbers: Set<String>?
    let persons: Set<String>?
}
func gender(_ v: String?) -> Set<String>? {
    switch v {
    case "FEMININE": return ["F"]
    case "MASCULINE": return ["M"]
    case "MASCULINEFEMININE": return ["M", "F"]
    default: return nil
    }
}
func number(_ v: String?) -> Set<String>? {
    switch v {
    case "SINGULAR": return ["S"]
    case "PLURAL", "DUAL": return ["P"]
    case "SINGULARPLURAL": return ["S", "P"]
    default: return nil
    }
}
func person(_ v: String?) -> Set<String>? {
    switch v {
    case "1": return ["1"]
    case "2": return ["2"]
    case "3": return ["3"]
    case "ANY": return ["1", "2", "3"]
    default: return nil
    }
}
let pronouns: [String: Agreement] = [
    "אני": Agreement(genders: nil, numbers: ["S"], persons: ["1"]),
    "אנחנו": Agreement(genders: nil, numbers: ["P"], persons: ["1"]),
    "אתה": Agreement(genders: ["M"], numbers: ["S"], persons: ["2"]),
    // את is also the accusative marker; deliberately abstain.
    "אתם": Agreement(genders: ["M"], numbers: ["P"], persons: ["2"]),
    "אתן": Agreement(genders: ["F"], numbers: ["P"], persons: ["2"]),
    "הוא": Agreement(genders: ["M"], numbers: ["S"], persons: ["3"]),
    "היא": Agreement(genders: ["F"], numbers: ["S"], persons: ["3"]),
    "הם": Agreement(genders: ["M"], numbers: ["P"], persons: ["3"]),
    "הן": Agreement(genders: ["F"], numbers: ["P"], persons: ["3"]),
]
var cache: [String: [DictaMorphologyIndex.Analysis]] = [:]
@MainActor func analyses(_ word: String, _ genre: String) throws -> [DictaMorphologyIndex.Analysis] {
    let k = genre + "|" + word
    if let a = cache[k] { return a }
    let raw = try index.options(word, genre: genre)
    let a = raw.first.map { f in raw.filter { $0.rank == f.rank } } ?? []
    // Bounded cache only for this benchmark; production must use an eviction policy.
    if cache.count >= 4000 { cache.removeAll(keepingCapacity: true) }
    cache[k] = a
    return a
}
func confidentNoun(_ a: [DictaMorphologyIndex.Analysis]) -> Agreement? {
    guard !a.isEmpty, a.allSatisfy({ $0.morphology["pos"] == "NOUN" && $0.morphology["status"] != "CONSTRUCT" }) else {
        return nil
    }
    let gs = a.compactMap { gender($0.morphology["gender"]) }
    let ns = a.compactMap { number($0.morphology["number"]) }
    guard gs.count == a.count, ns.count == a.count else { return nil }
    let g = gs.reduce(into: Set<String>()) { $0.formUnion($1) }
    let n = ns.reduce(into: Set<String>()) { $0.formUnion($1) }
    guard g.count == 1, n.count == 1 else { return nil }
    return Agreement(genders: g, numbers: n, persons: nil)
}
func compatibility(_ row: DictaMorphologyIndex.Analysis, _ expected: Agreement, _ mode: String) -> Int? {
    let m = row.morphology
    guard row.prefix.isEmpty || row.function?["def"] == true else { return nil }
    if mode == "noun" {
        guard m["pos"] == "ADJECTIVE" else { return nil }
    } else {
        guard m["pos"] == "VERB" || m["pos"] == "ADJECTIVE" || m["pos"] == "PARTICIPLE" || m["pos"] == "COPULA" else {
            return nil
        }
        if ["TOINFINITIVE", "BAREINFINITIVE", "IMPERATIVE"].contains(m["tense"] ?? "") { return nil }
    }
    var comparisons = 0
    let pairs: [(Set<String>?, Set<String>?)] = [
        (expected.genders, gender(m["gender"])), (expected.numbers, number(m["number"])),
        (expected.persons, person(m["person"])),
    ]
    for (a, b) in pairs {
        if let a, let b {
            comparisons += 1
            if a.isDisjoint(with: b) { return -1 }
        }
    }
    return comparisons > 0 ? 1 : nil
}
func score(_ rows: [DictaMorphologyIndex.Analysis], _ agreement: Agreement, _ mode: String) -> Int {
    guard !rows.isEmpty else { return 0 }
    let s = rows.compactMap { compatibility($0, agreement, mode) }
    // A non-comparable reading means the apparent error may be legitimate.
    guard s.count == rows.count else { return 0 }
    return s.allSatisfy { $0 == -1 } ? -1 : s.allSatisfy { $0 == 1 } ? 1 : 0
}
let variants = ["baseline", "pronoun-strict", "noun-strict", "both-strict"]
for domain in cases.keys.sorted() {
    let genre = domain == "modern" ? "Modern" : domain == "torah" ? "Rabbinic" : "Talmud"
    let c = Corrector(
        source: lex, network: network, contextCandidates: curated, corpusContext: corpus, hebrewValidity: validity,
        legacyHebrewCorpus: legacy)
    var top1 = Array(repeating: 0, count: variants.count)
    var top3 = top1
    var changed = top1
    var wins = top1
    var loss = top1
    var eligible = 0
    for pair in cases[domain]! {
        let context = pair[0]
        let target = pair[1]
        let prev = Words.context(before: context[context.endIndex...], in: context)
        let base = Array(c.hebrewNextRanked(previous: prev.previous, earlier: prev.earlier, context: context).prefix(3))
        var results = Array(repeating: base, count: variants.count)
        if let word = prev.previous, base.count >= 2 {
            let p = pronouns[word]
            let n = try confidentNoun(analyses(word, genre))
            for i in 1..<variants.count {
                var a: Agreement?
                var mode = ""
                if i == 1 || i == 3, let p {
                    a = p
                    mode = "pronoun"
                } else if i == 2 || i == 3, let n {
                    a = n
                    mode = "noun"
                }
                if let a {
                    let scored = try base.map { score(try analyses($0, genre), a, mode) }
                    if scored[0] < 0, let j = scored.firstIndex(of: 1) {
                        results[i].remove(at: j)
                        results[i].insert(base[j], at: 0)
                    }
                }
            }
            if p != nil || n != nil { eligible += 1 }
        }
        for i in results.indices {
            let a = results[i]
            if a.first == target { top1[i] += 1 }
            if a.contains(target) { top3[i] += 1 }
            if a != base { changed[i] += 1 }
            if a.first == target && base.first != target { wins[i] += 1 }
            if a.first != target && base.first == target { loss[i] += 1 }
            precondition(Set(a) == Set(base))
        }
    }
    print(
        domain, "n", cases[domain]!.count, "eligible", eligible, "variants", variants, "top1", top1, "top3", top3,
        "changes", changed, "wins", wins, "losses", loss)
}
