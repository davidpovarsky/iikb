import KeyboardCore
import KeyboardStore
import KeyboardUI
import OSLog
import UIKit

@MainActor final class ChatsExtension: KeyboardExtension {
    private weak var surface: KeyboardSurface?
    private let chats = Chats()
    private let photos = ChatPhotos()
    private var observer: Int32?
    private var presented = false
    private var requested: String?
    private var drafts: [String: String] = [:]
    private var attachments: [String: [UnsentPhoto]] = [:]
    private var askedFrom: Int32?

    var panels: [Panel: PanelContent] { [.chats: panel] }

    func shelf(for panel: Panel, width: CGFloat) -> PanelResults? {
        width >= 375 ? shelf : nil
    }

    private lazy var shelf: ChatShelf = {
        let shelf = ChatShelf(chats: chats)
        shelf.fullAccess = { [weak self] in self?.surface?.fullAccess == true }
        shelf.onTurnOn = { [weak self] in self?.surface?.open(AppLink.settings) }
        shelf.onPick = { [weak self] chat in
            guard let self else { return }
            surface?.feedback(.other)
            requested = chat.key
            surface?.show(.chats)
        }
        return shelf
    }()

    private lazy var panel: ChatPanel = {
        let panel = ChatPanel(chats: chats)
        panel.onOpen = { [weak self, weak panel] in
            guard let self else { return }
            presented = true
            panel?.documentID = requested
            chats.start(at: requested)
            keep()
        }
        panel.onClose = { [weak self] in self?.close(keeping: $0) }
        panel.fullAccess = { [weak self] in self?.surface?.fullAccess == true }
        panel.canDragContent = { [weak self] in self?.surface?.allowsContentDrag == true }
        panel.onTurnOn = { [weak self] in self?.surface?.open(AppLink.settings) }
        panel.onSend = { [weak self] in self?.send() }
        panel.onFocus = { [weak self] in
            self?.surface?.feedback(.other)
            self?.setKeys(up: true)
        }
        panel.onBrowse = { [weak self] in self?.setKeys(up: false) }
        panel.onAttach = { [weak self] in self?.pickPhotos() }
        panel.onRemove = { [weak self] in self?.photos.remove(at: $0) }
        panel.onPastePhotos = { [weak self] in self?.photos.paste($0) }
        panel.onPick = { [weak self] in self?.pick($0) }
        panel.onOpenLink = { [weak self] in self?.surface?.open($0) }
        panel.onReplace = { [weak self] in self?.select($0, replacingWith: $1) }
        panel.onSelect = { [weak self] in self?.select($0) }
        return panel
    }()

    init(surface: KeyboardSurface) {
        self.surface = surface
        chats.changed = { [weak self] in
            guard let self else { return }
            guard presented, panel.documentID != target else {
                self.surface?.changed()
                return
            }
            panel.documentID = target
            self.surface?.documentChanged(switched: true)
            keep()
        }
        photos.canDragContent = { [weak self] in self?.surface?.allowsContentDrag == true }
        photos.changed = { [weak self] in
            guard let self, presented else { return }
            panel.photos = photos.attached.map(\.url)
            keep()
            self.surface?.changed()
        }
    }

    isolated deinit {
        stop()
    }

    func keyboard(_ moment: KeyboardMoment) {
        switch moment {
        case .appeared, .settingsChanged:
            reload()
            if observer == nil {
                observer = KeyboardSignal.observePhotos { [weak self] in
                    guard let self, presented, panel.picking, let surface else { return }
                    photos.shown?.show(theme: surface.theme)
                }
            }
        case .fieldChanged(let field, _, _):
            if let field { restore(in: field) }
        case .menuClosed:
            if !presented { chats.stop() }
        case .hostLeft:
            keep()
            chats.keep()
            chats.stop()
        case .hostCameBack:
            guard observer != nil else { return }
            reload(resuming: true)
        case .gone, .superseded:
            keep()
            chats.keep()
            stop()
        case .disabled:
            stop(disabling: true)
        case .memoryWarning, .fieldSent, .drewFirstFrame:
            break
        }
    }

    #if STAGE
        var stageReady: Bool { chats.stageReady(shelf: !presented) }
    #endif

    private func reload(resuming: Bool = false) {
        let previous = chats.services
        let open = target
        chats.reload()
        guard resuming || !previous.isEmpty && previous != chats.services else { return }
        if presented { chats.start(at: open) } else if shelf.window != nil { chats.start(opening: false) }
    }

    private func stop(disabling: Bool = false) {
        if let observer { KeyboardSignal.stopObserving(observer) }
        observer = nil
        chats.stop(disabling: disabling)
    }

    private func select(_ range: Range<Int>, replacingWith text: String? = nil) {
        guard presented else { return }
        panel.line.select(range)
        if let text { panel.line.insert(text) }
        surface?.documentChanged(switched: false)
    }

