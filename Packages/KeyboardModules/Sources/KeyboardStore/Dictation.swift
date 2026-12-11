import Foundation
import KeyboardCore
import notify

/// Voice typing between the keyboard and the app. While the app has the microphone on, the keyboard asks it to start
/// and stop, the app listens until the keyboard (or the app) says it's done, and leaves what it wrote down in the App
/// Group for the keyboard to type; with the microphone off the keyboard records and writes a dictation down itself, and
/// leaves it for the app to keep in Transcripts (`Made`). Each side tells the other through a Darwin notification. The
/// app alone writes the `Status`, the keyboard alone its `host`; the app leaves each `Note` in a file of its own that the
/// keyboard takes by removing it, and the keyboard leaves what each dictation became the same way for the app (`edits`,
/// `made`), so the two never write the same file.
public enum Dictation {
    /// What the app is doing. Recording and writing are separate: the app records a new dictation while the ones before
    /// are still being written down, and has them typed in the order you said them.
    public struct Status: Codable, Equatable, Sendable {
        public var listening = false
        /// How long each dictation the app has recorded and is still writing down to type is, in seconds, oldest first.
        public var writing: [Double] = []
        /// What those dictations wait for while the model gets ready, in a few words; nil once it's ready.
        public var waiting: String?

        public init(listening: Bool = false, writing: [Double] = [], waiting: String? = nil) {
            self.listening = listening
            self.writing = writing
            self.waiting = waiting
        }
    }

    /// What the app leaves for the keyboard.
    public enum Note: Codable, Equatable, Sendable {
        /// A dictation written down, typed only by the keyboard you stopped it in (`keyboard`, which it sent with
        /// `finish`), so it never lands in a field you didn't say it for; one stopped in the app (its Done)
        /// is typed by the next keyboard to see it.
        /// `plain` is what the model wrote with your vocabulary, no style or lists, which a field of addresses or digits reads.
        /// `id` is its transcript's, which the keyboard leaves beside what the dictation became (`edits`).
        case heard(String, plain: String, keyboard: UInt64?, id: UUID?, localeIdentifier: String? = nil)
        /// Something to tell you about a dictation: why it couldn't be made or written down, or where it went.
        case notice(String)
    }

    /// A dictation the keyboard recorded itself, with the microphone off, left with its sound for the app to keep in
    /// Transcripts. `written` is nil when the keyboard didn't write it down (you canceled it, or the keyboard went away
    /// first): the app writes it. `typed` is false for one you canceled or the keyboard couldn't type.
    nonisolated public struct Made: Codable, Equatable, Sendable {
        public struct Written: Codable, Equatable, Sendable {
            /// As your style and vocabulary have it, as the keyboard typed it.
            public var text: String
            /// As the voice model wrote it.
            public var heard: String
            public var model: String

            public init(text: String, heard: String, model: String) {
                (self.text, self.heard, self.model) = (text, heard, model)
            }
        }

        public var id: UUID
        /// When you started it.
        public var date: Date
        public var seconds: Double
        public var typed: Bool
        public var written: Written?
        /// The bundle ID of the app it was said for (`host`).
        public var app: String?
        /// The microphone that heard it, as WebKit names it.
        public var mic: String?
        public var localeIdentifier: String?

        public init(
            id: UUID, date: Date, seconds: Double, typed: Bool, written: Written?, app: String?, mic: String?,
            localeIdentifier: String? = nil
        ) {
            (self.id, self.date, self.seconds, self.typed) = (id, date, seconds, typed)
            (self.written, self.app, self.mic) = (written, app, mic)
            self.localeIdentifier = localeIdentifier
        }
    }

    public enum Signal: String, Sendable {
        /// The app changed the status.
        case changed = "com.itorah.niv.dictation"
        /// The keyboard wants what was said so far, carrying its `keyboard` in the notification's state.
        case finish = "com.itorah.niv.dictation.finish"
        /// The keyboard wants to dictate again while the app still has the microphone on.
        case start = "com.itorah.niv.dictation.start"
        /// The keyboard wants the dictation being recorded thrown away: never typed, kept only in Transcripts.
        case cancel = "com.itorah.niv.dictation.cancel"
        /// A keyboard appeared, carrying its `keyboard` in the state, so any other still listening (one whose app
        /// ended without it disappearing) stops, and only the keyboard you see takes what the app leaves.
        case appeared = "com.itorah.niv.dictation.appeared"
        /// How loud you are and how much has been recorded, carried in the notification's state (`level`).
        case level = "com.itorah.niv.dictation.level"
        /// The keyboard left what dictations became (`edits`), or a dictation it made itself (`made`).
        case edited = "com.itorah.niv.dictation.edited"
        /// Control Center's iikb Mic was turned off: the microphone goes off as Home's switch turns it off.
        case micOff = "com.itorah.niv.dictation.micoff"
        /// iOS answered the app's ask for access to the photos, which Chats' photo grid shares.
        case photos = "com.itorah.niv.photos"
    }

