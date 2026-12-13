import Foundation
import Testing

@testable import KeyboardCore

struct MemoryCodingTests {
    @Test func oldKeepsCountAsOneChoiceBetweenApostropheSpellings() throws {
        var json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(TypingMemory())) as? [String: Any])
        json["kept"] = ["well", "dont"]
        let memory = try JSONDecoder().decode(TypingMemory.self, from: JSONSerialization.data(withJSONObject: json))
        let corrector = Corrector(source: SessionReplay.lexicon, network: SessionReplay.network)
        corrector.changeMemory { $0 = memory }
        #expect(memory.apostropheLogOdds(for: "well") == -Math.log(2))
        #expect(corrector.correction(for: TypedWord("well", previous: "soon"), context: "Soon ") == "we'll")
        #expect(corrector.correction(for: TypedWord("dont", previous: "i"), context: "I ") == nil)
    }

    @Test func explicitApostropheChoicesSurviveSavingAndStayBounded() throws {
        var memory = TypingMemory()
        for _ in 0..<100 { memory.choose("We’ll", over: "well") }
        memory.choose("It's", over: "It")
        memory.choose("It‘s", over: "Its")
        memory.keep("its")
        let loaded = try JSONDecoder().decode(TypingMemory.self, from: JSONEncoder().encode(memory))
        #expect(loaded == memory)
        #expect(loaded.apostropheLogOdds(for: "well") == Math.log(4))
        #expect(loaded.apostropheLogOdds(for: "its") == 0)
        #expect(!loaded.isKept("its"))
    }

    @Test func memorySavedBeforeRecentTapsStillLoads() throws {
        var memory = TypingMemory()
        memory.touches.learn([TapSample(tap: Tap(x: 7.6, y: 2.5, key: "m"), intended: "m")], on: .standard)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(memory)) as? [String: Any])
        var touches = try #require(json["touches"] as? [String: Any])
        #expect(touches["recent"] != nil)
        touches["recent"] = nil
        json["touches"] = touches
        let loaded = try JSONDecoder().decode(TypingMemory.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(loaded.touches.taps(for: "m", on: .standard) == 1)
        #expect(loaded.touches.aims(on: .standard).first { $0.key.label == "m" }?.recent.isEmpty == true)
    }

    @Test func keysSavedBeforeTheyRememberedRecentAimStillLoad() throws {
        var memory = TypingMemory()
        memory.touches.learn(
            (0..<40).map { _ in TapSample(tap: Tap(x: 7.3, y: 2.5, key: "m"), intended: "m") }, on: .standard)
        let center = memory.touches.center(of: "m", on: .standard)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(memory)) as? [String: Any])
        var touches = try #require(json["touches"] as? [String: Any])
        var layouts = try #require(touches["layouts"] as? [String: [String: [String: Any]]])
        let m = try #require(layouts["standard"]?["m"])
        #expect(m["now"] != nil)
        layouts["standard"]?["m"] = m["all"] as? [String: Any]
        touches["layouts"] = layouts
        json["touches"] = touches
        let loaded = try JSONDecoder().decode(TypingMemory.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(loaded.touches.taps(for: "m", on: .standard) == 40)
        let loadedCenter = loaded.touches.center(of: "m", on: .standard)
        #expect(abs(loadedCenter.x - center.x) < 0.01 && abs(loadedCenter.y - center.y) < 0.01)
    }

    @Test func emojiPicksSavedBeforeSkinTonesStillLoad() throws {
        var history = EmojiHistory()
        history.use("🍕")
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(history)) as? [String: Any])
        json["tones"] = nil
        let loaded = try JSONDecoder().decode(EmojiHistory.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(loaded.scores == history.scores)
        #expect(loaded.tones.isEmpty)
    }

    @Test func fullMemoryForgetsOnlyAsMuchAsItMust() {
        var memory = TypingMemory()
        for i in 0..<TypingMemory.capacity { memory.record("w\(i)", after: i == 0 ? nil : "w\(i - 1)") }
        for _ in 0..<3 { memory.record("often", after: "w0") }
        memory.keep("w5")
        #expect(memory.counts.count == TypingMemory.capacity)
        memory.record("fresh", after: "often")
        #expect(memory.counts.count == TypingMemory.capacity)
        #expect(memory.counts["fresh"] == 1)
        #expect(memory.counts["often"] == 3)
        #expect(memory.counts["w5"] == 1)
        #expect(memory.total == memory.counts.values.reduce(0, +))
        #expect(memory.predictions(after: "w0").contains("often"))
        #expect(memory.following.values.allSatisfy { $0.keys.allSatisfy { memory.counts[$0] != nil } })
    }
}
