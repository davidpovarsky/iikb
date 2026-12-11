import KeyboardCore
import UIKit

@MainActor final class AppleHebrewTextChecker {
    private lazy var language = UITextChecker.availableLanguages.first {
        $0 == "he" || $0.hasPrefix("he_") || $0.hasPrefix("he-") || $0 == "iw"
    }
    private lazy var checker = UITextChecker()
    private var prepared = false

    func prepare() {
        guard !prepared else { return }
        prepared = true
        guard let language else { return }
        _ = checker.completions(forPartialWordRange: NSRange(location: 0, length: 2), in: "של", language: language)
    }

    func candidates(for word: String) -> HebrewSystemCandidates? {
        guard let language else { return nil }
        let range = NSRange(location: 0, length: (word as NSString).length)
        let completions = checker.completions(forPartialWordRange: range, in: word, language: language) ?? []
        let guesses = word.count >= 3 ? checker.guesses(forWordRange: range, in: word, language: language) ?? [] : []
        return HebrewSystemCandidates(prefix: word, completions: completions, guesses: guesses)
    }
}
