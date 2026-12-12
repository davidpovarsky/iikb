import ImageIO
import KeyboardCore
import KeyboardStore
import KeyboardUI
import UIKit

/// The GIF panel's results (docs/design.md, "GIF"): KLIPY's GIFs in two rows that scroll sideways (one in the compact
/// layout), each at its own aspect ratio. A tap puts the GIF on the clipboard to paste, a hold lifts it to drag into the
/// app's field; the clock shows the ones you sent.
final class GifPanel: UIView, PanelContent, UIScrollViewDelegate {
    var fullAccess: () -> Bool = { false }
    var canDragContent: () -> Bool = { false }
    /// A GIF went on the clipboard, at this change count.
    var onCopied: (Int) -> Void = { _ in }
    var onTurnOn: () -> Void = {}
    /// The search row's notice changed.
    var changed: () -> Void = {}
    /// Empties the search, as the clock does, so recents never sit under words they don't match.
    var clearSearch: () -> Void = {}
    var field: PanelField {
        .search(.init("Search KLIPY", glyph: Self.fieldGlyph, accessories: [clock], notice: notice))
    }
    private static let fieldGlyph = Panel.gifGlyph(18.4 / 0.88)
    private(set) var notice: String?

    private let klipy: Klipy
    private var search = GifSearch()
    private var recents = GifRecents()
    var app: () -> String? = { nil }
    private var showsRecents = false
    private var query: String?
    private var shown: GifSearch.Results?
    /// The GIF last tapped, whose download is the one that reaches the clipboard.
    private var copying: Gif?
    private var theme = KeyboardTheme.lightCurrent
    private var rows = 2
    private let scroll = ButtonScrollView()
    private var tiles: [GifTile] = []
    private let message = PanelNotice()
    private let clock = UIButton(type: .custom)

    init(klipy: Klipy) {
        self.klipy = klipy
        super.init(frame: .zero)
        scroll.alwaysBounceHorizontal = true
        scroll.delegate = self
        scroll.accessibilityIdentifier = "iikb.gifs"
        message.accessibilityIdentifier = "iikb.gifs.message"
        message.onTurnOn = { [unowned self] in onTurnOn() }
        clock.accessibilityIdentifier = "iikb.gifs.recents"
        clock.accessibilityLabel = KeyboardL10n.text("Recent GIFs")
        clock.setImage(
            UIImage(
                systemName: "clock", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)),
            for: .normal)
        clock.addAction(
            UIAction { [unowned self] _ in
                showsRecents.toggle()
                query = nil
                notice = nil
                showsRecents ? clearSearch() : changed()
            }, for: .touchUpInside)
        [scroll, message].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    func reset() {
        recents = Self.recentsFile.read().value ?? GifRecents()
        showsRecents = false
        query = nil
        notice = nil
    }

    func show(query: String, theme: KeyboardTheme, metrics: KeyboardMetrics) {
        let rows = metrics.toolbar.isCompact ? 1 : 2
        clock.tintColor = showsRecents ? theme.prominent.ui : theme.candidate.ui
        if theme != self.theme || rows != self.rows {
            self.theme = theme
            self.rows = rows
            tiles.forEach { $0.backgroundColor = theme.shelfCard }
            refresh()
            setNeedsLayout()
        }
        guard query != self.query else { return }
        if self.query != nil, !query.isEmpty { showsRecents = false }
        self.query = query
        notice = nil
        if fullAccess(),
            let request = search.want(showsRecents ? .recents(recents.slugs(in: app())) : GifSearch.feed(for: query))
        {
            fetch(request)
        }
        refresh()
    }

    private func fetch(_ feed: GifSearch.Feed, page: Int = 1) {
        Task { [weak self, klipy] in
            let answer = await klipy.gifs(feed, page: page)
            guard let self else { return }
            if let next = search.received(answer?.gifs, for: feed, page: page, hasNext: answer?.hasNext == true) {
                fetch(next)
            }
            refresh()
        }
    }

