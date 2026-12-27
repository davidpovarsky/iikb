import KeyboardCore
import KeyboardStore
import KeyboardUI
import UIKit

/// Voice typing as a contribution-based `KeyboardExtension`: contributes the mic `InputControl` and the `Transcripts`
/// panel, driving app dictation and in-keyboard `LocalDictation` through `KeyboardCore.VoiceInput` and `KeyboardSurface`.
@MainActor final class VoiceExtension: KeyboardExtension, InputControl {
    var input: InputControl? { self }
    var panels: [Panel: PanelContent] { [.transcripts: transcriptsPanel] }
    var onLevel: (Float, Double) -> Void = { _, _ in }

    private weak var surface: KeyboardSurface?
    private let local: LocalDictation
    private var voice = VoiceInput()
    private var appearance = UInt64.random(in: 1 ... .max)
    private var observers: [Int32] = []
    private var superseded = false
    private var commandTimeout: Task<Void, Never>?
    private var timeoutCommand: VoiceInput.AppCommand?
    private var away = false

    private lazy var transcriptsPanel: TranscriptsPanel = {
        let panel = TranscriptsPanel()
        panel.fullAccess = { [weak self] in self?.surface?.fullAccess ?? false }
        panel.canDragContent = { [weak self] in self?.surface?.allowsContentDrag == true }
        panel.onPaste = { [weak self] text in
            guard let surface = self?.surface else { return }
            surface.show(nil)
            surface.write(.text(text))
            surface.changed()
        }
        panel.onTurnOn = { [weak self] in self?.surface?.open(AppLink.settings) }
        return panel
    }()

    init(surface: KeyboardSurface) {
        self.surface = surface
        local = LocalDictation(
            attach: { [weak surface] in surface?.attach($0) },
            detach: { [weak surface] in surface?.detach($0) }
        )
        local.onLevel = { [weak self] level, recorded in
            guard let self else { return }
            self.voice.heard(recorded: recorded)
            self.onLevel(level, recorded)
        }
        local.onWritten = { [weak self] text, plain, id, localeIdentifier in
            guard let self else { return }
            guard !self.superseded else {
                KeyboardHealth.note("a dictation finished after another keyboard appeared", .lostDictation)
                return
            }
            self.surface?.write(.dictated(text, plain: plain, id: id.uuidString, localeIdentifier: localeIdentifier))
            self.surface?.changed()
        }
        local.onStartFailure = { [weak self] in
            guard let self, let surface = self.surface else { return }
            if self.local.needsApplePreparation(for: surface.settings.dictationLocale) {
                surface.say("Open Niv to prepare dictation for this language")
                surface.changed()
                return
            }
            self.perform(self.voice.startFailed(canReturn: surface.host.canReturn))
        }
        local.onNotice = { [weak self] message in
            self?.surface?.say(message)
            self?.surface?.changed()
        }
        local.onChange = { [weak self] in
            guard let self else { return }
            self.syncLocal()
            self.surface?.changed()
        }
    }

    isolated deinit {
        commandTimeout?.cancel()
        stopObserving()
    }

    var status: InputStatus {
        var current = voice
        current.localUpdated(localStatus)
        return current.status
    }

    func keyboard(_ moment: KeyboardMoment) {
        switch moment {
        case .appeared:
            away = false
            superseded = false
            appearance = .random(in: 1 ... .max)
            guard surface?.fullAccess == true else { return }
            if observers.isEmpty {
                observers = [
                    Dictation.observe(.changed) { [weak self] in self?.changed() },
                    Dictation.observeLevel { [weak self] level, recorded in
                        guard let self else { return }
                        self.voice.heard(recorded: recorded)
                        self.onLevel(level, recorded)
                    },
                ]
            }
            changed()
        case .drewFirstFrame:
            if let surface, surface.fullAccess, !Dictation.micIsOn {
                local.prepare(localeIdentifier: surface.settings.dictationLocale)
            }
        case .fieldChanged(let field, let outcomes, let resume):
            destinationChanged()
            if let kept = Dictation.takeDraft() {
                if let field, kept.field == field {
                    resume(kept.draft)
                } else {
                    Dictation.leave(kept.draft.outcomes(sent: false))
                }
            }
            Dictation.leave(outcomes)
        case .fieldSent(let outcomes):
            Dictation.leave(outcomes)
        case .hostLeft:
            away = true
            local.keyboardWillHide()
        case .hostCameBack:
            away = false
            destinationChanged()
            if let surface, surface.fullAccess, !Dictation.micIsOn {
                local.prepare(localeIdentifier: surface.settings.dictationLocale)
            }
        case .disabled:
            stopObserving()
            local.disable()
        case .settingsChanged:
            local.modelChanged()
            // The language dictated may have changed, which another model may write.
            if let surface, surface.fullAccess, !observers.isEmpty, !away, !Dictation.micIsOn {
                local.prepare(localeIdentifier: surface.settings.dictationLocale)
            }
        case .menuClosed:
            break
        case .memoryWarning:
            local.memoryWarning()
        case .superseded:
            superseded = true
            local.keyboardWillHide()
            syncLocal()
            if voice.hasActiveDictation {
                KeyboardHealth.note("another keyboard appeared while a dictation was still active", .other)
            }
            stopObserving()
        case .gone(let field, let draft, let outcomes):
            commandTimeout?.cancel()
            commandTimeout = nil
            away = false
            Dictation.leave(outcomes)
            _ = voice.move(to: nil)
            local.keyboardWillHide()
            stopObserving()
            Dictation.keep(draft, in: field)
        }
    }

