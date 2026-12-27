import Foundation
import KeyboardStore
import OSLog
import Synchronization

/// Notes what goes wrong with the keyboard itself in `KeyboardHealthLog`, one line per event, each with the memory left:
/// the main thread stalling a second or more (keys that don't answer), a memory warning, a keyboard process ended while
/// on screen, stuck key/delete repeats, dropped dictations, and a keyboard opening while controllers from earlier apps
/// are still alive.
@MainActor enum KeyboardHealth {
    /// The keyboard controllers alive in this process, this one included.
    private(set) static var alive = 0
    /// The keyboard controllers currently visible on screen in this process.
    private static var visible: Set<ObjectIdentifier> = []
    private static var warned: TimeInterval = -.infinity
    nonisolated private static let log = Logger(subsystem: "com.itorah.niv", category: "health")
    nonisolated private static let pid = ProcessInfo.processInfo.processIdentifier

    nonisolated static func note(_ line: String, _ fault: KeyboardHealthLog.Fault) {
        let memory = "\(KeyboardMemory.available >> 20) MB left of \(KeyboardMemory.limit >> 20)"
        log.error("\(line, privacy: .public): \(memory, privacy: .public)")
        KeyboardHealthLog.write("\(line): \(memory)", fault)
    }

    static func loaded() {
        alive += 1
    }

    static func appeared(_ controller: AnyObject, in app: String?) {
        shown(controller, in: app)
        guard alive > 1 else { return }
        note("the keyboard appeared in \(app ?? "an unknown app") with \(alive) controllers alive", .other)
    }

    static func hostCameBack(_ controller: AnyObject, in app: String?) {
        shown(controller, in: app)
    }

    private static func shown(_ controller: AnyObject, in app: String?) {
        visible.insert(ObjectIdentifier(controller))
        if alive > 0 { Watchdog.resume() }
        let breadcrumb = KeyboardHealthLog.Breadcrumb(
            pid: pid, app: app, alive: alive, availableMB: KeyboardMemory.available >> 20)
        KeyboardHealthLog.markShown(breadcrumb) { prior in
            note(
                "the previous keyboard process ended while on screen in \(prior.app ?? "an unknown app") (\(prior.alive) controllers, \(prior.availableMB) MB left)",
                .unexpectedEnd)
        }
    }

    static func hidden(_ controller: AnyObject) {
        visible.remove(ObjectIdentifier(controller))
        guard visible.isEmpty || alive == 0 else { return }
        Watchdog.pause()
        KeyboardHealthLog.clearShown(pid: pid)
    }

    static func closed(_ controller: AnyObject) {
        alive = max(0, alive - 1)
        hidden(controller)
    }

    /// Whether this is the first controller to hear this warning: iOS tells every live controller at once.
    static func firstToHear() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        defer { warned = now }
        guard now - warned > 1 else { return false }
        note("the keyboard got a memory warning with \(alive) controllers alive", .memoryWarning)
        return true
    }
}

/// Watches the main thread from a queue of its own while a keyboard is on screen: dispatches one ping at a time and
/// measures how long main took to answer from when it was dispatched (not from when this queue last ran). Pauses while
/// no keyboard is visible, and ignores gaps where the whole process was suspended.
nonisolated private enum Watchdog {
    private struct State {
        var running = false
        var checked: TimeInterval = 0
        var dispatched: TimeInterval?
    }

    private static let state = Mutex(State())
    private static let queue = DispatchQueue(label: "com.itorah.niv.keyboard.watchdog", qos: .utility)
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static let timer: DispatchSourceTimer = {
        // timer: a hang watchdog
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5)
        timer.setEventHandler(handler: check)
        return timer
    }()

    static func resume() {
        state.withLock { state in
            guard !state.running else { return }
            state.running = true
            state.checked = now
            state.dispatched = nil
            timer.resume()
        }
    }

    static func pause() {
        state.withLock { state in
            guard state.running else { return }
            state.running = false
            state.dispatched = nil
            timer.suspend()
        }
    }

    private static func check() {
        let sent: TimeInterval? = state.withLock { state in
            guard state.running else { return nil }
            let now = now
            if now - state.checked > 2 {
                state.dispatched = nil
            }
            state.checked = now
            guard state.dispatched == nil else { return nil }
            state.dispatched = now
            return now
        }
        guard let sent else { return }
        DispatchQueue.main.async { answer(sent: sent) }
    }

    private static func answer(sent: TimeInterval) {
        let stall: TimeInterval? = state.withLock { state in
            guard state.running, state.dispatched == sent else { return nil }
            state.dispatched = nil
            let now = now
            guard now - state.checked <= 2 else { return nil }
            return now - sent
        }
        guard let stall, stall >= 1 else { return }
        KeyboardHealth.note(
            "the keyboard's main thread stalled for \(String(format: "%.1f", stall)) s, so taps waited", .stall)
    }
}