    /// Lays the results out again only when they changed, so GIFs never move under a finger.
    private func refresh() {
        let results: GifSearch.Results = fullAccess() ? search.results : .failed
        let text: String? =
            switch results {
            case _ where !fullAccess(): "GIF search needs Full Access."
            case .failed: "Couldn't reach KLIPY."
            case .gifs([]) where showsRecents: "GIFs you send show up here."
            case .gifs([]): "No GIFs for “\(GifSearch.feed(for: query ?? "").words)”"
            default: nil
            }
        message.show(text, turnOn: !fullAccess(), oneRow: rows == 1, theme: theme)
        guard results != shown else { return }
        let had = if case .gifs(let gifs)? = shown { gifs } else { [Gif]() }
        shown = results
        let gifs = if case .gifs(let gifs) = results { gifs } else { [Gif]() }
        let more = !had.isEmpty && gifs.starts(with: had)
        if !more {
            tiles.forEach { $0.removeFromSuperview() }
            tiles = []
            scroll.contentOffset = .zero
        }
        tiles += gifs.dropFirst(tiles.count).map { gif in
            let tile = GifTile(gif: gif, fill: theme.shelfCard)
            tile.addAction(UIAction { [unowned self, unowned tile] _ in copy(tile) }, for: .touchUpInside)
            tile.copy = { [unowned self, unowned tile] in copy(tile) }
            tile.dropped = { [weak self] in self?.sent(gif) }
            tile.canDragContent = { [weak self] in self?.canDragContent() == true && self?.fullAccess() == true }
            scroll.addSubview(tile)
            return tile
        }
        setNeedsLayout()
    }

    private func copy(_ tile: GifTile) {
        let gif = tile.gif
        copying = gif
        tile.alpha = 0.5
        Task { [weak self] in
            let data = await GifClipboard.download(gif)
            tile.alpha = 1
            guard let self, copying == gif else { return }
            copying = nil
            if let data {
                onCopied(GifClipboard.put(data))
                sent(gif)
            }
            notice = data == nil ? "Couldn't copy that GIF." : "Copied. Paste it, or hold a GIF to drag it in."
            changed()
        }
    }

    private func sent(_ gif: Gif) {
        recents.use(Klipy.base(gif.id), app: app())
        Self.recentsFile.save(recents)
        klipy.shared(gif, search: query ?? "")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        message.frame = bounds.insetBy(dx: 16, dy: 0)
        let gap = 6.0
        let height = ((bounds.height - gap * Double(rows - 1)) / Double(rows)).rounded(.down)
        var ends = Array(repeating: 0.0, count: rows)
        for tile in tiles {
            let row = ends.indices.min { ends[$0] < ends[$1] }!
            let ratio = Double(tile.gif.preview.width) / Double(max(tile.gif.preview.height, 1))
            let width = (height * min(max(ratio, 0.5), 2.5)).rounded()
            tile.frame = CGRect(x: ends[row], y: Double(row) * (height + gap), width: width, height: height)
            tile.layer.cornerRadius = rows == 1 ? MenuView.cardRadius : 8
            ends[row] += width + gap
        }
        scroll.contentSize = CGSize(width: max((ends.max() ?? gap) - gap, 0), height: bounds.height)
        animateVisible()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        animateVisible()
        let left = scroll.contentSize.width - scroll.bounds.maxX
        if fullAccess(), !tiles.isEmpty, left < scroll.bounds.width, let more = search.more() {
            fetch(more.feed, page: more.page)
        }
    }