    func destinationChanged() {
        let next = surface?.destinationID
        if voice.move(to: next), !observers.isEmpty {
            appearance = .random(in: 1 ... .max)
            if voice.app.listening { Dictation.send(.cancel) }
            local.keyboardWillHide()
        }
        if !away {
            local.appeared(in: next)
            changed()
        }
    }

    private var waitingForDocument: Bool { surface?.fieldID != nil && surface?.destinationID == nil }

    func tap() {
        guard let surface, !waitingForDocument else { return }
        syncLocal()
        syncApp()
        perform(voice.tap(fullAccess: surface.fullAccess, micIsOn: voice.micIsOn))
    }

    func arm() {
        guard let surface, !waitingForDocument else { return }
        syncLocal()
        syncApp()
        perform(voice.arm(fullAccess: surface.fullAccess, micIsOn: voice.micIsOn))
    }

    func disarm() {
        perform(voice.disarm())
    }

    func cancel() {
        syncLocal()
        perform(voice.cancel())
    }

    private var localStatus: VoiceInput.LocalStatus {
        VoiceInput.LocalStatus(
            isRecording: local.isRecording, hears: local.hears, writing: local.writing, waiting: local.waiting,
            isStopping: local.isStopping)
    }

    private func syncLocal() {
        voice.localUpdated(localStatus)
    }

    private func stopObserving() {
        commandTimeout?.cancel()
        commandTimeout = nil
        timeoutCommand = nil
        observers.forEach(Dictation.stopObserving)
        observers = []
    }

    private func perform(_ actions: [VoiceInput.Action]) {
        guard let surface else { return }
        let app = surface.host.bundleID
        for action in actions {
            switch action {
            case .say(let message):
                surface.say(message)
            case .closeMenu:
                surface.show(nil)
            case .setDictationHost:
                Dictation.host = app
            case .stopLocal:
                local.stop()
            case .finishApp:
                Dictation.send(.finish, from: appearance)
            case .disarmLocal:
                local.disarm()
            case .startApp:
                Dictation.requestedLocale = surface.settings.dictationLocale
                Dictation.send(.start)
            case .startLocal:
                local.start(
                    for: app, style: surface.settings.dictation(in: app),
                    localeIdentifier: surface.settings.dictationLocale)
            case .armLocal:
                local.arm(
                    for: app, style: surface.settings.dictation(in: app),
                    localeIdentifier: surface.settings.dictationLocale)
            case .cancelLocal:
                local.cancel()
            case .cancelApp:
                Dictation.send(.cancel)
            case .openApp:
                surface.open(Dictation.Request(host: app, localeIdentifier: surface.settings.dictationLocale).url)
            case .redraw:
                surface.changed()
            }
        }
        syncLocal()
        reconcileCommandTimeout()
    }

    private func reconcileCommandTimeout() {
        guard let pending = voice.pendingAppCommand else {
            commandTimeout?.cancel()
            commandTimeout = nil
            timeoutCommand = nil
            return
        }
        // Start and stop have separate acknowledgement windows. A rapid stop must not inherit
        // the remainder of the previous start timer.
        guard timeoutCommand != pending || commandTimeout == nil else { return }
        commandTimeout?.cancel()
        timeoutCommand = pending
        commandTimeout = Task { [weak self] in
            // timer: a stalled dictation
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            guard let self, self.timeoutCommand == pending else { return }
            self.commandTimeout = nil
            self.timeoutCommand = nil
            self.syncApp()
            guard self.voice.pendingAppCommand == pending else { return }
            self.perform(self.voice.appCommandTimedOut())
        }
    }

    private func syncApp() {
        let appStatus = Dictation.status
        voice.appUpdated(
            micIsOn: Dictation.micIsOn,
            status: VoiceInput.AppStatus(
                listening: appStatus.listening, writing: appStatus.writing, waiting: appStatus.waiting),
            recorded: Dictation.level.recorded)
    }

    private func changed() {
        guard !superseded, !away, !waitingForDocument, !observers.isEmpty else { return }
        syncApp()
        reconcileCommandTimeout()
        for (file, note) in Dictation.notes where Dictation.take(file) {
            switch note {
            case .heard(let text, let plain, let keyboard, let id, let localeIdentifier)
            where keyboard == nil || keyboard == appearance:
                surface?.write(.dictated(text, plain: plain, id: id?.uuidString, localeIdentifier: localeIdentifier))
            case .heard:
                KeyboardHealth.note(
                    "a dictation from the app wasn't typed: it belonged to another keyboard", .lostDictation)
                surface?.say("Saved to Transcripts")
            case .notice(let notice):
                surface?.say(notice)
            }
        }
        surface?.changed()
    }
}
