/// An additional native candidate generator. Scores are local to the source, not comparable with Niv probabilities.
public struct HebrewNativeCandidate: Sendable {
    public let text: String
    public let score: Int
    public let flags: UInt32

    public init(text: String, score: Int, flags: UInt32) {
        self.text = text
        self.score = score
        self.flags = flags
    }
}

public protocol HebrewNativeSupplement: Sendable {
    func candidates(for word: TypedWord, grid: KeyGrid) -> [HebrewNativeCandidate]
}

/// LatinIME is an additional manual candidate source. It must not replace the primary Niv suggestion, change
/// valid words, insert a phrase automatically, or reorder two plausible existing candidates.
enum HebrewNativeFusion {
    static func singleEdit(_ a: String, _ b: String) -> Bool {
        let x = Array(a)
        let y = Array(b)
        if x == y || abs(x.count - y.count) > 1 { return false }
        if x.count == y.count {
            let diff = x.indices.filter { x[$0] != y[$0] }
            return diff.count == 1
                || (diff.count == 2 && diff[1] == diff[0] + 1
                    && x[diff[0]] == y[diff[1]] && x[diff[1]] == y[diff[0]])
        }
        let longer = x.count > y.count ? x : y
        let shorter = x.count > y.count ? y : x
        let at = shorter.indices.first { longer[$0] != shorter[$0] } ?? shorter.count
        return Array(longer[..<at]) + Array(longer[(at + 1)...]) == shorter
    }

    static func useful(_ candidate: String, for word: String) -> Bool {
        candidate != word && (candidate.hasPrefix(word) || singleEdit(word, candidate))
    }

    static func needsSupplement(_ result: [Suggestion], for word: String) -> Bool {
        guard result.count > 0, result[0].kind == .literal else { return false }
        if result.count < 3 { return true }
        return result[2].kind == .candidate && !useful(result[2].text, for: word)
    }

    static func merge(
        _ result: [Suggestion], word: String, native: [HebrewNativeCandidate],
        isValid: (String) -> Bool
    ) -> [Suggestion] {
        guard needsSupplement(result, for: word) else { return result }
        let existing = Set(result.map { CorpusContextIndex.normalized($0.text) })
        let candidate = native.lazy.map { CorpusContextIndex.normalized($0.text) }.first {
            !existing.contains($0) && Corrector.isHebrewWord($0) && useful($0, for: word) && isValid($0)
        }
        guard let candidate else { return result }
        var output = result
        let suggestion = Suggestion(candidate, .candidate)
        if output.count < 3 { output.append(suggestion) } else { output[2] = suggestion }
        return output
    }
}
