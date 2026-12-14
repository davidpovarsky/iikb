/// Optional finite-verb backoff built from attributed public training data.
/// The full morphology database is a build input; runtime uses two immutable mapped indices.
public struct HebrewMorphologyContext: Sendable {
    private let forms: CorpusContextIndex
    private let contexts: CorpusContextIndex

    public init?(forms: CorpusContextIndex, contexts: CorpusContextIndex) {
        guard !forms.isWeighted, contexts.isWeighted,
            forms.count <= 600_000, contexts.count <= 139_001
        else { return nil }
        self.forms = forms
        self.contexts = contexts
    }

    /// Share continuation evidence across unambiguous inflections of the last verb only.
    /// Preceding words remain exact, and unsupported or ambiguous forms have no mapped class.
    func distribution(keys: [String]) -> [String: Double] {
        guard !keys.isEmpty, keys.count <= 4, let lastKey = keys.last,
            lastKey.utf8.count <= 512, let last = lastKey.split(separator: " ").last,
            Corrector.isHebrewWord(String(last)), last.count <= 48
        else { return [:] }
        let values = forms.predictions(for: String(last))
        guard values.count == 1, let verb = values.first, (2...12).contains(verb.utf8.count),
            verb.utf8.first == 118, verb.utf8.dropFirst().allSatisfy({ (48...57).contains($0) })
        else { return [:] }
        var mapped: [String] = []
        for key in keys {
            guard key.utf8.count <= 512 else { return [:] }
            let words = key.split(separator: " ").map(String.init)
            guard (1...4).contains(words.count), words.last == String(last),
                words.dropLast().enumerated().allSatisfy({
                    ($0.offset == 0 && $0.element == "<s>") || Corrector.isHebrewWord($0.element)
                })
            else { return [:] }
            mapped.append((Array(words.dropLast()) + [verb]).joined(separator: " "))
        }
        return contexts.hebrewDistribution(keys: mapped, mode: .modern)
    }
}
