/// Words you kept in one app, each count a level above the same count across apps (`LanguageModel`).
public struct AppWords: Codable, Hashable, Sendable {
    private(set) var counts: [String: Int] = [:]
    private(set) var following: [String: [String: Int]] = [:]
    private(set) var total = 0

    private var readings = HebrewReadings(rank: false)
    private enum CodingKeys: CodingKey { case counts, following, total }

    public init() {}

    public init(from decoder: any Swift.Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        counts = try values.decode([String: Int].self, forKey: .counts)
        following = try values.decode([String: [String: Int]].self, forKey: .following)
        total = try values.decode(Int.self, forKey: .total)
        readings = HebrewReadings(counts: counts, following: following, rank: false)
    }

    mutating func record(_ word: String, after previous: String?) {
        counts[word, default: 0] += 1
        total += 1
        readings.add(word, by: 1)
        if let previous {
            following[previous, default: [:]][word, default: 0] += 1
            readings.add(word, after: previous, row: following[previous] ?? [:], by: 1, rank: false)
        }
        if counts.count > TypingMemory.capacity {
            counts = counts.filter { $0.value > 1 }
            total = counts.values.reduce(0, +)
            following = following.compactMapValues {
                let next = $0.filter { $0.value > 1 }
                return next.isEmpty ? nil : next
            }
            readings = HebrewReadings(counts: counts, following: following, rank: false)
        }
    }

    mutating func forget(_ word: String, after previous: String?) {
        guard let count = counts[word] else { return }
        counts[word] = count > 1 ? count - 1 : nil
        total -= 1
        readings.add(word, by: -1)
        if let previous, let count = following[previous]?[word] {
            following[previous]?[word] = count > 1 ? count - 1 : nil
            readings.add(word, after: previous, row: following[previous] ?? [:], by: -1, rank: false)
            if following[previous]?.isEmpty == true { following[previous] = nil }
        }
    }

    mutating func forgetUsage(of key: String) {
        TypingMemory.remove(key, from: &counts, following: &following, total: &total)
        readings = HebrewReadings(counts: counts, following: following, rank: false)
    }

    func count(of word: String) -> (count: Int, total: Int, types: Int) {
        (readings.count(word, in: counts), total, counts.count)
    }

    func count(of word: String, after previous: String) -> (count: Int, total: Int, types: Int) {
        readings.count(word, after: previous, in: following)
    }
}
