import Foundation
import KeyboardCore
import KeyboardEnglish
import Testing

/// The bar on many people's own writing, as `scripts/barbench` scores it on one: each person's messages
/// (`people.txt`, from `scripts/realtyping.py`) typed in the order they wrote them through the engine with
/// Auto-Correction off, each key tapped at its center, and the bar scored on their last 10%: before each word, is it
/// among the bar's words and first, and after its first letter, is it among them. `new` types only those messages, as
/// someone who just installed iikb; `learned` types everything they wrote before them first, so the gap between the two
/// is what learning a person's words is worth, and a model that trusts their typing too much shows as `learned`
/// falling behind. At most `scoredWords` words of each person count, so the prolific don't outweigh the rest, and a
/// learned user has typed their latest `historyWords` words before them, which keeps a run to minutes. `PEOPLE` picks
/// one source, split and user ("enron dev learned"), so scripts/eval runs each in its own process.
@MainActor
extension Evaluation {
    static let scoredWords = 300
    static let historyWords = 10_000

    @Test func people() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let shard = environment["PEOPLE"]?.split(separator: " ").map(String.init), shard.count == 3,
            let lines = try Self.real("people.txt")
        else { return }
        let (source, split, learned) = (shard[0], shard[1], shard[2] == "learned")
        let grid = SimulatedUser(width: Self.width, noise: 0, seed: 0).grid
        let people = Dictionary(grouping: lines.filter { $0[0] == source && $0[1] == split }, by: { $0[2] })
            .mapValues { $0.map { $0[3] } }
        var score = BarScore()
        for person in people.keys.sorted() {
            let messages = people[person]!
            let held = messages.count - max(1, messages.count / 10)
            var typist = BarTypist(grid: grid)
            var budget = 0
            if learned {
                for message in Self.latest(messages[..<held], words: Self.historyWords) {
                    typist.type(message, into: &score, budget: &budget)
                }
            }
            budget = Self.scoredWords
            for message in messages[held...] where budget > 0 {
                typist.type(message, into: &score, budget: &budget)
            }
        }
        print("EVAL people source=\(source) split=\(split) people=\(people.count) user=\(shard[2]) \(score)")
    }

    @Test func context() throws {
        let grid = SimulatedUser(width: Self.width, noise: 0, seed: 0).grid
        var typist = BarTypist(grid: grid)
        let pairs = [
            ("my flight boards in an hour", "i have a check to deposit", "so i'm going to the", "airport", "bank"),
            ("take the dog out", "take the new car out", "for a", "walk", "drive"),
            ("the power bill doubled", "the sink is overflowing", "so turn off the", "lights", "water"),
            ("the password you sent", "the sweater you sent", "me doesn't", "work", "fit"),
            ("i am baking bread", "the tank is almost empty", "so i need more", "flour", "fuel"),
            ("i lost my wallet", "i missed the train", "and need to cancel my", "card", "reservation"),
            ("i'm trying to cook dinner", "i'm trying to find the bug", "can you send me the", "recipe", "code"),
            ("my phone is about to run", "my car is about to run", "out of", "battery", "gas"),
            ("i've got a sore throat", "i've got a toothache", "so i called the", "doctor", "dentist"),
            ("the package just arrived", "the new version just shipped", "did you get the", "delivery", "update"),
            ("the concert starts at 8", "our flight leaves at 8", "have you got your", "tickets", "passport"),
            (
                "my boss wants to talk before the meeting", "my kid missed the bus this morning", "so i drove to the",
                "office", "school"
            ),
        ]
        var next = 0
        var letter = 0
        var both = 0
        for (a, b, shared, left, right) in pairs {
            let one = try typist.offers(after: a + " " + shared + " ", for: left)
            let two = try typist.offers(after: b + " " + shared + " ", for: right)
            if one.next.contains(left) { next += 1 }
            if two.next.contains(right) { next += 1 }
            if one.letter.contains(left) { letter += 1 }
            if two.letter.contains(right) { letter += 1 }
            if one.next.first == left && two.next.first == right { both += 1 }
        }
        print(
            "EVAL context pairs=\(pairs.count) targets=\(pairs.count * 2) visible=\(next) letter=\(letter) bothFirst=\(both)"
        )

        guard let lines = try Self.real("people.txt") else { return }
        for source in ["enron", "nus"] {
            for split in ["dev", "test"] {
                let people = Dictionary(grouping: lines.filter { $0[0] == source && $0[1] == split }, by: { $0[2] })
                var next = PairedHits()
                var first = PairedHits()
                var letter = PairedHits()
                var authors = 0
                for messages in people.values {
                    let samples = contexts(in: messages.suffix(max(1, messages.count / 10)))
                    if !samples.isEmpty { authors += 1 }
                    for (prefix, target) in samples {
                        let tail = prefix.split(separator: " ").suffix(2).joined(separator: " ") + " "
                        let short = try typist.offers(after: tail, for: target)
                        let full = try typist.offers(after: prefix, for: target)
                        next.add(full.next.contains(target), short.next.contains(target))
                        first.add(full.next.first == target, short.next.first == target)
                        letter.add(full.letter.contains(target), short.letter.contains(target))
                    }
                }
                try #require(authors > 0)
                print(
                    "EVAL context source=\(source) split=\(split) people=\(authors) words=\(next.words) visible=\(next) first=\(first) letter=\(letter)"
                )
            }
        }
    }

    private func contexts(in messages: ArraySlice<[String]>) -> [String: String] {
        var samples: [String: String] = [:]
        for message in messages {
            for sentence in message[3].split(whereSeparator: { ".!?".contains($0) || $0.isNewline }) {
                let words = sentence.split(whereSeparator: \.isWhitespace)
                for i in words.indices.dropFirst(5) {
                    let target = Self.plain(words[i]).trimmingCharacters(in: .punctuationCharacters)
                    guard words[i].first?.isLetter == true, target.count > 1,
                        target.allSatisfy({ ($0.isASCII && $0.isLetter) || $0 == "'" })
                    else { continue }
                    let prefix = words[..<i].joined(separator: " ") + " "
                    if samples[prefix] == nil { samples[prefix] = target }
                    if samples.count == 64 { return samples }
                }
            }
        }
        return samples
    }

    /// The last messages of `messages` that hold `words` words between them.
    static func latest(_ messages: ArraySlice<String>, words: Int) -> ArraySlice<String> {
        var count = 0
        var start = messages.endIndex
        while start > messages.startIndex, count < words {
            start -= 1
            count += messages[start].split(separator: " ").count
        }
        return messages[start...]
    }
}

