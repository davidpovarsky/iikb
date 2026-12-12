import KeyboardCore
import KeyboardStore
import UIKit
import UniformTypeIdentifiers

/// A content selection owns its text for the whole drag, without typing it or changing the clipboard.
enum PanelTextDrag {
    struct Selection {
        var id: String
        var byteCount: Int
    }

    static func resolved(_ source: String, link: Bool) -> String? {
        guard source.utf8.count <= ClipboardStore.maximumRepresentationBytes else { return nil }
        let template = Template(source)
        // A row with arguments opens the existing form; its concrete preview can then be dragged.
        guard template.arguments.isEmpty else { return nil }
        return template.filled(encode: link ? Template.percentEncoded : { $0 }).text
    }

    static func provider(_ text: String, link: Bool = false, name: String? = nil) -> NSItemProvider? {
        guard !text.isEmpty, text.utf8.count <= ClipboardStore.maximumRepresentationBytes else { return nil }
        let provider: NSItemProvider
        if link, let url = URL(string: text), url.scheme != nil {
            provider = NSItemProvider(object: url as NSURL)
            let bytes = Data(text.utf8)
            provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .all) {
                completion in
                completion(bytes, nil)
                return nil
            }
        } else {
            provider = NSItemProvider(object: text as NSString)
        }
        provider.suggestedName = name
        return provider
    }

    static func visible(_ view: UIView) -> Bool {
        guard view.window != nil else { return false }
        var current: UIView? = view
        while let ancestor = current {
            guard !ancestor.isHidden, ancestor.alpha > 0.01 else { return false }
            current = ancestor.superview
        }
        return true
    }

    static func adding(_ candidates: [UIDragItem], to session: UIDragSession) -> [UIDragItem] {
        adding(candidates, existing: session.items)
    }

    static func adding(_ candidates: [UIDragItem], existing: [UIDragItem]) -> [UIDragItem] {
        var remaining = ClipboardStore.maximumRepresentationBytes
        var selected: Set<String> = []
        for item in existing {
            guard let selection = item.localObject as? Selection, selection.byteCount >= 0,
                selection.byteCount <= remaining
            else { return [] }
            remaining -= selection.byteCount
            selected.insert(selection.id)
        }
        return candidates.filter { item in
            guard let selection = item.localObject as? Selection, !selected.contains(selection.id),
                selection.byteCount >= 0, selection.byteCount <= remaining
            else { return false }
            remaining -= selection.byteCount
            selected.insert(selection.id)
            return true
        }
    }
}
