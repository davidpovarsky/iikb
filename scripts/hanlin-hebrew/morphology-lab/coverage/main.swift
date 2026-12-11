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
let idx = try DictaMorphologyIndex(url: URL(fileURLWithPath: args[2]))
let data = try JSONDecoder().decode([String: [[String]]].self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
func known(_ text: String) -> Bool { lex.isWord(text) || validity.contains(text) }
func accepted(_ rows: [DictaMorphologyIndex.Analysis]) -> Bool {
    rows.contains {
        !$0.prefix.isEmpty && $0.function?["interrog"] != true && $0.flags["artificial"] != true
            && $0.flags["poetry"] != true
    }
}
for domain in data.keys.sorted() {
    let g = domain == "modern" ? "Modern" : domain == "torah" ? "Rabbinic" : "Talmud"
    var baseline = 0
    var extra = 0
    var extraAttested = 0
    var typos = 0
    var typoExtra = 0
    var n = 0
    var words: [String] = []
    var risks: [String] = []
    for (i, row) in data[domain]!.enumerated() {
        let word = row[1]
        n += 1
        if known(word) {
            baseline += 1
        } else {
            let a = try idx.options(word, genre: g)
            if accepted(a) {
                extra += 1
                if words.count < 12 { words.append(word) }
            }
            if a.contains(where: { $0.genres.contains(g) }) { extraAttested += 1 }
        }
        var letters = Array(word)
        if letters.count >= 4 {
            let at = 1 + i % (letters.count - 2)
            switch i % 4 {
            case 0: letters.insert(letters[at], at: at)
            case 1: letters.remove(at: at)
            case 2: letters.swapAt(at, at + 1)
            default: letters[at] = "א"
            }
            let typo = String(letters)
            if typo != word && !known(typo) {
                typos += 1
                if accepted(try idx.options(typo, genre: g)) {
                    typoExtra += 1
                    if risks.count < 12 { risks.append(typo + "→" + word) }
                }
            }
        }
    }
    print(
        "COVERAGE", domain, "cases", n, "baseline", baseline, "newProductive", extra, "newAttested", extraAttested,
        "syntheticUnknown", typos, "possibleFalseAccept", typoExtra, "examples", words, "risks", risks)
}
