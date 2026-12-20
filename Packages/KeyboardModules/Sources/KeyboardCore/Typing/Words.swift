enum Words {
    static let apostrophes: Set<Character> = ["'", "’", "‘"]
    static let ambiguousContractions = [
        "id": "i'd", "ill": "i'll", "hell": "he'll", "shell": "she'll", "shed": "she'd", "wed": "we'd",
        "lets": "let's", "well": "we'll", "were": "we're", "its": "it's",
    ]
    static let openers: Set<Character> = ["(", "[", "{", "\"", "“", "'", "‘", "„", "‚", "«", "‹", "¿", "¡"]
    static let attachment: Character = "\u{FFFC}"

    static func startsWord(after character: Character?) -> Bool {
        character.map { $0.isWhitespace || openers.contains($0) || $0 == attachment } ?? true
    }

    static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || apostrophes.contains(character) || character == "׳"
            || character == "״"
    }

    private static func isHebrewLetter(_ character: Character?) -> Bool {
        guard let scalar = character?.unicodeScalars.first else { return false }
        return (0x05D0...0x05EA).contains(scalar.value)
    }

    static func isHebrewQuote(_ character: Character, before left: Character?, after right: Character?) -> Bool {
        switch character {
        case "\"", "“", "”": isHebrewLetter(left) && isHebrewLetter(right)
        default: false
        }
    }

    static func ranges(in characters: [Character]) -> [Range<Int>] {
        var words: [Range<Int>] = []
        var start: Int?
        for (at, character) in characters.enumerated() {
            if isWordCharacter(character)
                || isHebrewQuote(
                    character, before: at > 0 ? characters[at - 1] : nil,
                    after: at + 1 < characters.count ? characters[at + 1] : nil)
            {
                if start == nil { start = at }
            } else if let begun = start {
                words.append(begun..<at)
                start = nil
            }
        }
        if let start { words.append(start..<characters.count) }
        return words
    }

    /// Whether the period at `at` closes letters each with its own period, as "A.M.", "p.m." and "e.g." do.
    static func closesAbbreviation(_ text: [Character], at: Int) -> Bool {
        at >= 3 && text[at] == "." && text[at - 1].isLetter && text[at - 2] == "." && text[at - 3].isLetter
            && (at == 3 || !text[at - 4].isLetter)
    }

    /// The word with straight apostrophes, as the lexicon and what you've typed are kept.
    static func plain(_ word: String) -> String {
        String(word.map { apostrophes.contains($0) ? "'" : $0 })
    }

    static func current(in text: String, after following: Character? = nil) -> Substring {
        var start = text.endIndex
        while start > text.startIndex {
            let at = text.index(before: start)
            let character = text[at]
            guard
                isWordCharacter(character)
                    || isHebrewQuote(
                        character,
                        before: at > text.startIndex ? text[text.index(before: at)] : nil,
                        after: start < text.endIndex ? text[start] : following)
            else { break }
            start = at
        }
        return text[start...].drop { apostrophes.contains($0) }
    }

    static func following(in text: String, after previous: Character?) -> Substring {
        var end = text.startIndex
        var before = previous
        while end < text.endIndex {
            let character = text[end]
            let next = text.index(after: end)
            guard
                isWordCharacter(character)
                    || isHebrewQuote(
                        character, before: before, after: next < text.endIndex ? text[next] : nil)
            else { break }
            before = character
            end = next
        }
        return text[..<end]
    }

    /// A word led by a number with letters after it and no other digit ("1hr", "2pmtomorrow"): autocorrect only reads
    /// the spaces it may have missed (`Corrector.split`).
    static func isNumberLed(_ word: some StringProtocol) -> Bool {
        word.first?.isNumber == true && !word.drop(while: \.isNumber).contains(where: \.isNumber)
    }

    static func isCorrectable(_ word: Substring, in text: String) -> Bool {
        guard !word.isEmpty, isNumberLed(word) || !word.contains(where: \.isNumber) else { return false }
        guard word.startIndex > text.startIndex else { return true }
        let before = text[text.index(before: word.startIndex)]
        return before.isWhitespace || openers.contains(before) || apostrophes.contains(before)
    }

    static func previous(before word: Substring, in text: String) -> String? {
        let head = text[..<word.startIndex]
        guard let last = head.last else { return "" }
        if last.isNewline { return "" }
        guard last == " " else { return nil }
        let trimmed = head.dropLast { $0 == " " }
        guard let character = trimmed.last, !character.isNewline else { return "" }
        let unclosed = trimmed.dropLast(while: TypingEngine.closers.contains)
        if let ending = unclosed.last, TypingEngine.sentenceEnders.contains(ending) {
            if ending != "." || unclosed.endIndex == trimmed.endIndex { return "" }
            let tail = Array(unclosed.suffix(5))
            if !closesAbbreviation(tail, at: tail.count - 1) { return "" }
        }
        let previous = current(in: String(trimmed))
        return previous.isEmpty ? nil : plain(previous.lowercased())
    }

    /// The two words before a word, each read like `previous`.
    static func context(before word: Substring, in text: String) -> (previous: String?, earlier: String?) {
        let previous = previous(before: word, in: text)
        guard let previous, !previous.isEmpty else { return (previous, nil) }
        let head = String(text[..<word.startIndex].dropLast { $0 == " " })
        return (previous, Self.previous(before: current(in: head), in: head))
    }

    static func matchCase(_ candidate: String, to typed: Substring) -> String {
        guard let first = typed.first, first.isUppercase else { return candidate }
        if typed.count > 1, typed.allSatisfy({ !$0.isLetter || $0.isUppercase }) { return candidate.uppercased() }
        return candidate.prefix(1).uppercased() + candidate.dropFirst()
    }
}

extension Substring {
    func dropLast(while predicate: (Character) -> Bool) -> Substring {
        var result = self
        while let last = result.last, predicate(last) { result.removeLast() }
        return result
    }
}