    /// How long the app may keep the microphone on after you dictate, in seconds, so the next dictation starts right
    /// on the keyboard instead of opening the app. Nothing is transcribed until you pick the mic again.
    public static let micChoices = [0, 30, 60, 300, 900, 3600, micForever]
    public static let micDefault = 300
    public static let micForever = Int.max

    public static func title(keepingMicOn seconds: Int) -> String {
        switch seconds {
        case ..<1: "Off"
        case ..<60: "\(seconds) Seconds"
        case 60: "1 Minute"
        case ..<3600: "\(seconds / 60) Minutes"
        case 3600: "1 Hour"
        case micForever: "Until Turned Off"
        default: "\(seconds / 3600) Hours"
        }
    }

    /// The link the keyboard opens the app with: dictate, then go back to `host`, the app you were typing in.
    public struct Request: Equatable, Sendable {
        public var host: String?
        public var localeIdentifier: String?

        public init(host: String?, localeIdentifier: String? = nil) {
            self.host = host
            self.localeIdentifier = localeIdentifier
        }

        public init?(_ link: URL) {
            guard ["niv", "hanlin-iikb", "iikb"].contains(link.scheme ?? ""), link.host() == "dictate" else {
                return nil
            }
            let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems
            host = items?.first { $0.name == "host" }?.value
            localeIdentifier = items?.first { $0.name == "locale" }?.value
        }

        public var url: URL {
            let link = URL(string: "niv://dictate")!
            var items: [URLQueryItem] = []
            if let host { items.append(URLQueryItem(name: "host", value: host)) }
            if let localeIdentifier { items.append(URLQueryItem(name: "locale", value: localeIdentifier)) }
            return items.isEmpty ? link : link.appending(queryItems: items)
        }
    }

    private static var statusURL: URL? { AppGroup.library?.appending(path: "dictation.json") }

    private static var micURL: URL? { AppGroup.library?.appending(path: "mic.lock") }

    private static var notesURL: URL? { AppGroup.library?.appending(path: "notes") }

    private static var editsURL: URL? { AppGroup.library?.appending(path: "edits") }

    nonisolated private static var madeURL: URL? { AppGroup.library?.appending(path: "made") }

    private static var hostURL: URL? { AppGroup.library?.appending(path: "dictation-host.txt") }
    private static var localeURL: URL? { AppGroup.library?.appending(path: "dictation-locale.txt") }

