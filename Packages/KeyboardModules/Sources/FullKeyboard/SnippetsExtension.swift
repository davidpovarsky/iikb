import KeyboardCore
import KeyboardStore
import KeyboardUI
import UIKit

@MainActor protocol SnippetsSurface: KeyboardSurface {
    var snippets: [Snippet] { get }
    var quicklinks: [Quicklink] { get }
    var fill: Fill? { get }
    func handle(_ event: KeyboardEvent)
}

@MainActor final class SnippetsExtension: KeyboardExtension {
    private weak var surface: SnippetsSurface?

    init(surface: SnippetsSurface) {
        self.surface = surface
    }

    private(set) lazy var panels: [Panel: PanelContent] = [
        .snippets: snippets, .quicklinks: quicklinks, .form: form,
    ]

    func shelf(for panel: Panel, width: CGFloat) -> PanelResults? {
        if panel == .quicklinks {
            guard let surface, !surface.quicklinks.isEmpty else { return nil }
        }
        return panels[panel]
    }

    func keyboard(_ moment: KeyboardMoment) {
        if case .settingsChanged = moment {
            snippets.reset()
            quicklinks.reset()
        }
    }

    private func insert(_ event: KeyboardEvent) {
        guard let surface else { return }
        surface.feedback(.input)
        surface.show(nil)
        surface.handle(event)
    }

    private func list(_ tool: Panel) -> SnippetsPanel {
        let panel = SnippetsPanel(tool)
        panel.fullAccess = { [weak self] in self?.surface?.fullAccess == true }
        panel.canDragContent = { [weak self] in self?.surface?.allowsContentDrag == true }
        panel.onTurnOn = { [weak self] in self?.surface?.open(AppLink.settings) }
        return panel
    }

    private lazy var snippets: SnippetsPanel = {
        let panel = list(.snippets)
        panel.items = { [weak self] in self?.surface?.snippets.map { SnippetsPanel.Item($0) } ?? [] }
        panel.onPick = { [weak self] id in
            guard let snippet = self?.surface?.snippets.first(where: { $0.id == id }) else { return }
            self?.insert(.snippet(snippet))
        }
        panel.onEdit = { [weak self] in self?.surface?.open(AppLink.snippets($0)) }
        panel.onCreate = { [weak self] in
            guard let surface = self?.surface, surface.fullAccess else { return .fullAccess }
            surface.feedback(.other)
            surface.handle(.createSnippet)
            return surface.fill == nil ? .empty : nil
        }
        return panel
    }()

    private lazy var quicklinks: SnippetsPanel = {
        let panel = list(.quicklinks)
        panel.items = { [weak self] in self?.surface?.quicklinks.map { SnippetsPanel.Item($0) } ?? [] }
        panel.onPick = { [weak self] id in
            guard let link = self?.surface?.quicklinks.first(where: { $0.id == id }) else { return }
            self?.insert(.quicklink(link, opening: false))
        }
        panel.onOpen = { [weak self] id in
            guard let surface = self?.surface, let link = surface.quicklinks.first(where: { $0.id == id }) else {
                return
            }
            surface.feedback(.other)
            surface.handle(.quicklink(link, opening: true))
        }
        panel.onEdit = { [weak self] in self?.surface?.open(AppLink.quicklinks($0)) }
        return panel
    }()

    private lazy var form: FormPanel = {
        let panel = FormPanel()
        panel.fill = { [weak self] in self?.surface?.fill }
        panel.focuses = { [weak self] in self?.surface?.fullAccess == true }
        panel.canDragContent = { [weak self] in self?.surface?.allowsContentDrag == true }
        panel.onField = { [weak self] in
            guard let surface = self?.surface else { return }
            surface.feedback(.other)
            surface.handle(.field($0))
        }
        panel.onNext = { [weak self] in
            guard let surface = self?.surface, let fill = surface.fill else { return }
            surface.feedback(.other)
            surface.handle(fill.isLast ? .submit : .field(fill.at + 1))
        }
        return panel
    }()
}
