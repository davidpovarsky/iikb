import KeyboardCore
import KeyboardStore
import KeyboardUI
import UIKit

/// What the keyboard knows of the host app it is typing into.
struct HostApp: Equatable, Sendable {
    let bundleID: String?
    let process: Int32
    let canReturn: Bool
}

@MainActor protocol DocumentPanel: PanelContent {
    var documentID: String? { get }
    var minimumFieldHeight: CGFloat { get }
    var fieldFirst: Bool { get }
    /// The keys leave it room for its field alone, with More in the bar.
    var alone: Bool { get set }
    var onOpen: () -> Void { get }
    func close(keeping: Bool, bar: SuggestionBar, theme: KeyboardTheme)
    func updateBar(_ bar: SuggestionBar, origin: CGFloat, keysUp: Bool, theme: KeyboardTheme)
}

/// An input control contributed by an extension (such as voice): the keyboard owns the bar's mic and the Record Key,
/// subscribes to `onLevel`, draws from `status`, and forwards taps, arms, disarms, and cancels here.
@MainActor protocol InputControl: AnyObject {
    var status: InputStatus { get }
    var onLevel: (Float, Double) -> Void { get set }
    func tap()
    func arm()
    func disarm()
    func cancel()
    func destinationChanged()
}

/// Lifecycle moments the keyboard broadcasts to its extensions.
enum KeyboardMoment {
    /// The keyboard is about to appear; fires on every `viewWillAppear`.
    case appeared(field: String?)
    /// The keys drew their first frame: time for work that would have slowed initial draw.
    case drewFirstFrame
    /// The active field changed; `outcomes` are finished dictation edits from the previous field, and `resume` lets an
    /// extension hand a kept draft back to the engine.
    case fieldChanged(String?, outcomes: [DictationDraft.Outcome], resume: (DictationDraft) -> Void)
    /// The active field emptied (typically sent); `outcomes` are finished dictation edits.
    case fieldSent(outcomes: [DictationDraft.Outcome])
    case hostLeft
    case hostCameBack(field: String?)
    case settingsChanged
    case menuClosed
    case disabled
    /// iOS is short of memory; comes once per warning however many keyboards are alive.
    case memoryWarning
    /// Another keyboard appeared, so this one stops listening to cross-process signals.
    case superseded
    /// The keyboard is disappearing.
    case gone(field: String?, draft: DictationDraft?, outcomes: [DictationDraft.Outcome])
}

/// What the keyboard offers an in-process feature (`KeyboardExtension`): the one way an extension reaches the document,
/// the bar, panels, and the host app. Extensions hold `surface` weakly.
@MainActor protocol KeyboardSurface: AnyObject {
    var fullAccess: Bool { get }
    /// Whether an extension's panels may let their text and files be dragged out: not over a private field, nor one the
    /// keyboard hasn't read yet.
    var allowsContentDrag: Bool { get }
    var settings: KeyboardSettings { get }
    var host: HostApp { get }
    var fieldID: String? { get }
    var destinationID: String? { get }
    var theme: KeyboardTheme { get }
    var keysUp: Bool { get }
    func updateHost()
    func feedback(_ haptic: KeyHaptics.Kind)
    func setKeys(up: Bool, replacement: UIView?)
    func finishWord()
    func documentChanged(switched: Bool)
    /// Writes text or dictation into the active document (the host field or an open panel's document), without drawing.
    func write(_ write: Write)
    /// Sets or clears a notice in the bar, drawn at the next `changed()`.
    func say(_ notice: String?)
    func changed()
    func open(_ url: URL)
    /// Opens `panel`, or closes the menu when `nil`.
    func show(_ panel: Panel?)
    /// Attaches an auxiliary hidden view (such as `LocalDictation`'s web view) into the keyboard's view hierarchy.
    func attach(_ child: UIView)
    func detach(_ child: UIView)
}

@MainActor
struct ExtensionRegistration {
    static let all = [
        Self(id: .chats, access: .network { !ChatAccountStore.load().isEmpty }, make: ChatsExtension.init),
        Self(id: .voice, access: .onDevice, make: VoiceExtension.init),
        Self(id: .snippets, access: .onDevice, make: SnippetsExtension.init),
    ]

    enum Access {
        case onDevice
        case network(authorized: @MainActor () -> Bool)
    }

    let id: ExtensionID
    let access: Access
    let make: @MainActor (FullKeyboardViewController) -> KeyboardExtension

    func enabled(on surface: KeyboardSurface) -> Bool {
        guard surface.settings.extensions.contains(id) else { return false }
        switch access {
        case .onDevice: return true
        case .network(let authorized): return surface.fullAccess && authorized()
        }
    }
}

@MainActor protocol KeyboardExtension: AnyObject {
    var input: InputControl? { get }
    var panels: [Panel: PanelContent] { get }
    func shelf(for panel: Panel, width: CGFloat) -> PanelResults?
    func keyboard(_ moment: KeyboardMoment)
    #if STAGE
        var stageReady: Bool { get }
    #endif
}

extension KeyboardExtension {
    var input: InputControl? { nil }
    var panels: [Panel: PanelContent] { [:] }
    func shelf(for panel: Panel, width: CGFloat) -> PanelResults? { panels[panel] }
    func keyboard(_ moment: KeyboardMoment) {}
    #if STAGE
        var stageReady: Bool { true }
    #endif
}