    public static var requestedLocale: String? {
        // file: dictation channel (the locale frozen by the keyboard before requesting start)
        get { localeURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 } }
        // file: dictation channel (the locale frozen by the keyboard before requesting start)
        set { if let localeURL { try? Data((newValue ?? "").utf8).write(to: localeURL, options: .atomic) } }
    }

    private static var photosURL: URL? { AppGroup.library?.appending(path: "photos-allowed") }

    private static var micAllowedURL: URL? { AppGroup.library?.appending(path: "mic-allowed") }

    /// The app holds this lock while its microphone is on. The kernel lets go of it when the app ends however it ends,
    /// so the lock, unlike a status the app writes, can't outlive the app.
    public static func lockMic() -> Int32? {
        guard let micURL else { return nil }
        let descriptor = open(micURL.path, O_CREAT | O_RDWR, 0o644)  // file: lock
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
        return descriptor
    }

    public static func unlockMic(_ descriptor: Int32) {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }

    /// Control Center's iikb Mic, the Controls extension's one control, which shows `micIsOn`.
    public static let micControl = "com.itorah.niv.mic"

    /// Whether the app has the microphone on, so `start` reaches it without opening it.
    public static var micIsOn: Bool {
        guard let micURL else { return false }
        let descriptor = open(micURL.path, O_RDONLY)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        return flock(descriptor, LOCK_SH | LOCK_NB) != 0
    }

    /// The app the keyboard was in when it last started or stopped a dictation, its bundle ID, for Transcripts and
    /// Stats. Only the keyboard writes it, before it signals, so the app reads it as the signal comes; nil when the
    /// keyboard couldn't tell (`KeyboardHost`).
    public static var host: String? {
        // file: dictation channel (the app the keyboard is in)
        get { hostURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 } }
        // file: dictation channel (the app the keyboard is in)
        set { if let hostURL { try? Data((newValue ?? "").utf8).write(to: hostURL, options: .atomic) } }
    }

    /// Whether iOS let iikb show your photos when the app last asked. Only the app writes it, before it sends
    /// `Signal.photos`. A keyboard keeps the answer it first read for as long as it runs, and touching the library while
    /// that answer is "not asked" makes iOS ask over the app you're in, so the keyboard reads this one instead.
    public static var photosAllowed: Bool {
        // file: photos channel (iOS's answer to the app)
        get { photosURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
        set {
            guard let photosURL else { return }
            // file: photos channel (iOS's answer to the app)
            if newValue { try? Data().write(to: photosURL) } else { try? FileManager.default.removeItem(at: photosURL) }
        }
    }

    /// Whether iOS let iikb use the microphone when the app last asked. Only the app writes it. A keyboard keeps the
    /// answer it read as it started, so one started before the app was given the microphone reads this one too.
    public static var micAllowed: Bool {
        // file: microphone channel (iOS's answer to the app)
        get { micAllowedURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
        set {
            guard let micAllowedURL else { return }
            if newValue {
                try? Data().write(to: micAllowedURL)  // file: microphone channel (iOS's answer to the app)
            } else {
                try? FileManager.default.removeItem(at: micAllowedURL)
            }
        }
    }

    public static var status: Status {
        // file: dictation status, rewritten on each change
        statusURL.flatMap { try? JSONDecoder().decode(Status.self, from: Data(contentsOf: $0)) } ?? Status()
    }

    public static func publish(_ status: Status) {
        guard let statusURL else { return }
        // file: dictation status, rewritten on each change
        try? JSONEncoder().encode(status).write(to: statusURL, options: .atomic)
        send(.changed)
    }

    /// Leaves a note for the keyboard, after the ones before it.
    public static func leave(_ note: Note) {
        leave([note], in: notesURL)
        send(.changed)
    }

    /// The notes the app has left, oldest first, each where `take` finds it.
    public static var notes: [(file: URL, note: Note)] {
        files(in: notesURL).map { ($0.file, $0.value) }
    }

    /// Leaves what each dictation typed became once its field was sent or left, for the app to keep with its transcript.
    public static func leave(_ edits: [DictationDraft.Outcome]) {
        guard !edits.isEmpty else { return }
        leave(edits, in: editsURL)
        send(.edited)
    }

    /// What the keyboard says dictations became, oldest first, each where `take` finds it.
    public static var edits: [(file: URL, edit: DictationDraft.Outcome)] {
        files(in: editsURL).map { ($0.file, $0.value) }
    }

    /// Leaves a dictation the keyboard made itself for the app, its sound (a `Recording`, which this moves) first.
    public static func leave(_ made: Made, sound: URL) {
        guard let madeURL else { return }
        try? FileManager.default.createDirectory(at: madeURL, withIntermediateDirectories: true)
        guard (try? FileManager.default.moveItem(at: sound, to: self.sound(of: made.id))) != nil else { return }
        leave([made], in: madeURL)
        send(.edited)
    }

    /// The dictations the keyboard made itself, oldest first, each where `take` finds it, its sound at `sound(of:)`.
    nonisolated public static var made: [(file: URL, made: Made)] {
        files(in: madeURL).map { ($0.file, $0.value) }
    }

    /// Where a dictation the keyboard made keeps its sound until the app takes it.
    nonisolated public static func sound(of id: UUID) -> URL {
        (madeURL ?? URL.temporaryDirectory).appending(path: "\(id.uuidString).wav")
    }

    /// The dictations a keyboard was following as it went away, kept in its own container with the field they're in,
    /// so the next keyboard goes on following them there, or leaves what they became if it's in another field.
    public static func keep(_ draft: DictationDraft?, in field: String?) {
        guard let draft else { return }
        draftFile.save(Kept(field: field, draft: draft))
    }

    /// The dictations the last keyboard was following, which only one keyboard takes.
    public static func takeDraft() -> (field: String?, draft: DictationDraft)? {
        guard let kept = draftFile.read().value, take(draftFile.url) else { return nil }
        return (kept.field, kept.draft)
    }

    private struct Kept: Codable {
        var field: String?
        var draft: DictationDraft
    }

    private static var draftFile: StoredFile<Kept> {
        StoredFile(URL.applicationSupportDirectory.appending(path: "dictation-draft.json"))
    }

    /// Takes a note or an edit, true for the one taker: removing its file succeeds once.
    public static func take(_ file: URL) -> Bool {
        (try? FileManager.default.removeItem(at: file)) != nil
    }

    private static func leave(_ values: [some Encodable], in folder: URL?) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for value in values {
            guard let data = try? JSONEncoder().encode(value) else { continue }
            let name = String(format: "%020llu-%@.json", clock_gettime_nsec_np(CLOCK_REALTIME), UUID().uuidString)
            // file: dictation channel (notes, edits and made, each taken by removing it)
            try? data.write(to: folder.appending(path: name), options: .atomic)
        }
    }

    nonisolated private static func files<Value: Decodable>(in folder: URL?) -> [(file: URL, value: Value)] {
        guard let folder,
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { file in
                // file: dictation channel (notes, edits and made, each taken by removing it)
                (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }.map {
                    (file, $0)
                }
            }
    }

    public static func send(_ signal: Signal) {
        notify_post(signal.rawValue)
    }

    /// Sends `finish` or `appeared` from `keyboard`, a number the keyboard picks each time it appears.
    public static func send(_ signal: Signal, from keyboard: UInt64) {
        if let token = stateTokens[signal] { notify_set_state(token, keyboard) }
        send(signal)
    }

    nonisolated private static let stateTokens = Dictionary(
        uniqueKeysWithValues: [Signal.finish, .appeared].map { signal in
            var token: Int32 = 0
            notify_register_check(signal.rawValue, &token)
            return (signal, token)
        })

    nonisolated private static let levelToken: Int32 = {
        var token: Int32 = 0
        notify_register_check(Signal.level.rawValue, &token)
        return token
    }()

    /// The microphone's loudness (RMS of a buffer), for the keyboard's mic to move with your voice, and the seconds the
    /// recording holds so far, for the time beside it.
    nonisolated public static func publish(level: Float, recorded seconds: Double) {
        notify_set_state(
            levelToken, UInt64(UInt32(min(seconds * 1000, Double(UInt32.max)))) << 32 | UInt64(level.bitPattern))
        notify_post(Signal.level.rawValue)
    }

    /// The last loudness and recorded seconds the app published.
    public static var level: (loudness: Float, recorded: Double) {
        var state: UInt64 = 0
        notify_get_state(levelToken, &state)
        return level(state)
    }

    /// Calls `handler` on the main queue with each loudness and recorded seconds the app publishes.
    public static func observeLevel(
        _ handler: @escaping @MainActor @Sendable (_ loudness: Float, _ recorded: Double) -> Void
    ) -> Int32 {
        var token: Int32 = 0
        notify_register_dispatch(Signal.level.rawValue, &token, .main) { token in
            var state: UInt64 = 0
            notify_get_state(token, &state)
            let level = level(state)
            MainActor.assumeIsolated { handler(level.loudness, level.recorded) }
        }
        return token
    }

    nonisolated private static func level(_ state: UInt64) -> (loudness: Float, recorded: Double) {
        (Float(bitPattern: UInt32(truncatingIfNeeded: state)), Double(state >> 32) / 1000)
    }

    /// Calls `handler` on the main queue on each `signal`, until the token is cancelled with `stopObserving`.
    public static func observe(_ signal: Signal, _ handler: @escaping @MainActor @Sendable () -> Void) -> Int32 {
        observe(signal) { _ in handler() }
    }

    /// Calls `handler` on the main queue on each `signal` with the keyboard it came from, nil when none said.
    public static func observe(
        _ signal: Signal, _ handler: @escaping @MainActor @Sendable (_ keyboard: UInt64?) -> Void
    ) -> Int32 {
        var token: Int32 = 0
        notify_register_dispatch(signal.rawValue, &token, .main) { token in
            var state: UInt64 = 0
            notify_get_state(token, &state)
            MainActor.assumeIsolated { handler(state == 0 ? nil : state) }
        }
        return token
    }

    public static func stopObserving(_ token: Int32) {
        notify_cancel(token)
    }
}
