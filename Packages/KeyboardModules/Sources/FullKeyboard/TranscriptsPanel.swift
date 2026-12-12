import KeyboardCore
import KeyboardStore
import KeyboardUI
import UIKit

/// What you dictated (docs/design.md, "Transcripts"), from the app's copy (`TranscriptFeed`), newest first, in the
/// clipboard's rows: its text, and its words and age at the right. A tap types it; holding one shows all of it, with
/// Paste and Copy (UIKit's context menu). The copy is read as the panel opens,
/// off the main thread.
final class TranscriptsPanel: UIView, PanelContent, UICollectionViewDataSource, UICollectionViewDelegate {
    var fullAccess: () -> Bool = { false }
    var canDragContent: () -> Bool = { false }
    var onPaste: (String) -> Void = { _ in }
    var onTurnOn: () -> Void = {}
    var field: PanelField { .search(.init("Search transcripts", glyph: UIImage(systemName: "text.bubble"))) }

    private struct Shown: Equatable {
        var query: String
        var compact: Bool
        var theme: KeyboardTheme
    }

    private var all: [TranscriptFeed.Entry]?
    private var entries: [TranscriptFeed.Entry] = []
    private var shown: Shown?
    private var opened = 0
    private let layout = UICollectionViewFlowLayout()
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let message = PanelNotice()

    override init(frame: CGRect) {
        super.init(frame: frame)
        list.backgroundColor = .clear
        list.showsVerticalScrollIndicator = false
        list.showsHorizontalScrollIndicator = false
        list.delaysContentTouches = false
        list.dataSource = self
        list.delegate = self
        list.dragDelegate = self
        list.dragInteractionEnabled = true
        list.accessibilityIdentifier = "iikb.transcripts"
        [list.topEdgeEffect, list.bottomEdgeEffect, list.leftEdgeEffect, list.rightEdgeEffect].forEach {
            $0.isHidden = true
        }
        list.register(ClipRow.self, forCellWithReuseIdentifier: "transcript")
        message.accessibilityIdentifier = "iikb.transcripts.message"
        message.onTurnOn = { [unowned self] in onTurnOn() }
        list.addSubview(message)
        addSubview(list)
    }

    required init?(coder: NSCoder) { fatalError() }

    func reset() {
        opened += 1
        all = nil
        shown = nil
        guard fullAccess() else { return }
        let request = opened
        Task {
            let read = await Task.detached(priority: .userInitiated) { TranscriptFeed.read() }.value
            guard request == opened else { return }
            all = read
            refresh()
        }
    }

    func show(query: String, theme: KeyboardTheme, metrics: KeyboardMetrics) {
        let next = Shown(query: query, compact: metrics.toolbar.isCompact, theme: theme)
        guard next != shown else { return }
        let moved = query != shown?.query
        shown = next
        refresh()
        if moved { list.contentOffset = .zero }
    }

    private func refresh() {
        guard let shown else { return }
        let query = shown.query.lowercased()
        entries = (all ?? []).filter { query.isEmpty || $0.text.lowercased().contains(query) }
        let missing: String? = fullAccess() ? nil : "Transcripts need Full Access."
        let empty: String? =
            all == nil || !entries.isEmpty
            ? nil : query.isEmpty ? "What you dictate shows up here." : "No transcript with “\(shown.query)”"
        message.show(missing ?? empty, turnOn: missing != nil, oneRow: shown.compact, theme: shown.theme)
        layout.scrollDirection = shown.compact ? .horizontal : .vertical
        list.reloadData()
        setNeedsLayout()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        entries.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell
    {
        let row = collectionView.dequeueReusableCell(withReuseIdentifier: "transcript", for: indexPath) as! ClipRow
        let entry = entries[indexPath.item]
        let detail =
            ClipboardHistory.length(of: entry.text, in: .words) + " · "
            + ClipboardHistory.age(of: entry.date, now: Date.now.timeIntervalSince1970)
        row.show(
            text: entry.text, detail: detail, pinned: false, compact: shown?.compact == true,
            theme: shown?.theme ?? .lightCurrent)
        row.accessibilityIdentifier = "iikb.transcript.\(indexPath.item)"
        return row
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let text = indexPaths.first.map({ entries[$0.item].text }) else { return nil }
        let room = collectionView.window?.bounds.height ?? .infinity
        return UIContextMenuConfiguration(identifier: nil) {
            ClipPreview(text: text).fitting(room)
        } actionProvider: { [unowned self] _ in
            UIMenu(
                preferredElementSize: .medium,
                children: [
                    UIAction(title: KeyboardL10n.text("Paste"), image: UIImage(systemName: "doc.on.clipboard")) { _ in
                        self.onPaste(text)
                    },
                    UIAction(title: KeyboardL10n.text("Copy"), image: UIImage(systemName: "square.on.square")) { _ in
                        UIPasteboard.general.string = text
                    },
                ])
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        onPaste(entries[indexPath.item].text)
    }

    func dragItems(at indexPath: IndexPath) -> [UIDragItem] {
        guard fullAccess(), canDragContent(), PanelTextDrag.visible(self), entries.indices.contains(indexPath.item)
        else { return [] }
        let entry = entries[indexPath.item]
        guard let provider = PanelTextDrag.provider(entry.text) else { return [] }
        let item = UIDragItem(itemProvider: provider)
        item.localObject = PanelTextDrag.Selection(id: "transcripts:\(entry.id)", byteCount: entry.text.utf8.count)
        return [item]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        list.frame = bounds
        let compact = shown?.compact == true
        let gap = 6.0
        message.frame = bounds
        layout.sectionInset = .zero
        layout.minimumLineSpacing = compact ? gap : 2
        layout.minimumInteritemSpacing = 0
        let size =
            compact
            ? CGSize(width: ((bounds.width - 2 * gap) / 3).rounded(.down), height: bounds.height)
            : CGSize(width: bounds.width, height: 44)
        if layout.itemSize != size { layout.itemSize = size }
        layout.invalidateLayout()
    }
}

extension TranscriptsPanel: UICollectionViewDragDelegate {
    func collectionView(
        _ collectionView: UICollectionView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath
    ) -> [UIDragItem] {
        dragItems(at: indexPath)
    }

    func collectionView(
        _ collectionView: UICollectionView, itemsForAddingTo session: UIDragSession, at indexPath: IndexPath,
        point: CGPoint
    ) -> [UIDragItem] {
        PanelTextDrag.adding(dragItems(at: indexPath), to: session)
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionAllowsMoveOperation session: UIDragSession)
        -> Bool
    {
        false
    }
}