    private func pick(_ index: Int) {
        guard presented, chats.list.indices.contains(index) else { return }
        surface?.feedback(.other)
        let chat = chats.list[index]
        guard chat != chats.open else { return }
        let line = panel.line
        if let previous = target {
            drafts[previous] = line.text.isEmpty ? nil : line.text
            attachments[previous] = photos.attached.isEmpty ? nil : photos.attached
        }
        line.clear()
        line.insert(drafts.removeValue(forKey: chat.key) ?? drafts.removeValue(forKey: chat.id) ?? "")
        requested = chat.key
        chats.pick(chat)
        photos.restore(attachments.removeValue(forKey: chat.key) ?? [])
    }

    private func send() {
        guard presented, let surface else { return }
        surface.feedback(.separator)
        surface.finishWord()
        let text = panel.line.take().trimmingCharacters(in: .whitespacesAndNewlines)
        surface.documentChanged(switched: false)
        guard !text.isEmpty || !photos.attached.isEmpty else { return }
        if chats.send(text, photos: photos.attached) {
            // With its box alone the chat can't show what was sent, so it comes back down then too.
            if !photos.attached.isEmpty || panel.alone { setKeys(up: false) }
            photos.clear()
        } else {
            panel.line.insert(text)
            surface.documentChanged(switched: false)
        }
    }

    private func setKeys(up: Bool, picking: Bool = false) {
        panel.picking = picking
        surface?.setKeys(up: up, replacement: picking ? photos.grid : nil)
        keep()
    }

    private func pickPhotos() {
        guard presented else { return }
        surface?.feedback(.other)
        if panel.picking { return setKeys(up: false) }
        showPhotos()
    }

    private func showPhotos() {
        guard let surface else { return }
        photos.grid.onAllow = { [weak self] in self?.allowPhotos() }
        photos.grid.show(theme: surface.theme)
        setKeys(up: true, picking: true)
    }

    private func allowPhotos() {
        guard let surface else { return }
        surface.updateHost()
        let host = surface.host
        guard host.canReturn else {
            surface.say(
                KeyboardL10n.text("To allow photos, open Chats in another app. iikb can’t bring you back here."))
            return surface.changed()
        }
        askedFrom = host.process
        keep()
        surface.open(AppLink.Photos(back: host.bundleID).url)
    }

    private struct KeptChat: Codable {
        var field: String
        var chat: String?
        var text: String
        var keysUp: Bool
        var drafts: [String: String]
        var photos: [UnsentPhoto]?
        var attachments: [String: [UnsentPhoto]]?
        var picking: Bool?
        var askedFrom: Int32?

        func opens(in field: String, of process: Int32) -> Bool {
            field == self.field || (process > 0 && process == askedFrom)
        }
    }

    private static let kept = StoredFile<KeptChat>(URL.applicationSupportDirectory.appending(path: "chat-kept.json"))
    private static let log = Logger(subsystem: "com.itorah.niv", category: "chats")

    private var target: String? { chats.open?.key ?? requested }

    private func keep() {
        guard presented, let surface, let field = surface.fieldID else { return }
        Self.kept.save(
            KeptChat(
                field: field, chat: target, text: panel.line.text, keysUp: surface.keysUp && !panel.picking,
                drafts: drafts, photos: photos.attached, attachments: attachments.isEmpty ? nil : attachments,
                picking: panel.picking, askedFrom: askedFrom))
    }

    private func restore(in field: String) {
        guard let kept = Self.kept.read().value, let surface else { return }
        let host = surface.host
        let opens = kept.opens(in: field, of: host.process)
        let waits = !opens && kept.askedFrom != nil
        if !waits { Self.kept.remove() }
        Self.log.notice(
            "kept chat \(opens ? "opens" : waits ? "waits" : "goes", privacy: .public) in process \(host.process) of \(host.bundleID ?? "an unnamed app", privacy: .public), asked from \(kept.askedFrom.map { "\($0)" } ?? "none", privacy: .public)"
        )
        guard opens else { return }
        chats.reload()
        askedFrom = KeyboardSignal.photosAllowed ? nil : kept.askedFrom
        drafts = kept.drafts
        attachments = kept.attachments ?? [:]
        requested = kept.chat
        panel.line.insert(kept.text)
        photos.restore(kept.photos ?? [])
        panel.photos = photos.attached.map(\.url)
        surface.show(.chats)
        if kept.picking == true { showPhotos() } else if kept.keysUp { setKeys(up: true) }
    }

    private func close(keeping: Bool) {
        if keeping { keep() } else { Self.kept.remove() }
        presented = false
        chats.stop()
        photos.dropGrid()
        photos.clear()
        panel.photos = []
        panel.picking = false
        panel.documentID = nil
        panel.line.clear()
        drafts = [:]
        attachments = [:]
        requested = nil
        askedFrom = nil
    }
}
