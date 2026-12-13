import AVFoundation
import KeyboardStore
import Observation
import UIKit
import VoiceCapture
import VoiceModels

/// Voice typing, in two steps that never wait on each other: the `Microphone` records a dictation the moment you ask,
/// and once you stop, the `VoiceModel` writes its finished `Recording` down, whatever state it was in when you started.
/// Dictations still being written are typed in the order you said them. After you dictate the microphone stays on for
/// as long as Keep Mic On says, so the keyboard can start the next dictation (`start`) here, with the app's models and
/// Clean's language model; with it off, the keyboard records and writes a dictation down itself (FullKeyboard's
/// `LocalDictation`), and `Transcripts` keeps what it leaves. Only the app turns the microphone off: the mic switch (`MicSwitch`),
/// Control Center's iikb Mic, Keep Mic On running out, or the microphone itself going deaf or taken. The keyboard can
/// only start a dictation.
@Observable @MainActor final class Listener {
    static let shared = Listener()

    private let microphone = Microphone()
    private var micOff: Task<Void, Never>?
    private var tokens: [Int32] = []
    private var recording: Take?
    /// Published only after the audio feed has actually begun.
    private var captureStarted = false
    /// The last words of `recording`, still coming in after you stopped.
    private var tail: Task<[Float], Never>?
    /// Recorded and not yet written, oldest first.
    private var writing: [Take] = []
    /// The last of `writing`, which each dictation waits for before it's written, so they're typed in order.
    private var written: Task<Void, Never>?
    /// The mic switch turned the microphone off: it goes off once what you said is written down, keeping iikb running
    /// till then.
    private var micOffOnceWritten = false
    /// The mic switch turned the microphone on: it stays on until the switch turns it off, whatever Keep Mic On says.
    private var held = false
    /// Another app took the microphone while it was on (an answered call): it comes back on by itself once iOS says
    /// that app is done, held by the mic switch if it was then. Nil when it doesn't come back.
    private var heldWhenTaken: Bool?
    /// iOS's own screen recording fails to save ("asset writer being in the wrong state") while another app holds the
    /// microphone, as Keep Mic On has it held: while the screen is recorded, the microphone is on only for a dictation,
    /// and comes back on as it was once the recording ends, as after a call.
    private var screenRecorded = false
    /// The last recording held no sound at all, so the microphone's input is taken to be dead: it goes off once nothing
    /// is being recorded or written, and the next dictation opens it fresh.
    private var deaf = false
    /// Why the last dictation couldn't be made or written down, for the app's `DictationBar` until you dismiss it or
    /// dictate again.
    private var failure: (title: String, reason: String)?
    /// Each level the microphone hears while recording, with the seconds recorded so far, for the app's waveform.
    var onLevel: ((Float, Double) -> Void)?

    var isMicOn: Bool { microphone.isOn }
    /// Turned off, and on only till what's being said and written is done.
    var isTurningMicOff: Bool { microphone.isOn && micOffOnceWritten }
    var isListening: Bool { captureStarted && recording != nil && tail == nil }
    var isWriting: Bool { !writing.isEmpty }

    /// What the app's `DictationBar` shows, nil once nothing is being recorded or written down and nothing failed.
    var shown: DictationBar.State? {
        if isListening { return .listening }
        if isWriting { return .writing(waiting: modelWaiting) }
        return failure.map { .failed(title: $0.title, reason: $0.reason) }
    }

    private var modelWaiting: String? {
        writing.first.map { VoiceModel.shared.waiting(for: $0.localeIdentifier) } ?? nil
    }

    func dismissFailure() {
        failure = nil
    }

