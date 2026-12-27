import Foundation
import KeyboardCore
import Testing

@testable import KeyboardStore

/// Each store stands for a keyboard view controller; iOS makes a new one in the same process each time the keyboard
/// comes up.
@MainActor
@Suite(.serialized)
struct MemoryStoreTests {
    let url = URL.applicationSupportDirectory.appending(path: "typing-memory.json")

    @Test func savesOnlyOverTheMemoryItRead() async throws {
        try write(words: ["their"])
        let keyboard = MemoryStore()
        keyboard.save(TypingMemory(), sharing: false)
        #expect(try saved() == ["their"], "a keyboard whose read hasn't landed keeps what's saved")

        var memory = try #require(await refresh(keyboard))
        #expect(memory.counts.keys.sorted() == ["their"])
        memory.record("there", after: nil)
        keyboard.save(memory, sharing: false)
        memory.record("they're", after: nil)
        keyboard.save(memory, sharing: false)
        #expect(try saved() == ["their", "there", "they're"], "a keyboard saves over its own saves")

        try write(words: ["other"])
        memory.record("stale", after: nil)
        keyboard.save(memory, sharing: false)
        #expect(try saved() == ["other"], "another app's keyboard saved since, so this one's older memory isn't kept")
        #expect(await refresh(keyboard)?.counts.keys.sorted() == ["other"])
    }

    @Test func replacingMemoryAtTheSameTimestampInvalidatesOldWriters() async throws {
        try write(words: ["first"])
        let date = Date(timeIntervalSince1970: 1_700_000_001)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        let keyboard = MemoryStore()
        var memory = try #require(await refresh(keyboard))
        memory.record("stale", after: nil)

        let replacement = url.deletingLastPathComponent().appending(path: UUID().uuidString)
        try FileManager.default.moveItem(at: url, to: replacement)
        defer { try? FileManager.default.removeItem(at: replacement) }
        try write(words: ["second"])
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        keyboard.save(memory, sharing: false)
        #expect(try saved() == ["second"])
        #expect(await refresh(keyboard)?.counts.keys.sorted() == ["second"])
    }

