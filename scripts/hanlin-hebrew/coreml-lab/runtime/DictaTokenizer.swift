import Foundation

/// Native tokenizer for the pinned DictaBERT tokenizer specification. Rejects other specs.
/// No external Python runtime or network access is involved.
final class DictaTokenizer {
    let vocabulary: [String: Int]
    let idToToken: [Int: String]
    private let normalizeRegex: NSRegularExpression
    private let splitRegex: NSRegularExpression
    private let specialRegex: NSRegularExpression
    private let special: Set<String>
    private let unknown: Int
    private let cls: Int
    private let sep: Int
    private let pad: Int
    let mask: Int
    init(url: URL) throws {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        guard let model = json["model"] as? [String: Any], model["type"] as? String == "WordPiece",
            let vocab = model["vocab"] as? [String: Int], vocab.count == 128000,
            model["continuing_subword_prefix"] as? String == "##",
            model["max_input_chars_per_word"] as? Int == 100,
            let normalizer = json["normalizer"] as? [String: Any],
            let normalizers = normalizer["normalizers"] as? [[String: Any]],
            normalizers.compactMap({ $0["type"] as? String }) == [
                "NFD", "Lowercase", "StripAccents", "Replace", "Replace",
            ],
            let pattern = normalizers.last?["pattern"] as? [String: String], let norm = pattern["Regex"],
            let pre = json["pre_tokenizer"] as? [String: Any], pre["type"] as? String == "Split",
            pre["behavior"] as? String == "Removed", pre["invert"] as? Bool == true,
            let regex = pre["pattern"] as? [String: String], let split = regex["Regex"],
            let added = json["added_tokens"] as? [[String: Any]],
            let unk = vocab["[UNK]"], let cls = vocab["[CLS]"], let sep = vocab["[SEP]"],
            let pad = vocab["[PAD]"], let mask = vocab["[MASK]"]
        else { throw ProbeError.invalid("unexpected tokenizer specification") }
        self.vocabulary = vocab
        self.idToToken = Dictionary(uniqueKeysWithValues: vocab.map { ($0.value, $0.key) })
        self.unknown = unk
        self.cls = cls
        self.sep = sep
        self.pad = pad
        self.mask = mask
        self.special = Set(added.compactMap { $0["content"] as? String })
        self.normalizeRegex = try NSRegularExpression(pattern: norm)
        self.splitRegex = try NSRegularExpression(pattern: split)
        self.specialRegex = try NSRegularExpression(
            pattern: special.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(
                separator: "|"))
    }
    private func pieces(_ word: String) -> [Int] {
        if let id = vocabulary[word] { return [id] }
        let scalars = Array(word.unicodeScalars)
        guard scalars.count <= 100 else { return [unknown] }
        var result: [Int] = []
        var start = 0
        while start < scalars.count {
            var end = scalars.count
            var found: Int? = nil
            while end > start {
                let piece = (start > 0 ? "##" : "") + String(String.UnicodeScalarView(scalars[start..<end]))
                if let id = vocabulary[piece] {
                    found = id
                    break
                }
                end -= 1
            }
            guard let found else { return [unknown] }
            result.append(found)
            start = end
        }
        return result
    }
    private func plain(_ text: String) -> [Int] {
        let nfd = text.decomposedStringWithCanonicalMapping.lowercased()
        let stripped = String(
            String.UnicodeScalarView(nfd.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark })
        )
        .replacingOccurrences(of: "<foreign>", with: "[UNK]")
        let normalized = normalizeRegex.stringByReplacingMatches(
            in: stripped, range: NSRange(stripped.startIndex..., in: stripped), withTemplate: "[UNK]")
        return splitRegex.matches(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)).flatMap {
            m -> [Int] in
            guard let range = Range(m.range, in: normalized) else { return [] }
            return pieces(String(normalized[range]))
        }
    }
    func encode(_ text: String) -> (ids: [Int], attention: [Int]) {
        var result: [Int] = []
        var last = text.startIndex
        for match in specialRegex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(match.range, in: text) else { continue }
            result += plain(String(text[last..<r.lowerBound]))
            result.append(vocabulary[String(text[r])] ?? unknown)
            last = r.upperBound
        }
        result += plain(String(text[last...]))
        result = [cls] + Array(result.suffix(30)) + [sep]
        let count = result.count
        result += Array(repeating: pad, count: 32 - count)
        return (result, Array(repeating: 1, count: count) + Array(repeating: 0, count: 32 - count))
    }
    func prefixOptions(_ ids: [Int]) -> [Int] {
        let groups = [["לכש", "כש", "מש", "בש", "לש"], ["מ"], ["ש"], ["ה"], ["ו"], ["כ"], ["ל"], ["ב"]]
        let map = Dictionary(uniqueKeysWithValues: groups.enumerated().flatMap { i, g in g.map { ($0, i) } })
        let items = groups.flatMap { $0 }.sorted { $0.count > $1.count }
        let tokens = ids.map { idToToken[$0] ?? "[UNK]" }
        var result = Array(repeating: 8, count: ids.count * 8)
        for i in tokens.indices {
            var token = tokens[i]
            guard token.count >= 2, let first = token.first, map[String(first)] != nil else { continue }
            var j = i + 1
            while j < tokens.count && tokens[j].hasPrefix("##") {
                token += String(tokens[j].dropFirst(2))
                j += 1
            }
            while let first = token.first, map[String(first)] != nil {
                guard let p = items.first(where: token.hasPrefix), let n = map[p] else { break }
                result[i * 8 + n] = n
                if p.count > 1, let initial = map[String(p.first!)] { result[i * 8 + initial] = initial }
                token = String(token.dropFirst(p.count))
            }
        }
        return result
    }
    func verify(kind: String, fixtures: [[String: Any]]) throws -> [String: Any] {
        var matches = 0
        var mismatches: [[String: Any]] = []
        for (i, row) in fixtures.enumerated() {
            let text = (row["context"] as! String) + (kind == "mlm" ? "[MASK]" : (row["target"] as! String))
            let encoded = encode(text)
            let ref = (row["input_ids"] as! [[Int]])[0]
            let attention = (row["attention_mask"] as! [[Int]])[0]
            var extraOK = true
            if kind == "joint" {
                extraOK = prefixOptions(encoded.ids) == (row["extra"] as! [[[Int]]]).flatMap { $0 }.flatMap { $0 }
            } else {
                extraOK = encoded.ids.firstIndex(of: mask) == (row["extra"] as! [Int]).first
            }
            if encoded.ids == ref && encoded.attention == attention && extraOK {
                matches += 1
            } else {
                mismatches.append([
                    "index": i, "domain": row["domain"]!, "actual": encoded.ids, "expected": ref, "extraOK": extraOK,
                ])
            }
        }
        return ["matches": matches, "total": fixtures.count, "mismatches": mismatches]
    }
}
