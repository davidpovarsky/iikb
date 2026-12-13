import AVFoundation
import FluidAudio
import KeyboardStore
import OSLog
import Observation
import UIKit
import VoiceCapture
import VoiceCore

nonisolated private let log = Logger(subsystem: "com.shahidy.iikb", category: "voice")

/// How far along a model is getting ready: a Parakeet, or Clean's (`CleanModel`).
public enum ModelState: Equatable, Sendable {
    case downloading(Double)
    case loading
    case ready
    case failed(String)
}

@Observable public final class VoiceModel {
    #if IIKB_WHISPER
        public static let models = SpeechModel.all + [.whisperSmall]
    #else
        public static let models = SpeechModel.all
    #endif
    public static let shared = VoiceModel()

    public private(set) var model: SpeechModel
    public private(set) var state = ModelState.loading { didSet { if state != oldValue { onState?() } } }
    @ObservationIgnored public var onState: (() -> Void)?
    @ObservationIgnored private var preparation: Task<SpeechModel.Write, any Error>?
    @ObservationIgnored private var loadID = 0
    @ObservationIgnored private var writes = 0
    @ObservationIgnored private var appleTasks: [String: Task<Void, any Error>] = [:]
    private var appleStates: [String: ModelState] = [:] {
        didSet { if appleStates != oldValue { onState?() } }
    }

    public var hebrewState: ModelState { appleStates["he_IL"] ?? .loading }
    /// Whether iikb has its microphone on, which gets the Parakeet and Clean's model ready and keeps them for the next
    /// dictation.
    @ObservationIgnored public var micIsOn = false {
        didSet {
            CleanModel.shared.micIsOn = micIsOn
            if micIsOn { prepareEnabledLanguages() } else { letGoIfIdle() }
        }
    }

    private init() {
        if let selected = SpeechModel.selected(SettingsStore.voiceModel, from: Self.models) {
            model = selected
        } else {
            model = .v3
            SettingsStore.voiceModel = model.id
        }
    }

    /// Lets go of the model in use, so only one is ever in memory, and gets the new one ready.
    public func pick(_ model: SpeechModel) {
        guard model != self.model else { return }
        SettingsStore.voiceModel = model.id
        self.model = model
        preparation?.cancel()
        preparation = nil
        prepare()
    }

    /// The picked model and how far along it is, in a few words.
    public var status: String {
        switch state {
        case .downloading(let done):
            "\(model.title), downloading \(done.formatted(.percent.precision(.fractionLength(0))))"
        case .loading: "\(model.title), getting ready"
        case .ready: "\(model.title), ready"
        case .failed: "\(model.title) couldn’t load"
        }
    }

    /// What dictations wait for while the model gets ready, in a few words for the keyboard's bar; nil once it's ready.
    public var waiting: String? {
        switch state {
        case .downloading(let done): "Model downloading, \(done.formatted(.percent.precision(.fractionLength(0))))"
        case .loading: "Model loading…"
        case .ready: nil
        case .failed: "Model couldn’t load"
        }
    }

    public func waiting(for localeIdentifier: String) -> String? {
        guard model.usesApple(for: localeIdentifier) else { return waiting }
        return switch appleStates[localeIdentifier] {
        case .ready: nil
        case .failed: "Apple dictation couldn’t load"
        default: "Preparing Apple dictation…"
        }
    }

    public func prepareEnabledLanguages() {
        let settings = SettingsStore.load()
        // Hebrew needs its own Apple speech assets, independently of the English model selection.
        if settings.languages.contains(where: { $0.id == "he" }) {
            prepareForDictation(localeIdentifier: "he_IL")
        }
        if settings.dictationLocale != "he_IL", !SpeechModel.isEnglish(settings.dictationLocale) {
            prepareForDictation(localeIdentifier: settings.dictationLocale)
        }
        if settings.languages.contains(where: { $0.id == "en" }),
            model == .apple || Transcriber.hasNeuralEngine
        {
            prepare()
        }
    }

    public func prepareForDictation(localeIdentifier: String) {
        if model.usesApple(for: localeIdentifier) {
            Task { try? await prepareApple(localeIdentifier) }
        } else {
            prepare()
        }
    }

    private func prepareApple(_ localeIdentifier: String) async throws {
        if let task = appleTasks[localeIdentifier] { return try await task.value }
        appleStates[localeIdentifier] = .loading
        if SpeechModel.isEnglish(localeIdentifier), model == .apple { state = .loading }
        let task = Task {
            try await boundedApple(seconds: 90) {
                try await AppleSpeech.prepare(localeIdentifier: localeIdentifier, installs: true)
            }
        }
        appleTasks[localeIdentifier] = task
        defer { appleTasks[localeIdentifier] = nil }
        do {
            try await task.value
            appleStates[localeIdentifier] = .ready
            if SpeechModel.isEnglish(localeIdentifier), model == .apple { state = .ready }
        } catch {
            appleStates[localeIdentifier] = .failed(error.localizedDescription)
            if SpeechModel.isEnglish(localeIdentifier), model == .apple { state = .failed(error.localizedDescription) }
            throw error
        }
    }

    private struct AppleTimeout: LocalizedError {
        var errorDescription: String? { "Apple dictation preparation or transcription timed out." }
    }

