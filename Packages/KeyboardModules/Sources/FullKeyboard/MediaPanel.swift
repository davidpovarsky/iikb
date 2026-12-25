import KeyboardCore
import KeyboardStore
import KeyboardUI
import Photos
import UIKit
import UniformTypeIdentifiers

/// The approved direct media surface occupies the key grid, not a separate screen or a menu.
final class MediaPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout,
    UICollectionViewDragDelegate
{
    var fullAccess: () -> Bool = { false }
    var canDragContent: () -> Bool = { false }
    var onTurnOn: () -> Void = {}
    var onAllowPhotos: () -> Void = {}
    var onImportFiles: () -> Void = {}
    var onCopied: @MainActor (Int, Copied, UIImage?, NSItemProvider) -> Void = { _, _, _, _ in }
    private let shelf: MediaShelf
    private(set) var mode: MediaToolbarMode?
    private var theme = KeyboardTheme.lightCurrent
    private var wasAllowed = false
    private var entries: [MediaShelf.Entry] = []
    private var generation = 0
    private var copyGeneration = 0
    private var loadTask: Task<Void, Never>?
    private var copyTask: Task<Void, Never>?
    private var request: PHImageRequestID?
    private var didLoadFiles = false
    private let notice = PanelNotice()
    private let status = UILabel()
    private let addFiles = UIButton(type: .system)
    private let dragHint = UILabel()
    private let gridLayout = UICollectionViewFlowLayout()
    private lazy var files = UICollectionView(frame: .zero, collectionViewLayout: gridLayout)
    private var photos: PhotoGrid?
    /// Kept here, not in the controller, which leaves what a panel shows to the panel (ArchitectureTests).
    private var photosObserver: Int32?

    init(shelf: MediaShelf = MediaShelf()) {
        self.shelf = shelf
        super.init(frame: .zero)
        isHidden = true
        photosObserver = KeyboardSignal.observePhotos { [weak self] in self?.refreshPhotos() }
        accessibilityIdentifier = "niv.media.panel"
        files.accessibilityIdentifier = "niv.media.files.grid"
        files.backgroundColor = .clear
        files.alwaysBounceVertical = true
        files.dataSource = self
        files.delegate = self
        files.dragDelegate = self
        files.dragInteractionEnabled = false
        files.register(MediaFileCell.self, forCellWithReuseIdentifier: "file")
        gridLayout.minimumInteritemSpacing = 6
        gridLayout.minimumLineSpacing = 6
        addSubview(files)
        notice.onTurnOn = { [weak self] in
            guard let self else { return }
            if self.wasAllowed && self.mode == .files { self.onImportFiles() } else { self.onTurnOn() }
        }
        addSubview(notice)
        addFiles.isHidden = true
        addFiles.accessibilityIdentifier = "niv.media.importFiles"
        addFiles.addAction(UIAction { [weak self] _ in self?.onImportFiles() }, for: .touchUpInside)
        addSubview(addFiles)
        dragHint.font = .systemFont(ofSize: 12, weight: .medium)
        dragHint.text = KeyboardL10n.text("Hold and drag, or tap to copy.")
        dragHint.textAlignment = .natural
        dragHint.adjustsFontSizeToFitWidth = true
        dragHint.minimumScaleFactor = 0.75
        dragHint.isHidden = true
        dragHint.accessibilityIdentifier = "niv.media.dragHint"
        addSubview(dragHint)
        status.font = .systemFont(ofSize: 13, weight: .medium)
        status.textAlignment = .center
        status.adjustsFontSizeToFitWidth = true
        status.minimumScaleFactor = 0.75
        status.layer.cornerRadius = 12
        status.layer.cornerCurve = .continuous
        status.clipsToBounds = true
        status.isUserInteractionEnabled = false
        status.accessibilityIdentifier = "niv.media.status"
        status.isHidden = true
        addSubview(status)
    }

    isolated deinit {
        if let photosObserver { KeyboardSignal.stopObserving(photosObserver) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ next: MediaToolbarMode?, theme: KeyboardTheme) {
        let allowed = next != nil && fullAccess()
        let changed = mode != next || wasAllowed != allowed
        let recolor = self.theme != theme
        guard changed || recolor else { return }
        self.theme = theme
        if changed {
            generation += 1
            cancelCopy()
            loadTask?.cancel()
            loadTask = nil
            entries = []
            didLoadFiles = false
            files.reloadData()
            files.contentOffset = .zero
            photos?.clearLibrary()
            photos?.removeFromSuperview()
            photos = nil
            status.isHidden = true
        }
        mode = next
        wasAllowed = allowed
        isHidden = next == nil
        files.isHidden = true
        notice.isHidden = true
        addFiles.isHidden = true
        dragHint.isHidden = true
        files.dragInteractionEnabled = allowed && next == .files
        dragHint.textColor = theme.candidate.ui
        guard let next else { return }
        guard allowed else {
            notice.show(KeyboardL10n.text("Media needs Full Access."), turnOn: true, oneRow: false, theme: theme)
            return
        }
        if next == .photos {
            if photos == nil {
                let grid = PhotoGrid()
                grid.mediaShelfStyle = true
                grid.accessibilityIdentifier = "niv.media.photos.grid"
                grid.permissionMessage = KeyboardL10n.text("Allow access to your photo library once to browse it here.")
                grid.permissionAction = KeyboardL10n.text("Allow Photos")
                grid.onAllow = { [weak self] in self?.onAllowPhotos() }
                grid.onTap = { [weak self] asset in self?.copyPhoto(asset) }
                grid.canDragContent = { [weak self] in
                    guard let self else { return false }
                    return self.fullAccess() && self.canDragContent() && self.mode == .photos
                }
                grid.onDrag = { [weak self, weak grid] asset in
                    guard let self, let grid, grid.allowsContentDrag
                    else { return [] }
                    self.cancelCopy()
                    return MediaDragPayload.photo(asset, canLoad: { [weak grid] in grid?.allowsContentDrag == true })
                        .map { [UIDragItem(itemProvider: $0)] } ?? []
                }
                grid.onAvailability = { [weak self] available in
                    guard let self, self.mode == .photos else { return }
                    self.dragHint.isHidden = !available
                    self.setNeedsLayout()
                }
                insertSubview(grid, belowSubview: notice)
                photos = grid
            }
            photos?.show(theme: theme)
        } else if didLoadFiles {
            displayFiles()
        } else {
            notice.show(KeyboardL10n.text("Loading files…"), turnOn: false, oneRow: false, theme: theme)
            if loadTask == nil {
                let current = generation
                let shelf = shelf
                loadTask = Task { [weak self] in
                    let loaded = await Task.detached(priority: .userInitiated) { shelf.availableEntries() }.value
                    guard let self, !Task.isCancelled, generation == current, mode == .files, fullAccess() else {
                        return
                    }
                    entries = loaded
                    didLoadFiles = true
                    loadTask = nil
                    displayFiles()
                }
            }
        }
        setNeedsLayout()
    }

    private func refreshPhotos() {
        guard mode == .photos, fullAccess() else { return }
        photos?.show(theme: theme)
    }

    func close() {
        show(nil, theme: theme)
    }

    private func displayFiles() {
        files.isHidden = entries.isEmpty
        notice.show(
            entries.isEmpty ? KeyboardL10n.text("Choose files to show them directly here.") : nil,
            turnOn: entries.isEmpty, action: KeyboardL10n.text("Add Files"), oneRow: false, theme: theme)
        addFiles.isHidden = entries.isEmpty
        dragHint.isHidden = entries.isEmpty
        var config = UIButton.Configuration.plain()
        config.title = KeyboardL10n.text("Add Files")
        config.image = UIImage(systemName: "plus.circle")
        config.imagePadding = 6
        config.baseForegroundColor = theme.label.ui
        addFiles.configuration = config
        files.reloadData()
        setNeedsLayout()
    }

    private func cancelCopy() {
        copyGeneration += 1
        copyTask?.cancel()
        copyTask = nil
        if let request { PHImageManager.default().cancelImageRequest(request) }
        request = nil
    }

    private func announce(_ text: String) {
        status.text = KeyboardL10n.text(text)
        status.textColor = theme.label.ui
        status.backgroundColor = theme.key.ui
        status.isHidden = false
        setNeedsLayout()
        UIAccessibility.post(notification: .announcement, argument: status.text)
    }

    private func copyFile(_ entry: MediaShelf.Entry) {
        guard fullAccess(), mode == .files else { return }
        cancelCopy()
        let current = copyGeneration
        let shelf = shelf
        announce("Copying…")
        copyTask = Task { [weak self] in
            let data = await Task.detached(priority: .userInitiated) { try? shelf.data(entry) }.value
            guard let self, !Task.isCancelled, copyGeneration == current, mode == .files,
                window != nil, !isHidden, fullAccess()
            else { return }
            copyTask = nil
            guard let data else { return announce("Couldn’t copy that file.") }
            write(data, type: entry.type, name: entry.name)
        }
    }

    private func copyPhoto(_ asset: PHAsset) {
        guard fullAccess(), mode == .photos else { return }
        cancelCopy()
        let current = copyGeneration
        announce("Copying…")
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        request = PHImageManager.default().requestImage(
            for: asset, targetSize: CGSize(width: 2048, height: 2048),
            contentMode: .aspectFit, options: options
        ) { [weak self] image, info in
            if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
            Task { @MainActor [weak self] in
                guard let self, copyGeneration == current, mode == .photos,
                    window != nil, !isHidden, fullAccess()
                else { return }
                request = nil
                let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                guard access == .authorized || access == .limited,
                    let data = image?.jpegData(compressionQuality: 0.88), !data.isEmpty
                else { return announce("Couldn’t copy that image.") }
                write(data, type: UTType.jpeg.identifier)
            }
        }
    }

    private func write(_ data: Data, type: String, name: String? = nil) {
        UIPasteboard.general.setItems(
            [[type: data, "org.nspasteboard.TransientType": Data([1])]],
            options: [
                .localOnly: true, .expirationDate: Date.now.addingTimeInterval(600),
            ])
        let change = UIPasteboard.general.changeCount
        let image = UTType(type)?.conforms(to: .image) == true
        let offer = Copied(text: image ? nil : name, kind: image ? .image : .file)
        let thumbnail = image ? ClipboardStore.thumbnail(data: data, side: 96) : nil
        let provider = MediaDragPayload.copied(data, type: type, name: name)
        onCopied(change, offer, thumbnail, provider)
        UIAccessibility.post(
            notification: .announcement,
            argument: KeyboardL10n.text("Copied. Use the app’s Paste menu or ⌘V."))
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { close() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = bounds.insetBy(dx: 8, dy: 6)
        let headerHeight: CGFloat = !addFiles.isHidden ? 34 : (!dragHint.isHidden ? 20 : 0)
        let fileArea = CGRect(
            x: area.minX, y: area.minY + headerHeight,
            width: area.width, height: max(1, area.height - headerHeight))
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let buttonWidth = min(180, area.width * 0.45)
        addFiles.frame = CGRect(
            x: rtl ? area.maxX - buttonWidth : area.minX,
            y: area.minY, width: buttonWidth, height: 32)
        let hintInset = addFiles.isHidden ? 0 : buttonWidth + 8
        dragHint.frame = CGRect(
            x: rtl ? area.minX : area.minX + hintInset,
            y: area.minY, width: max(0, area.width - hintInset), height: headerHeight)
        files.frame = fileArea
        photos?.frame = fileArea
        notice.frame = area
        // Wide iPads show four cards per row; narrow windows show two.
        let columns = max(1, min(4, Int(area.width / 185)))
        let width = max(1, floor((area.width - 6 * CGFloat(columns - 1)) / CGFloat(columns)))
        let height = max(48, floor((fileArea.height - 6) / 2))
        let size = CGSize(width: width, height: height)
        if gridLayout.itemSize != size { gridLayout.itemSize = size }
        let statusWidth = min(area.width, 280)
        status.frame = CGRect(x: area.midX - statusWidth / 2, y: area.maxY - 27, width: statusWidth, height: 27)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        entries.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell
    {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "file", for: indexPath)
        if let cell = cell as? MediaFileCell, entries.indices.contains(indexPath.item) {
            cell.show(entries[indexPath.item], theme: theme)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard !collectionView.hasActiveDrag, entries.indices.contains(indexPath.item) else { return }
        copyFile(entries[indexPath.item])
    }

    func collectionView(
        _ collectionView: UICollectionView, itemsForBeginning session: UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard fullAccess(), canDragContent(), mode == .files, window != nil, !isHidden,
            entries.indices.contains(indexPath.item)
        else { return [] }
        cancelCopy()
        return [UIDragItem(itemProvider: MediaDragPayload.file(entries[indexPath.item], shelf: shelf))]
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionAllowsMoveOperation session: UIDragSession)
        -> Bool
    {
        false
    }
}

private final class MediaFileCell: UICollectionViewCell {
    private let icon = UIImageView()
    private let name = UILabel()
    private let size = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 10
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        icon.contentMode = .scaleAspectFit
        name.font = .systemFont(ofSize: 15, weight: .medium)
        name.lineBreakMode = .byTruncatingMiddle
        size.font = .systemFont(ofSize: 12)
        size.lineBreakMode = .byTruncatingTail
        [icon, name, size].forEach { contentView.addSubview($0) }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ entry: MediaShelf.Entry, theme: KeyboardTheme) {
        contentView.backgroundColor = theme.key.ui
        let ext = (entry.name as NSString).pathExtension.lowercased()
        let type = UTType(entry.type)
        let appearance: (String, UIColor)
        if ext == "pdf" {
            appearance = ("doc.richtext", .systemRed)
        } else if ["doc", "docx", "rtf"].contains(ext) {
            appearance = ("doc.text", .systemBlue)
        } else if ["xls", "xlsx", "csv"].contains(ext) {
            appearance = ("tablecells", .systemGreen)
        } else if type?.conforms(to: .image) == true {
            appearance = ("photo", .systemTeal)
        } else if ["zip", "gz", "tar", "7z"].contains(ext) {
            appearance = ("doc.zipper", .secondaryLabel)
        } else {
            appearance = ("doc", theme.candidate.ui)
        }
        icon.image = UIImage(
            systemName: appearance.0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .regular))
        icon.tintColor = appearance.1
        name.text = entry.name
        name.textColor = theme.label.ui
        size.text = ByteCountFormatter.string(fromByteCount: Int64(entry.bytes), countStyle: .file)
        size.textColor = theme.candidate.ui
        accessibilityIdentifier = "niv.media.file." + entry.id.uuidString
        accessibilityLabel = entry.name
        accessibilityValue = size.text
        accessibilityHint = KeyboardL10n.text("Hold and drag, or tap to copy.")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = contentView.bounds.insetBy(dx: 10, dy: 4)
        let side = min(32, area.height)
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        icon.frame = CGRect(x: rtl ? area.maxX - side : area.minX, y: area.midY - side / 2, width: side, height: side)
        let x = rtl ? area.minX : icon.frame.maxX + 8
        let width = max(0, area.width - side - 8)
        name.textAlignment = rtl ? .right : .left
        size.textAlignment = name.textAlignment
        name.frame = CGRect(x: x, y: area.midY - 19, width: width, height: 20)
        size.frame = CGRect(x: x, y: area.midY + 2, width: width, height: 16)
    }
}

final class MediaShortcutShelf: UIView, PanelResults {
    var onOpen: () -> Void = {}
    private let button = UIButton(type: .system)
    private let panel: Panel

    init(panel: Panel) {
        self.panel = panel
        super.init(frame: .zero)
        button.addAction(UIAction { [weak self] _ in self?.onOpen() }, for: .touchUpInside)
        button.accessibilityIdentifier = "niv.media.shortcut." + panel.rawValue
        addSubview(button)
    }

    required init?(coder: NSCoder) { fatalError() }
    func reset() {}
    func show(query: String, theme: KeyboardTheme, metrics: KeyboardMetrics) {
        var config = UIButton.Configuration.plain()
        config.title = KeyboardL10n.text(panel == .photos ? "Open photos" : "Open files")
        config.image = panel.icon(18)
        config.imagePadding = 8
        config.baseForegroundColor = theme.label.ui
        button.configuration = config
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        button.frame = bounds
    }
}
