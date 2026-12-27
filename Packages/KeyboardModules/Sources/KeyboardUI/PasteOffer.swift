import KeyboardCore
import UIKit

final class PasteOffer: UIControl, UIDragInteractionDelegate {
    var onDrag: () -> [UIDragItem] = { [] }
    private lazy var drag = UIDragInteraction(delegate: self)
    #if DEBUG && targetEnvironment(simulator)
        private var dragRequests = 0
    #endif
    private let image = UIImageView()
    private let title = UILabel()
    private let subtitle = UILabel()
    private let pill = UIView()
    private var theme = KeyboardTheme.lightCurrent
    private var imageOnly = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "iikb.paste"
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        pill.isUserInteractionEnabled = false
        pill.isHidden = true
        title.font = .systemFont(ofSize: 17)
        title.textAlignment = .center
        title.lineBreakMode = .byTruncatingTail
        subtitle.font = .systemFont(ofSize: 13)
        subtitle.textAlignment = .center
        subtitle.adjustsFontSizeToFitWidth = true
        subtitle.minimumScaleFactor = 0.7
        subtitle.text = KeyboardL10n.text("Paste")
        image.contentMode = .scaleAspectFit
        image.clipsToBounds = true
        image.layer.cornerRadius = 4
        image.isUserInteractionEnabled = false
        [pill, image, title, subtitle].forEach(addSubview)
        drag.isEnabled = false
        addInteraction(drag)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { pill.isHidden = !isHighlighted }
    }

    func configure(_ copied: Copied, theme: KeyboardTheme, thumbnail: UIImage? = nil) {
        self.theme = theme
        let words = copied.text?.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let text = words?.isEmpty == true ? nil : words
        // Its words are on their way, so the offer says only "Paste" until they come, not a name for their kind.
        let awaitsWords = copied.kind == .formattedText && copied.hasTextFallback && text == nil
        let rich = copied.kind.requiresSystemPaste
        let kind: (name: String?, symbol: String?)
        switch copied.kind {
        case .text: kind = (nil, nil)
        case .link: kind = ("Link", "link")
        case .formattedText: kind = (awaitsWords ? nil : "Formatted Text", "doc.richtext")
        case .image: kind = ("Image", "photo")
        case .file: kind = ("File", "doc")
        case .other: kind = ("Clipboard Content", "list.clipboard")
        }
        title.text = text ?? kind.name.map(KeyboardL10n.text)
        imageOnly = copied.kind == .image
        title.isHidden = imageOnly || title.text == nil
        subtitle.isHidden = imageOnly
        image.image = imageOnly ? thumbnail : kind.symbol.flatMap { UIImage(systemName: $0) }
        image.tintColor = theme.label.ui
        image.isHidden = image.image == nil
        image.accessibilityIdentifier = thumbnail != nil && copied.kind == .image ? "niv.paste.thumbnail" : nil
        // Formatted text goes in as text with a tap and as it was copied with a drag, and the offer says both.
        let tapsAsText = copied.kind == .formattedText && copied.hasTextFallback
        let action: String =
            switch (awaitsWords, tapsAsText, rich) {
            case (true, _, _), (_, _, false): "Paste"
            case (_, true, _): "Paste as Text · Drag Keeps Formatting"
            default: "Drag or Paste in App"
            }
        subtitle.text = KeyboardL10n.text(action)
        subtitle.font = .systemFont(ofSize: title.isHidden ? 17 : 13)
        title.textColor = theme.label.ui
        subtitle.textColor = title.isHidden ? theme.label.ui : theme.candidate.ui
        pill.backgroundColor = theme.candidatePill.ui
        let draggable = rich && (!imageOnly || thumbnail != nil)
        if drag.isEnabled != draggable { drag.isEnabled = draggable }
        accessibilityLabel =
            imageOnly
            ? KeyboardL10n.text("Image")
            : [subtitle.text, title.text.map { String($0.prefix(100)) }].compactMap { $0 }.joined(separator: " ")
        accessibilityHint =
            tapsAsText
            ? KeyboardL10n.text("Tap to insert plain text. Use the app’s Paste menu to keep formatting.")
            : rich ? KeyboardL10n.text("Drag to a supported app or use its Paste menu.") : nil
        setNeedsLayout()
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        let items = onDrag()
        #if DEBUG && targetEnvironment(simulator)
            dragRequests += 1
            accessibilityValue = "drag:\(dragRequests):items=\(items.count)"
        #endif
        return items
    }

    #if DEBUG && targetEnvironment(simulator)
        func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: UIDragSession) {
            accessibilityValue = "drag:\(dragRequests):began"
        }

        func dragInteraction(
            _ interaction: UIDragInteraction, session: UIDragSession, didEndWith operation: UIDropOperation
        ) {
            accessibilityValue = "drag:\(dragRequests):ended=\(operation.rawValue)"
        }
    #endif

    func dragInteraction(
        _ interaction: UIDragInteraction, previewForLifting item: UIDragItem,
        session: UIDragSession
    ) -> UITargetedDragPreview? {
        guard imageOnly, image.window != nil, !image.isHidden else { return nil }
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        return UITargetedDragPreview(view: image, parameters: parameters)
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: UIDragSession) -> Bool {
        false
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = traitCollection.displayScale
        pill.frame = bounds.insetBy(dx: 8 / 3, dy: 2)
        pill.layer.cornerRadius = pill.bounds.height / 2
        if imageOnly {
            let side = max(0, min(bounds.width, bounds.height - 4))
            image.frame = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
            title.frame = .zero
            subtitle.frame = .zero
            return
        }
        var inset = bounds.insetBy(dx: 12, dy: 0)
        if !image.isHidden {
            let side = min(30, max(0, inset.height - 6))
            let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
            let x = rtl ? inset.maxX - side : inset.minX
            image.frame = CGRect(x: x, y: inset.midY - side / 2, width: side, height: side)
            if !rtl { inset.origin.x += side + 6 }
            inset.size.width = max(0, inset.width - side - 6)
        } else {
            image.frame = .zero
        }
        guard !title.isHidden, let top = title.font, let bottom = subtitle.font else {
            subtitle.frame = inset
            return
        }
        let height = top.lineHeight + bottom.lineHeight
        let y = ((bounds.height - height) / 2).rounded(scale: scale)
        title.frame = CGRect(x: inset.minX, y: y, width: inset.width, height: top.lineHeight)
        subtitle.frame = CGRect(x: inset.minX, y: title.frame.maxY, width: inset.width, height: bottom.lineHeight)
    }
}
