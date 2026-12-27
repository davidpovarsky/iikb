import Foundation
import KeyboardCore
import notify
import os

/// Keeps what the keyboard learns in the extension's own container, since without Full Access it can't write to the
/// App Group. The app resets it by sharing a new reset token through `SettingsStore`; the keyboard starts over when the
/// token it sees differs from the one its memory was saved under.
/// With Full Access the keyboard also shares its touch model through the group, for the app to show.
///
/// Each keyboard view controller has a store of its own, since what it knows of the file belongs with the memory it
/// holds: iOS makes a new controller each time the keyboard comes up, often in a process whose last one read the file.
public final class MemoryStore {
    nonisolated private struct Saved: Codable {
        /// None in a memory `scripts/restore` put back, which is kept under whichever token there is now, so a restore
        /// undoes a reset.
        var resets: Int?
        var memory: TypingMemory
    }

    private static let resetsKey = "memoryResets"
    nonisolated private static let touchesChanged = "com.itorah.niv.touches"
    nonisolated private static let log = Logger(subsystem: "com.itorah.niv", category: "memory")

    nonisolated private static let file = StoredFile<Saved>(
        URL.applicationSupportDirectory.appending(path: "typing-memory.json"))

    private static var touches: StoredFile<TouchModel>? {
        AppGroup.library.map { StoredFile($0.appending(path: "touches.json")) }
    }

    private let own: UserDefaults
    private let group: () -> UserDefaults?

    /// The app raises the shared token on a reset. Reading only the keyboard's own would let it save old words over it.
    private func resetToken(sharing: Bool) -> Int? {
        let local = own.object(forKey: Self.resetsKey) as? Int
        guard sharing, let shared = group()?.object(forKey: Self.resetsKey) as? Int else { return local }
        if shared != local { own.set(shared, forKey: Self.resetsKey) }
        return shared
    }

    /// The saved file's date and the reset token. Each app gets a keyboard of its own, so another one may have saved
    /// since this one read, and a keyboard saves only over the version its memory was read from or its own last save:
    /// saving over anything else would wipe what the other learned, or everything when its read hasn't landed yet.
    nonisolated private struct Version: Equatable {
        var modified: MemoryFileRevision?
        var resets: Int?
    }

    package init(
        own: UserDefaults = .standard,
        group: @escaping () -> UserDefaults? = {
            AppGroup.library == nil ? nil : UserDefaults(suiteName: AppGroup.id)
        }
    ) {
        self.own = own
        self.group = group
    }

    /// The version this keyboard's memory was read from; none until its first read lands, or while the file can't be read.
    private var base: Version?
    /// Counts each `letGo`, so a read that lands after the keyboard went away isn't handed to it.
    private var generation = 0
    /// The version this keyboard last saved, kept on `queue`.
    nonisolated(unsafe) private var written: Version?
    /// The memory in the file as this keyboard last read or saved it, kept on `queue`: the keyboard saves each time it
    /// goes away and each time a field empties, and Bassim's iPhone logged a gigabyte of writes in six hours from
    /// saving what hadn't changed.
    nonisolated(unsafe) private var stored: TypingMemory?

    /// The memory as this process last read or saved it, with its version, kept on `queue`: every controller iOS keeps
    /// alive holds the memory only while it's on screen (`letGo`), and the next one to appear takes this copy instead of
    /// reading the file again while the file hasn't changed.
    nonisolated(unsafe) private static var latest: (version: Version, memory: TypingMemory)?

    /// Reads and writes the file in turn, off the main thread: at 20,000 words each takes a tenth of a second.
    nonisolated package static let queue = DispatchQueue(label: "com.itorah.niv.memory", qos: .userInitiated)

    /// Read from the file system each time: a URL caches its resource values, and `file.url` lives as long as the process.
    nonisolated private static var modified: MemoryFileRevision? {
        // WARNING: Atomic replacements can have the same timestamp after a restore or a clock change.
        MemoryFileRevision(file.url)
    }

    /// Hands `use` the saved memory when it isn't the one this keyboard has: on its first appearance, after another
    /// app's keyboard saved, or after the app reset it. A file that's there but can't be read is never handed over.
    package func refresh(sharing: Bool = false, _ use: @escaping @MainActor (TypingMemory) -> Void) {
        let base = base
        let generation = generation
        let resets = resetToken(sharing: sharing)
        Self.queue.async { [self] in
            var version = Version(modified: Self.modified, resets: resets)
            guard version != base, version != written else { return }
            var memory = TypingMemory()
            if let latest = Self.latest, latest.version == version {
                memory = latest.memory
            } else if version.modified != nil {
                guard case .value(var saved) = Self.file.read() else { return }
                // A restored memory takes the token at once, so a reset made after this read lets it go.
                if saved.resets == nil {
                    saved.resets = resets ?? 0
                    if Self.file.save(saved) {
                        version = Version(modified: Self.modified, resets: resets)
                        written = version
                    }
                }
                if let resets, saved.resets != resets {
                    // WARNING: A missing token would revive old words if the reset only cleared the in-memory copy.
                    version.modified = version.modified?.reset(Self.file, to: Saved(resets: resets, memory: memory))
                } else {
                    memory = saved.memory
                }
            }
            let touches = memory.touches.finite()
            if touches != memory.touches {
                Self.log.fault("touch model keys holding a NaN or infinity start over")
                memory.touches = touches
            }
            stored = memory
            Self.latest = (version, memory)
            Task { @MainActor [version, memory] in
                guard self.generation == generation else { return }
                self.base = version
                use(memory)
            }
        }
    }

    package func save(_ memory: TypingMemory, sharing: Bool) {
        guard let base else { return }
        let resets = resetToken(sharing: sharing)
        let touches = sharing ? Self.touches : nil
        Self.queue.async { [self] in
            let current = Version(modified: Self.modified, resets: resets)
            guard current == base || current == written, memory != stored else { return }
            guard Self.file.save(Saved(resets: resets ?? 0, memory: memory)) else { return }
            stored = memory
            written = Version(modified: Self.modified, resets: resets)
            if let written { Self.latest = (written, memory) }
            guard let touches, touches.save(memory.touches) else { return }
            notify_post(Self.touchesChanged)
        }
    }

    /// Forgets the memory this keyboard holds once it's off screen, after its last save, so a controller iOS keeps alive
    /// behind its app costs little: the phone kept 31 of them at once, each holding the whole memory. It can't save
    /// again until `refresh` hands it the memory anew.
    package func letGo() {
        base = nil
        generation += 1
        Self.queue.async { [self] in
            stored = nil
            written = nil
        }
    }

    private static let emoji = StoredFile<EmojiHistory>(
        URL.applicationSupportDirectory.appending(path: "emoji-history.json"))

    package static func loadEmoji() -> EmojiHistory {
        emoji.read().value ?? EmojiHistory()
    }

    package static func save(_ emoji: EmojiHistory) {
        Self.emoji.save(emoji)
    }

    public static func reset() {
        SettingsStore.set(Int.random(in: 1 ... .max), forKey: resetsKey)
        touches?.remove()
        PersonalNetwork.forget()
        notify_post(touchesChanged)
    }

    /// Where your taps land, as the keyboard last shared it.
    public static func sharedTouches() -> TouchModel? {
        touches?.read().value?.finite()
    }

    /// Calls `handler` on the main queue each time the keyboard shares new touches, until the token is cancelled.
    public static func observeTouches(_ handler: @escaping @MainActor @Sendable () -> Void) -> Int32 {
        var token: Int32 = 0
        notify_register_dispatch(touchesChanged, &token, .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
        return token
    }
}
