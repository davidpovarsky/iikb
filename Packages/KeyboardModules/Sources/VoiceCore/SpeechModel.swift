import Foundation
import KeyboardCore
import KeyboardStore

public nonisolated struct SpeechModel: Identifiable, Sendable, Equatable {
    public typealias Write = @Sendable ([Float]) async throws -> String
    public typealias Progress = @Sendable (Double?) -> Void
    public typealias Load = @Sendable (@escaping Progress) async throws -> Write

    public enum App: Sendable {
        case ready(Write)
        case load(keepWarm: Bool, Load)
    }

    /// Niv's Parakeet path explicitly decodes English. Never route another language to that decoder.
    public static func isEnglish(_ localeIdentifier: String) -> Bool {
        Locale(identifier: localeIdentifier).language.languageCode?.identifier == "en"
    }

    /// Every model but Apple's hears English only here, Whisper included: another language it could write has not been
    /// checked in Niv, so Hebrew always goes to Apple's (docs/FORK_DECISIONS.md).
    public func usesApple(for localeIdentifier: String) -> Bool {
        self == .apple || !Self.isEnglish(localeIdentifier)
    }

    public struct KeyboardModel: Sendable {
        public typealias Load = @Sendable (@escaping @Sendable () -> Int) async throws -> Write

        public let id: String
        public let title: String
        public let available: @Sendable () -> Bool
        public let load: Load

        public init(id: String, title: String, available: @escaping @Sendable () -> Bool, load: @escaping Load) {
            self.id = id
            self.title = title
            self.available = available
            self.load = load
        }
    }

    public struct UnavailableInKeyboard: Error {
        public init() {}
    }

    public enum Keyboard: Sendable {
        case app
        case onDevice(
            available: @Sendable () -> Bool = { true }, write: @Sendable ([Float], [String]) async throws -> String)
        case managed(KeyboardModel)

        public var writer: KeyboardDictation.Writer {
            switch self {
            case .app: .app
            case .onDevice: .ready
            case .managed: .managed
            }
        }

        public var available: Bool {
            switch self {
            case .app: false
            case .onDevice(let check, _): check()
            case .managed(let model): model.available()
            }
        }
    }

    public enum Request: Sendable {
        case dictation(startedWith: String)
        case saved
        case replaceApple
    }

    public let id: String
    public let title: String
    public let detail: String
    public let app: App
    public let keyboard: Keyboard

    private let acceptsSavedRecordings: Bool

    public init(
        id: String, title: String, detail: String, app: App, keyboard: Keyboard = .app,
        acceptsSavedRecordings: Bool = false
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.app = app
        self.keyboard = keyboard
        self.acceptsSavedRecordings = acceptsSavedRecordings
    }

    public func accepts(_ request: Request) -> Bool {
        switch request {
        case .dictation(let startedWith): id == startedWith || acceptsSavedRecordings
        case .saved: acceptsSavedRecordings
        case .replaceApple: version != nil
        }
    }

    public func provider(for request: Request) -> Self? {
        if accepts(request) { return self }
        if case .saved = request { return .apple }
        return nil
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    public static let all: [Self] = [.v3, .ultra, .apple]

    public static func selected(_ id: String?, from models: [Self] = all) -> Self? {
        guard let id, !id.isEmpty else { return .v3 }
        return models.first { $0.id == id }
    }

    @MainActor public static var picked: Self? { selected(SettingsStore.voiceModel) }

    /// The model that writes this language down: Apple's for all but English, whichever is picked.
    @MainActor public static func writes(_ localeIdentifier: String) -> Self? {
        guard isEnglish(localeIdentifier) else { return .apple }
        return picked
    }
}