    @MainActor private final class AppleRace<Value: Sendable> {
        var continuation: CheckedContinuation<Value, any Error>?
        var work: Task<Void, Never>?
        var timer: Task<Void, Never>?
        func finish(_ result: Result<Value, any Error>) {
            guard let continuation else { return }
            self.continuation = nil
            work?.cancel()
            timer?.cancel()
            work = nil
            timer = nil
            continuation.resume(with: result)
        }
    }

    private func boundedApple<Value: Sendable>(
        seconds: Double, operation: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        let race = AppleRace<Value>()
        return try await withCheckedThrowingContinuation { continuation in
            race.continuation = continuation
            race.work = Task {
                do { race.finish(.success(try await operation())) } catch { race.finish(.failure(error)) }
            }
            race.timer = Task {
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }  // timer: a stalled dictation
                race.finish(.failure(AppleTimeout()))
            }
        }
    }

    private func writeApple(_ recording: [Float], localeIdentifier: String) async throws -> String {
        try await boundedApple(seconds: 45) {
            try await self.prepareApple(localeIdentifier)
            try Task.checkCancellation()
            return try await AppleSpeech.write(recording, installs: false, localeIdentifier: localeIdentifier)
        }
    }

    /// Downloads the picked Parakeet if it isn't on the iPhone yet, then loads it, unless it's loaded or on its way; one
    /// that failed is tried again. Its first load after an install of a new build or an iOS update compiles it for the
    /// Neural Engine; later ones read that from a cache. It asks iOS for time in the background to finish, since iOS suspends iikb there within seconds
    /// (once you're back in your app with the microphone off) and the compile with it.
    public func prepare() {
        guard case .load(_, let load) = model.app else {
            if model == .apple { prepareForDictation(localeIdentifier: "en_US") } else { state = .ready }
            return
        }
        guard preparation == nil else { return }
        state = .loading
        loadID += 1
        let id = loadID
        let model = model
        let began = Date.now
        let task = Task.detached {
            try await load { progress in
                Task { @MainActor in
                    let voice = VoiceModel.shared
                    guard voice.loadID == id, voice.preparation != nil, voice.state != .ready else { return }
                    voice.state = progress.map(ModelState.downloading) ?? .loading
                }
            }
        }
        preparation = task
        nonisolated(unsafe) var background = UIBackgroundTaskIdentifier.invalid
        background = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(background) }
        Task {
            defer { UIApplication.shared.endBackgroundTask(background) }
            do {
                _ = try await task.value
                guard self.preparation == task else { return }
                state = .ready
                log.notice(
                    "\(model.title, privacy: .public) ready after \(Date.now.timeIntervalSince(began), format: .fixed(precision: 1))s, \(VoiceModel.written, format: .fixed(precision: 1)) MB written since iikb started"
                )
                letGoIfIdle()
            } catch {
                guard self.preparation == task else { return }
                self.preparation = nil
                state = .failed(error.localizedDescription)
                log.error("\(model.title, privacy: .public) failed to load")
            }
        }
    }

    /// A finished recording written down by the picked model, once it's ready, with the model's name. Picking another
    /// model while it waits has that one write it.
    public func write(_ recording: [Float], localeIdentifier: String = Locale.current.identifier, request: SpeechModel.Request = .saved) async throws
        -> (heard: String, model: String)
    {
        writes += 1
        defer {
            writes -= 1
            letGoIfIdle()
        }
        while true {
            let selected = model
            guard let model = selected.provider(for: request) else { throw CancellationError() }
            if model.usesApple(for: localeIdentifier) {
                return (try await writeApple(recording, localeIdentifier: localeIdentifier), SpeechModel.apple.title)
            }
            do {
                let write: SpeechModel.Write
                switch model.app {
                case .ready(let available):
                    write = available
                case .load:
                    prepare()
                    guard let task = preparation else { throw CancellationError() }
                    write = try await task.value
                    guard preparation == task else { continue }
                }
                try Task.checkCancellation()
                return (try await write(recording), model.title)
            } catch {
                guard self.model != selected else { throw error }
            }
        }
    }
}

extension VoiceModel {
    /// The megabytes iikb has written to storage since it started, as iOS counts them against its disk-writes limit.
    public nonisolated static var written: Double {
        var usage = rusage_info_v4()
        return rusage(getpid(), RUSAGE_INFO_V4, &usage) == 0 ? Double(usage.ri_logical_writes) / 1_000_000 : 0
    }

    #if APP_STORE
        nonisolated private static func rusage(_ pid: pid_t, _ flavor: Int32, _ usage: UnsafeMutableRawPointer) -> Int32
        { -1 }
    #else
        /// libproc's `proc_pid_rusage`, in iOS's libSystem but not its SDK's headers.
        @_silgen_name("proc_pid_rusage")
        nonisolated private static func rusage(_ pid: pid_t, _ flavor: Int32, _ usage: UnsafeMutableRawPointer) -> Int32
    #endif
}

extension VoiceModel {
    private func letGoIfIdle() {
        guard !micIsOn, writes == 0, state == .ready, case .load(false, _) = model.app else { return }
        preparation = nil
    }
}