    /// Only the tiles on screen load and animate; the rest drop their frames, since a keyboard's memory is small.
    private func animateVisible() {
        let visible = scroll.bounds.insetBy(dx: -40, dy: 0)
        for tile in tiles { tile.isOnScreen = window != nil && visible.intersects(tile.frame) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        animateVisible()
    }

    private static let recentsFile = StoredFile<GifRecents>(
        URL.applicationSupportDirectory.appending(path: "gif-recents.json"))
}

extension GifSearch.Feed {
    fileprivate var words: String {
        if case .search(let words) = self { return words }
        return ""
    }
}

/// One GIF: the key fill while it loads, then its frames, played by ImageIO one at a time while it's on screen. Held, it
/// plays bigger (UIKit's context menu preview, with no menu so the keyboard's short height goes to the GIF), and a tap on
/// it copies it; moved, it lifts out of the keyboard as the GIF's file, which the app takes in where it's dropped.
private final class GifTile: UIControl, UIDragInteractionDelegate {
    let gif: Gif
    var canDragContent: () -> Bool = { false }
    var dropped: () -> Void = {}
    var copy: () -> Void = {}
    /// UIControl keeps its own context menu's commit to itself, so the preview's tap comes through a delegate of its own.
    private let peek = Peek()
    var isOnScreen = false { didSet { if isOnScreen != oldValue { isOnScreen ? play() : stop() } } }
    private let image = UIImageView()
    private var data: Data?
    private var download: Task<Void, Never>?
    private var playing: PlayToken?

    init(gif: Gif, fill: UIColor) {
        self.gif = gif
        super.init(frame: .zero)
        backgroundColor = fill
        layer.cornerCurve = .continuous
        clipsToBounds = true
        image.contentMode = .scaleAspectFill
        image.isUserInteractionEnabled = false
        addSubview(image)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = gif.title.isEmpty ? "GIF" : gif.title
        accessibilityIdentifier = "iikb.gif.\(gif.id)"
        let drag = UIDragInteraction(delegate: self)
        drag.isEnabled = true
        addInteraction(drag)
        peek.preview = { [unowned self] in ClipPreview(image: image.image, gif: data) }
        peek.picked = { [unowned self] in copy() }
        addInteraction(UIContextMenuInteraction(delegate: peek))
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard canDragContent(), let url = URL(string: gif.full.url),
            let provider = ChatDragPayload.file(
                ChatFile(name: url.lastPathComponent, url: url, type: "image/gif"), request: URLRequest(url: url),
                allowed: { [weak self] in self?.canDragContent() == true })
        else { return [] }
        return [UIDragItem(itemProvider: provider)]
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: UIDragSession) -> Bool {
        false
    }

    func dragInteraction(
        _ interaction: UIDragInteraction, session: UIDragSession, didEndWith operation: UIDropOperation
    ) {
        if operation == .copy { dropped() }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        image.frame = bounds
    }

    override var isHighlighted: Bool {
        didSet { image.alpha = isHighlighted ? 0.6 : 1 }
    }

    override func removeFromSuperview() {
        super.removeFromSuperview()
        isOnScreen = false
        download?.cancel()
    }

    private func play() {
        guard let data else { return load() }
        let token = PlayToken()
        playing = token
        CGAnimateImageDataWithBlock(data as CFData, nil) { [weak self] _, frame, stop in
            let playing = MainActor.assumeIsolated {
                guard let self, !token.stopped else { return false }
                self.image.image = UIImage(cgImage: frame)
                return true
            }
            if !playing { stop.pointee = true }
        }
    }

    private func stop() {
        playing?.stopped = true
        playing = nil
        image.image = nil
    }

    private func load() {
        guard download == nil, let url = URL(string: gif.preview.url) else { return }
        download = Task { [weak self] in
            let loaded = try? await URLSession.shared.data(from: url)
            guard let self else { return }
            download = nil
            guard let (data, response) = loaded, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            self.data = data
            if isOnScreen { play() }
        }
    }
}

/// A context menu that's only a preview, the tap on it its action.
private final class Peek: NSObject, UIContextMenuInteractionDelegate {
    var preview: () -> UIViewController? = { nil }
    var picked: () -> Void = {}

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: preview)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: any UIContextMenuInteractionCommitAnimating
    ) {
        animator.addCompletion { [picked] in picked() }
    }
}

private final class PlayToken {
    var stopped = false
}