struct BarScore: CustomStringConvertible {
    var words = 0, next = 0, first = 0, letter = 0, letterWords = 0

    var description: String {
        func percent(_ n: Int, _ d: Int) -> String { String(format: "%.1f%%", 100 * Double(n) / Double(max(d, 1))) }
        return
            "words=\(words) next3=\(percent(next, words)) next1=\(percent(first, words)) letter=\(percent(letter, letterWords))"
    }
}

/// Types a message into a new field with Auto-Correction off, each key tapped at its center, scoring the bar on its
/// words while `budget` lasts, one word at a time.
@MainActor
struct BarTypist {
    let corrector: Corrector
    var engine = TypingEngine()

    init(grid: KeyGrid) {
        corrector = Corrector(source: Lexicon.english, network: .english)
        corrector.grid = grid
        engine.corrector = corrector
        engine.settings.autoCorrection = false
        engine.defersSuggestions = true
    }

    mutating func type(_ message: String, into score: inout BarScore, budget: inout Int) {
        let document = Document()
        engine.documentChanged(document)
        let characters = Array(message)
        var word = ""
        for (at, character) in characters.enumerated() {
            if budget > 0, word.isEmpty, character.isLetter, at == 0 || characters[at - 1] == " " {
                word = String(characters[at...].prefix { $0.isLetter || $0 == "'" || $0 == "’" })
                    .lowercased().replacingOccurrences(of: "’", with: "'")
                let shown = bar()
                score.words += 1
                budget -= 1
                if shown.contains(word) { score.next += 1 }
                if shown.first == word { score.first += 1 }
            }
            let key = String(character)
            let center = corrector.grid.frame(of: key).map { Tap(x: $0.midX, y: $0.midY, key: key) }
            engine.perform(character == " " ? .space : .character(key), in: document, tap: center)
            if !word.isEmpty {
                if word.count > 1 {
                    score.letterWords += 1
                    if bar().contains(word) { score.letter += 1 }
                }
                word = ""
            }
        }
    }

    mutating func offers(after prefix: String, for target: String) throws -> (
        next: [String], letter: [String]
    ) {
        corrector.changeMemory { $0 = TypingMemory() }
        engine = TypingEngine()
        engine.corrector = corrector
        engine.settings = .initial
        engine.defersSuggestions = true
        engine.emojiCatalog = .english
        let document = Document(prefix)
        engine.documentChanged(document)
        let next = bar()
        try #require(!engine.suggestionsAreStale)
        let key = String(target.prefix(1))
        let center = try #require(corrector.grid.frame(of: key))
        engine.perform(.character(key), in: document, tap: Tap(x: center.midX, y: center.midY, key: key))
        let letter = bar()
        try #require(!engine.suggestionsAreStale)
        return (next, letter)
    }

    /// The bar's words as scripts/gate reads them: the first three, two beside an emoji.
    private mutating func bar() -> [String] {
        if var job = engine.suggestionJob() {
            job.run()
            engine.finish(job)
        }
        return engine.suggestions.prefix(engine.emojiSuggestions.isEmpty ? 3 : 2)
            .filter { $0.kind != .literal }
            .map { $0.text.lowercased().replacingOccurrences(of: "’", with: "'") }
    }
}

private struct PairedHits: CustomStringConvertible {
    var words = 0, full = 0, short = 0, gained = 0, lost = 0

    mutating func add(_ sentence: Bool, _ twoWords: Bool) {
        words += 1
        if sentence { full += 1 }
        if twoWords { short += 1 }
        if sentence && !twoWords { gained += 1 }
        if !sentence && twoWords { lost += 1 }
    }

    var description: String { "\(full)vs\(short)(+\(gained)/-\(lost))" }
}