    @Test func aMemoryThatHasNotChangedIsNotWrittenAgain() async throws {
        try write(words: ["their"])
        let path = url.path(percentEncoded: false)
        let before = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: before], ofItemAtPath: path)
        let modified = { try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date }
        let keyboard = MemoryStore()
        var memory = try #require(await refresh(keyboard))
        keyboard.save(memory, sharing: false)
        MemoryStore.queue.sync {}
        #expect(try modified() == before, "the keyboard going away with nothing learned leaves the file alone")
        memory.record("there", after: nil)
        keyboard.save(memory, sharing: false)
        #expect(try saved() == ["their", "there"])
        let learned = try modified()
        keyboard.save(memory, sharing: false)
        MemoryStore.queue.sync {}
        #expect(try modified() == learned, "and so does saving what it just saved")
    }

    @Test func aNewKeyboardInTheSameProcessReadsTheFile() async throws {
        try write(words: ["their"])
        #expect(await refresh(MemoryStore())?.counts.keys.sorted() == ["their"])
        #expect(await refresh(MemoryStore())?.counts.keys.sorted() == ["their"], "the next keyboard reads it too")
    }

    @Test func neverSavesOverAFileItCouldNotRead() async throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"resets\":0,\"memory\":{\"counts\":".utf8).write(to: url)
        let keyboard = MemoryStore()
        #expect(await refresh(keyboard) == nil)
        keyboard.save(TypingMemory(), sharing: false)
        #expect(try Data(contentsOf: url) == Data("{\"resets\":0,\"memory\":{\"counts\":".utf8))

        try FileManager.default.removeItem(at: url)
        #expect(await refresh(keyboard) == TypingMemory(), "with no file at all, a keyboard starts fresh")
    }

    @Test func aSharedResetInvalidatesStaleSavesAndSurvivesLosingFullAccess() async throws {
        let suite = "niv.reset.\(UUID().uuidString)"
        let own = try #require(UserDefaults(suiteName: suite + ".keyboard"))
        let group = try #require(UserDefaults(suiteName: suite + ".group"))
        defer {
            own.removePersistentDomain(forName: suite + ".keyboard")
            group.removePersistentDomain(forName: suite + ".group")
        }
        let key = "memoryResets"
        own.set(7, forKey: key)
        try write(words: ["their"], resets: 7)
        let keyboard = MemoryStore(own: own, group: { group })
        var old = try #require(await refresh(keyboard, sharing: true))
        #expect(old.counts.keys.sorted() == ["their"])
        #expect(group.object(forKey: key) == nil, "Reading a missing group token must not publish an old one")

        group.set(8, forKey: key)
        let offline = MemoryStore(own: own, group: { group })
        #expect(await refresh(offline)?.counts.keys.sorted() == ["their"])
        #expect(own.integer(forKey: key) == 7)
        old.record("stale", after: nil)
        keyboard.save(old, sharing: true)
        #expect(try saved() == ["their"], "A pre-reset keyboard cannot overwrite memory with stale learning")
        #expect(await refresh(keyboard, sharing: true) == TypingMemory())
        #expect(own.integer(forKey: key) == 8)
        #expect(await refresh(offline) == TypingMemory())
        #expect(await refresh(MemoryStore(own: own, group: { nil }), sharing: true) == TypingMemory())

        group.set(9, forKey: key)
        #expect(await refresh(offline, sharing: true) == TypingMemory())
        #expect(own.integer(forKey: key) == 9)
        try write(words: ["restored"], resets: nil)
        #expect(await refresh(keyboard, sharing: true)?.counts.keys.sorted() == ["restored"])
        group.set(10, forKey: key)
        #expect(await refresh(keyboard, sharing: true) == TypingMemory())
    }

    @Test func resetClearsTheStoredWordsBeforeAnyNewTyping() async throws {
        let suite = "niv.reset.\(UUID().uuidString)"
        let own = try #require(UserDefaults(suiteName: suite))
        defer { own.removePersistentDomain(forName: suite) }
        own.set(8, forKey: "memoryResets")
        try write(words: ["forgotten"], resets: 7)
        let keyboard = MemoryStore(own: own, group: { nil })
        var memory = try #require(await refresh(keyboard))
        #expect(memory == TypingMemory())
        #expect(try saved().isEmpty)
        own.removeObject(forKey: "memoryResets")
        #expect(await refresh(MemoryStore(own: own, group: { nil })) == TypingMemory())
        own.set(8, forKey: "memoryResets")
        memory.record("fresh", after: nil)
        keyboard.save(memory, sharing: false)
        #expect(try saved() == ["fresh"])
    }

    @Test func aRestoredMemoryOutlastsAReset() async throws {
        SettingsStore.set(7, forKey: "memoryResets")
        defer { SettingsStore.set(0, forKey: "memoryResets") }
        try write(words: ["their"])
        #expect(await refresh(MemoryStore()) == TypingMemory(), "a memory saved before the reset is let go")
        try write(words: ["their"], resets: nil)
        #expect(await refresh(MemoryStore())?.counts.keys.sorted() == ["their"], "one scripts/restore put back is kept")
        SettingsStore.set(8, forKey: "memoryResets")
        #expect(await refresh(MemoryStore()) == TypingMemory(), "and a reset after a keyboard read it lets it go")
    }

    @Test func savesAMemoryHoldingNaN() async throws {
        try write(words: ["their"])
        let keyboard = MemoryStore()
        var memory = try #require(await refresh(keyboard))
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        memory.touches = try decoder.decode(
            TouchModel.self,
            from: Data(
                """
                {"layouts":{"standard":{"m":{"all":{"count":2,"meanX":"nan","meanY":2.5,"scatterXX":0.02,"scatterXY":0,\
                "scatterYY":0.01},"lately":{"count":2,"x":7.5,"y":2.5},"now":{"count":2,"x":7.5,"y":2.5},"weights":[0.3,0.3,0.4]}}}}
                """.utf8))
        memory.record("there", after: nil)
        keyboard.save(memory, sharing: false)
        #expect(try saved() == ["their", "there"], "one NaN doesn't stop the memory from saving")
        let read = try #require(await refresh(MemoryStore()))
        #expect(read.counts.keys.sorted() == ["their", "there"], "and it reads back")
        #expect(read.touches.taps(for: "m", on: .standard) == 0, "with the key that held the NaN started over")
    }

    @Test func aKeyboardThatLetGoGetsItsMemoryBackWhenItAppearsAgain() async throws {
        try write(words: ["their"])
        let keyboard = MemoryStore()
        var memory = try #require(await refresh(keyboard))
        memory.record("there", after: nil)
        keyboard.save(memory, sharing: false)
        keyboard.letGo()
        #expect(await refresh(keyboard)?.counts.keys.sorted() == ["their", "there"], "what it saved comes back")
        memory.record("they're", after: nil)
        keyboard.save(memory, sharing: false)
        #expect(try saved() == ["their", "there", "they're"], "and it saves again")
    }

    @Test func aReadThatLandsAfterTheKeyboardLetGoIsDropped() async throws {
        try write(words: ["their"])
        let keyboard = MemoryStore()
        var handed: TypingMemory?
        keyboard.refresh { handed = $0 }
        keyboard.letGo()
        await withCheckedContinuation { done in MemoryStore.queue.async { Task { @MainActor in done.resume() } } }
        #expect(handed == nil, "a keyboard gone away isn't given the memory")
        keyboard.save(TypingMemory(), sharing: false)
        #expect(try saved() == ["their"], "nor can it save over it")
    }

    private func refresh(_ keyboard: MemoryStore, sharing: Bool = false) async -> TypingMemory? {
        var memory: TypingMemory?
        keyboard.refresh(sharing: sharing) { memory = $0 }
        await withCheckedContinuation { done in MemoryStore.queue.async { Task { @MainActor in done.resume() } } }
        return memory
    }

    private func write(words: [String], resets: Int? = 0) throws {
        var memory = TypingMemory()
        for word in words { memory.record(word, after: nil) }
        let saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(memory))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var file: [String: Any] = ["memory": saved]
        file["resets"] = resets
        try JSONSerialization.data(withJSONObject: file).write(to: url)
    }

    private func saved() throws -> [String] {
        MemoryStore.queue.sync {}
        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return ((saved?["memory"] as? [String: Any])?["counts"] as? [String: Int])?.keys.sorted() ?? []
    }
}