    private init() {
        microphone.onLost = { Task { await Listener.shared.lose() } }
        microphone.onInterrupted = { Task { await Listener.shared.lose(comingBack: true) } }
        microphone.onFreed = { Listener.shared.comeBack() }
        microphone.onLevel = { level, recorded in
            guard Listener.shared.captureStarted else { return }
            Listener.shared.recording?.recorded = recorded
            Listener.shared.onLevel?(level, recorded)
        }
        VoiceModel.shared.onState = {
            guard Listener.shared.isWriting, Listener.shared.modelWaiting != Dictation.status.waiting else { return }
            Listener.shared.publish()
        }
        tokens = [
            Dictation.observe(.finish) { keyboard in
                Task { await Listener.shared.finish(in: keyboard, closeAfter: true) }
            },
            Dictation.observe(.start) {
                guard Listener.shared.microphone.isOn else { return }
                let locale = Dictation.requestedLocale
                Task { await Listener.shared.start(requiresOpenMic: true, localeIdentifier: locale) }
            },
            Dictation.observe(.cancel) { Listener.shared.cancel() },
            Dictation.observe(.micOff) { Task { await Listener.shared.turnMicOff() } },
        ]
        screenRecorded = Self.isScreenRecorded
        NotificationCenter.default.addObserver(
            forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                Listener.shared.screenRecorded = Self.isScreenRecorded
                if Listener.shared.screenRecorded { Listener.shared.keepMicOn() } else { Listener.shared.comeBack() }
            }
        }
    }

    private static var isScreenRecorded: Bool {
        UIApplication.shared.connectedScenes.contains { ($0 as? UIWindowScene)?.screen.isCaptured == true }
    }

    /// Returns once the microphone is recording, which iOS starts only with the app in front.
    func start(requiresOpenMic: Bool = false, localeIdentifier: String? = nil) async {
        let session = SettingsStore.voiceSession
        _ = await tail?.value
        guard SettingsStore.voiceEnabled, SettingsStore.voiceSession == session, recording == nil, !requiresOpenMic || (microphone.isOn && !micOffOnceWritten) else { return }
        micOff?.cancel()
        micOffOnceWritten = false
        failure = nil
        let take = Take(localeIdentifier: localeIdentifier ?? SettingsStore.load().dictationLocale)
        take.app = Dictation.host
        captureStarted = false
        recording = take
        publish()
        do {
            let allowed = await AVAudioApplication.requestRecordPermission()
            Dictation.micAllowed = allowed
            // WARNING: the shared receipt may be unavailable even when iOS granted permission.
            guard recording === take else { return }
            guard SettingsStore.voiceEnabled, session == SettingsStore.voiceSession else {
                recording = nil
                publish()
                return
            }
            guard allowed else { throw Failure.microphone }
            try microphone.open()
            VoiceModel.shared.micIsOn = true
            take.mic = microphone.input
            let file = Transcripts.shared.recording(of: take.id)
            microphone.record(to: file)
            captureStarted = true
            publish()
            Recording.saveLocale(take.localeIdentifier, for: file)
            VoiceModel.shared.prepareForDictation(localeIdentifier: take.localeIdentifier)
        } catch {
            guard recording === take else { return }
            captureStarted = false
            recording = nil
            closeMic("it couldn't start")
            fail(
                "Couldn’t listen", error.localizedDescription,
                notice: error is Failure ? "Allow the mic in Settings › Apps › iikb" : nil)
        }
    }

    /// Has the dictation written down and typed in `keyboard`, the keyboard you stopped it in (nil from the app's
    /// screen, for the next keyboard to show), and returns once your last word is in.
    func finish(in keyboard: UInt64? = nil, closeAfter: Bool = false) async {
        if closeAfter {
            held = false
            heldWhenTaken = nil
            micOff?.cancel()
            micOffOnceWritten = true
        }
        if let take = recording, tail == nil {
            guard captureStarted else {
                // A stop during permission preparation cancels the pending request without
                // manufacturing an empty recording or leaving the state in writing.
                captureStarted = false
                recording = nil
                keepMicOn()
                publish()
                return
            }
            take.keyboard = keyboard
            if keyboard != nil { take.app = Dictation.host }
            let tail = Task {
                let sound = await microphone.stop()
                take.capture = microphone.heard
                take.unaimed = microphone.unaimed
                captureStarted = false
                (recording, self.tail) = (nil, nil)
                return sound
            }
            self.tail = tail
            write(take, tail)
        }
        _ = await tail?.value
        if closeAfter, micOffOnceWritten, recording == nil {
            // Let the final transcription finish; keepMicOn closes the session once no writing remains.
            keepMicOn()
            publish()
        }
    }

    /// Types nothing of the dictation being recorded: it's kept in Transcripts only.
    func cancel() {
        guard let take = recording, tail == nil else { return }
        guard captureStarted else {
            captureStarted = false
            recording = nil
            keepMicOn()
            publish()
            return
        }
        let sound = microphone.cut()
        take.capture = microphone.heard
        take.unaimed = microphone.unaimed
        captureStarted = false
        recording = nil
        take.typed = false
        write(take, Task { sound })
    }

    /// Types nothing: the dictation being recorded, and any still being written, are kept in Transcripts only.
    func disableVoice() {
        heldWhenTaken = nil
        for take in writing { take.typed = false }
        cancel()
        closeMic("Voice turned off")
        publish()
    }

    private func write(_ take: Take, _ sound: Task<[Float], Never>) {
        take.stopped = .now
        writing.append(take)
        publish()
        let before = written
        nonisolated(unsafe) var background = UIBackgroundTaskIdentifier.invalid
        background = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
        written = Task {
            defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
            await before?.value
            await deliver(take, await sound.value)
        }
    }

    /// Writes a dictation down, keeps it in Transcripts, and leaves it for the keyboard to type unless you canceled it.
    /// One that can't be written now is written the next time the app opens, since its recording is still on disk.
    private func deliver(_ take: Take, _ samples: [Float]) async {
        let seconds = Double(samples.count) / Recording.format.sampleRate
        let sounded = samples.contains { $0 != 0 }
        let silent = take.stopped.timeIntervalSince(take.started) >= 1 && !sounded
        deaf = silent
        do {
            let written = try await VoiceModel.shared.write(
                samples, for: take.app, localeIdentifier: take.localeIdentifier, request: take.typed ? .dictation(startedWith: take.modelID) : .saved)
            writing.removeAll { $0 === take }
            Transcripts.shared.add(
                written.text, heard: written.heard, id: take.id, at: take.started, seconds: seconds, typed: take.typed,
                model: written.model, mic: take.mic, voiceProcessing: false, capture: take.capture,
                unaimed: take.unaimed, levels: Recording.levels(samples), app: take.app, clean: written.clean,
                localeIdentifier: take.localeIdentifier)
            if take.typed, !written.text.isEmpty {
                Dictation.leave(
                    .heard(
                        written.text, plain: written.plain, keyboard: take.keyboard, id: take.id,
                        localeIdentifier: take.localeIdentifier))
            } else if take.typed, silent {
                Dictation.leave(.notice("Mic gave no sound"))
            }
            publish()
            HostApp.log.notice(
                "\(written.model, privacy: .public) wrote \(seconds, format: .fixed(precision: 1))s down \(Date.now.timeIntervalSince(take.stopped), format: .fixed(precision: 2))s after the stop, \(VoiceModel.written, format: .fixed(precision: 1)) MB written since iikb started"
            )
        } catch {
            writing.removeAll { $0 === take }
            fail(
                "Couldn’t write it down",
                "\(error.localizedDescription) The recording is kept, and written down when iikb next opens.",
                notice: "Saved to Transcripts")
        }
        keepMicOn()
        Task { await Transcripts.shared.rewriteApple() }
    }

    /// Starts Keep Mic On's countdown over, or turns the microphone off now when it's Off, once nothing is being
    /// recorded or written, unless the mic switch holds it on and it isn't deaf. Until then the microphone stays on: that
    /// keeps iikb running in the background to write, and its lock tells the keyboard iikb is still there. While the
    /// screen is recorded it goes off at once, to come back on once the recording ends.
    func keepMicOn() {
        micOff?.cancel()
        guard microphone.isOn, recording == nil, writing.isEmpty else { return }
        guard !deaf else { return closeMic("it gave no sound") }
        let seconds = SettingsStore.keepMicOn
        guard held || (seconds > 0 && !micOffOnceWritten) else {
            return closeMic(micOffOnceWritten ? "turned off" : "Keep Mic On is off")
        }
        if screenRecorded {
            let wasHeld = held || heldWhenTaken == true
            closeMic("the screen is recorded")
            heldWhenTaken = wasHeld
            return
        }
        guard !held, seconds != Dictation.micForever else { return }
        micOff = Task {
            try? await Task.sleep(for: .seconds(seconds))  // timer: Keep Mic On
            guard !Task.isCancelled, recording == nil, writing.isEmpty else { return }
            closeMic("Keep Mic On ran out")
        }
    }

    /// The microphone picked in Settings changed: hears from it now, into the recording going on, if there is one.
    func microphoneChanged() {
        guard Microphone.inFront else { return }
        microphone.restart()  // restart: in front
    }

    /// The mic switch, on: the microphone on with nothing recorded, so the keyboard starts each dictation in place, and
    /// kept on until the switch turns it off.
    func turnMicOn() async throws {
        guard SettingsStore.voiceEnabled else { return }
        let session = SettingsStore.voiceSession
        micOff?.cancel()
        micOffOnceWritten = false
        if !microphone.isOn {
            let allowed = await AVAudioApplication.requestRecordPermission()
            Dictation.micAllowed = allowed
            // WARNING: the shared receipt may be unavailable even when iOS granted permission.
            guard SettingsStore.voiceEnabled, session == SettingsStore.voiceSession else { return }
            guard allowed else { throw Failure.microphone }
            try microphone.open()
            VoiceModel.shared.micIsOn = true
        }
        held = true
        publish()
    }

    /// The mic switch, or Control Center's iikb Mic, off: what you're saying is kept, for the next keyboard to show to
    /// type, and the microphone goes off once every dictation is written down, so the keyboard records the next one
    /// itself.
    func turnMicOff() async {
        held = false
        heldWhenTaken = nil
        guard microphone.isOn else { return }
        micOffOnceWritten = true
        await finish()
        keepMicOn()
    }

    /// The engine couldn't start again after a change under it, or another app took the microphone: keep what was
    /// heard, and turn the microphone off now, since it hears nothing more. Taken by another app, it comes back on once
    /// that app is done (`comeBack`).
    private func lose(comingBack: Bool = false) async {
        guard microphone.isOn else { return }
        let wasHeld = held
        let session = SettingsStore.voiceSession
        await finish()
        guard session == SettingsStore.voiceSession else { return }
        closeMic(comingBack ? "another app took it" : "it couldn't start again")
        if comingBack { heldWhenTaken = wasHeld }
    }

    /// The app that took the microphone, or the screen recording, is done with it: on again as it was, from the
    /// background, where iOS lets an interrupted recording go on. If it doesn't, the next dictation opens the app as
    /// when the microphone is off.
    private func comeBack() {
        guard let wasHeld = heldWhenTaken, !microphone.isOn, !screenRecorded, SettingsStore.voiceEnabled else { return }
        heldWhenTaken = nil
        do {
            try microphone.open()
            VoiceModel.shared.micIsOn = true
            held = wasHeld
            HostApp.log.notice("the microphone came back on after another app had it")
            keepMicOn()
        } catch {
            HostApp.log.error(
                "the microphone couldn't come back on after another app had it: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Off, saying why in the log, which goes to the backup with it.
    private func closeMic(_ why: String) {
        micOff?.cancel()
        micOff = nil
        micOffOnceWritten = false
        held = false
        deaf = false
        guard microphone.isOn else { return }
        microphone.close()
        VoiceModel.shared.micIsOn = false
        publish()
        HostApp.log.notice("the microphone is off: \(why, privacy: .public)")
        Backup.syncAppAndVoiceLog()
    }

    private func fail(_ title: String, _ reason: String, notice: String? = nil) {
        failure = (LabL10n.text(title), LabL10n.text(reason))
        HostApp.log.error("\(title, privacy: .public): \(reason, privacy: .private)")
        Backup.syncAppAndVoiceLog()
        Dictation.leave(.notice(notice ?? title))
        publish()
    }

    private func publish() {
        var status = Dictation.Status()
        status.listening = isListening
        status.writing = writing.filter(\.typed).map(\.recorded)
        status.waiting = modelWaiting
        Dictation.publish(status)
    }

    private enum Failure: LocalizedError {
        case microphone

        var errorDescription: String? {
            switch self {
            case .microphone: "iikb needs the microphone. Turn it on in Settings › Apps › iikb."
            }
        }
    }
}

/// One dictation, from your tap to its transcript.
private final class Take {
    let id = UUID()
    let localeIdentifier: String
    let modelID = VoiceModel.shared.model.id

    init(localeIdentifier: String) {
        self.localeIdentifier = localeIdentifier
    }
    let started = Date.now
    var stopped = Date.now
    var mic: String?
    var capture: Capture?
    var unaimed: String?
    /// Seconds recorded, as the microphone counts them.
    var recorded: Double = 0
    var typed = true
    /// The keyboard you stopped it in, which types it.
    var keyboard: UInt64?
    /// The app that keyboard was in, or the one you started it in when you stopped it in iikb.
    var app: String?
}
