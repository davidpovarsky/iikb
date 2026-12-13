#if STAGE
    import FullKeyboard
    import KeyboardCore
    import UIKit

    /// The stage's screen: a field holding what the keyboard typed, and the keyboard docked under it on iOS's glass, with
    /// the globe and the dictation mic iOS draws under a keyboard that isn't its own.
    final class StageViewController: UIViewController {
        private let stage: Stage
        private let field = StageField()
        private lazy var keyboard = StageKeyboard(field: field)
        private let card = UIView()
        private let text = UILabel()
        private let glass = UIVisualEffectView(effect: UIGlassEffect())
        private let ready = UIView()
        private var updates: CADisplayLink?
        private var played = false
        private var waiting: String?
        private lazy var bottom = keyboard.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)

        init(_ stage: Stage) {
            self.stage = stage
            super.init(nibName: nil, bundle: nil)
            field.text = (stage.text, "")
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .systemGroupedBackground
            card.backgroundColor = .secondarySystemGroupedBackground
            card.layer.cornerRadius = 26
            card.layer.cornerCurve = .continuous
            text.numberOfLines = 0
            glass.layer.cornerRadius = 34
            glass.layer.cornerCurve = .continuous
            glass.clipsToBounds = true
            ready.isAccessibilityElement = true
            ready.accessibilityIdentifier = "iikb.stage.ready"
            ready.accessibilityLabel = "Stage ready"
            ready.alpha = 0.01
            ready.isHidden = true
            for name in ["globe", "mic"] {
                let glyph = UIImageView(image: UIImage(systemName: name))
                glyph.preferredSymbolConfiguration = .init(pointSize: 25, weight: .light)
                glyph.tintColor = .label
                glyph.tag = name == "globe" ? 1 : 2
                glass.contentView.addSubview(glyph)
            }
            [card, glass, ready].forEach(view.addSubview)
            card.addSubview(text)
            addChild(keyboard)
            keyboard.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(keyboard.view)
            NSLayoutConstraint.activate([
                keyboard.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                keyboard.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                bottom,
            ])
            keyboard.didMove(toParent: self)
            field.changed = { [weak self] in self?.showText() }
            showText()
        }

        /// What iOS keeps under a keyboard, as FullKeyboardViewController measured it: the Duo's strip over its home
        /// indicator, the globe and mic of the other Face ID iPhones.
        private var beneath: CGFloat {
            let screen = view.window?.windowScene?.screen.bounds.size ?? view.bounds.size
            guard traitCollection.userInterfaceIdiom == .phone else { return 0 }
            return Duo.isDuo(short: min(screen.width, screen.height)) ? 44 : 91
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let safe = view.safeAreaInsets
            card.frame = CGRect(x: 16, y: safe.top + 16, width: view.bounds.width - 32, height: 170)
            text.frame = card.bounds.insetBy(dx: 18, dy: 18)
            text.sizeToFit()
            text.frame.size.width = card.bounds.width - 36
            let top = keyboard.view.frame.minY
            glass.frame = CGRect(x: 0, y: top, width: view.bounds.width, height: view.bounds.height - top)
            for glyph in glass.contentView.subviews {
                glyph.sizeToFit()
                let x = glyph.tag == 1 ? 42 : glass.bounds.width - 42
                glyph.center = CGPoint(x: x, y: glass.bounds.height - 42)
                glyph.isHidden = beneath < 91
            }
            ready.frame = CGRect(x: 0, y: safe.top, width: 1, height: 1)
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            bottom.constant = -beneath
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard ready.isHidden, updates == nil else { return }
            waitFor("first frame")
            let link = CADisplayLink(target: self, selector: #selector(afterFrame))
            updates = link
            link.add(to: .main, forMode: .common)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            updates?.invalidate()
            updates = nil
        }

        @objc private func afterFrame(_ link: CADisplayLink) {
            view.layoutIfNeeded()
            if let pending = keyboard.stageWaitingFor { return waitFor(pending) }
            if field.telling { return waitFor("field change") }
            if !played {
                guard !stage.chats || StageChats.shared.listening else { return waitFor("chat service") }
                played = true
                waitFor("scene layout")
                for step in stage.steps { keyboard.stage(step) }
                return
            }
            guard !stage.chats || keyboard.stageReady(.chats) else { return waitFor("chat contents") }
            if waiting != nil {
                waiting = nil
                return
            }
            link.invalidate()
            updates = nil
            ready.isHidden = false
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
            writeOutline()
        }

        private func waitFor(_ reason: String) {
            guard waiting != reason else { return }
            waiting = reason
            let status = URL.temporaryDirectory.appending(path: "stage-waiting")
            try? Data(reason.utf8).write(to: status, options: .atomic)  // file: stage diagnostic
        }

        /// What scripts/screens.py places in a shot (`<screen>.json`): each field and each element with an identifier
        /// or a label, its frame in points and whether it's a field or holds one, the window first. Written as the scene
        /// is ready, so its file tells scripts/stage when to shoot.
        private func writeOutline() {
            guard let window = view.window else { return }
            var elements: [[String: Any]] = []
            func add(_ id: String?, _ label: String?, input: Bool, _ frame: CGRect) {
                let box = [frame.minX, frame.minY, frame.width, frame.height].map { ($0 * 2).rounded() / 2 }
                elements.append(["id": id ?? "", "label": label ?? "", "input": input, "frame": box])
            }
            func walk(_ view: UIView) {
                guard !view.isHidden, view.alpha > 0.01 || view === ready else { return }
                let id = view.accessibilityIdentifier ?? ""
                let isField = { (view: UIView) in view is UITextField || view is UITextView }
                let input = isField(view) || view.subviews.contains(where: isField)
                if input || !id.isEmpty || (view.isAccessibilityElement && !(view.accessibilityLabel ?? "").isEmpty) {
                    add(id, view.accessibilityLabel, input: input, view.convert(view.bounds, to: window))
                }
                for case let element as UIAccessibilityElement in view.accessibilityElements ?? [] {
                    add(
                        element.accessibilityIdentifier, element.accessibilityLabel, input: false,
                        element.accessibilityFrame)
                }
                view.subviews.forEach(walk)
            }
            add("", "", input: false, window.bounds)
            walk(window)
            guard let data = try? JSONSerialization.data(withJSONObject: elements) else { return }
            // file: the scene's outline, which scripts/stage waits for
            try? data.write(to: URL.temporaryDirectory.appending(path: "stage.json"), options: .atomic)
        }

        private func showText() {
            let font = UIFont.systemFont(ofSize: 21)
            let shown = NSMutableAttributedString(
                string: field.text.before, attributes: [.font: font, .foregroundColor: UIColor.label])
            shown.append(
                NSAttributedString(
                    string: "|",
                    attributes: [
                        .font: UIFont.systemFont(ofSize: 23, weight: .light), .foregroundColor: UIColor.tintColor,
                    ]))
            shown.append(
                NSAttributedString(
                    string: field.text.after, attributes: [.font: font, .foregroundColor: UIColor.label]))
            text.attributedText = shown
            view.setNeedsLayout()
        }
    }

    /// iikb's keyboard as its extension runs it, but in the app: Full Access on, the field the stage's, and no globe,
    /// as on a Face ID iPhone.
    final class StageKeyboard: FullKeyboardViewController {
        private let field: StageField

        init(field: StageField) {
            self.field = field
            super.init(nibName: nil, bundle: nil)
            field.keyboard = self
        }

        required init?(coder: NSCoder) { fatalError() }

        override var hasFullAccess: Bool { true }
        override var needsInputModeSwitchKey: Bool { false }
        override var textDocumentProxy: any UITextDocumentProxy { field }
    }

    /// The made-up field the stage's keyboard types into: its text before and after the caret, told to the keyboard
    /// as iOS tells it of a field's changes.
    final class StageField: NSObject, UITextDocumentProxy {
        var text = (before: "", after: "")
        var changed: () -> Void = {}
        weak var keyboard: UIInputViewController?
        private(set) var telling = false

        var documentContextBeforeInput: String? { text.before }
        var documentContextAfterInput: String? { text.after }
        var selectedText: String? { nil }
        var documentInputMode: UITextInputMode? { nil }
        let documentIdentifier = UUID()
        var hasText: Bool { !(text.before + text.after).isEmpty }
        var keyboardType: UIKeyboardType = .default
        var returnKeyType: UIReturnKeyType = .default
        var autocapitalizationType: UITextAutocapitalizationType = .sentences
        var autocorrectionType: UITextAutocorrectionType = .default

        func adjustTextPosition(byCharacterOffset offset: Int) {
            let all = text.before + text.after
            let utf16 = Array(all.utf16)
            let at = min(max(text.before.utf16.count + offset, 0), utf16.count)
            text = (
                String(decoding: utf16[..<at], as: UTF16.self), String(decoding: utf16[at...], as: UTF16.self)
            )
            tell()
        }

        func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
        func unmarkText() {}

        func insertText(_ inserted: String) {
            text.before += inserted
            tell()
        }

        func deleteBackward() {
            guard !text.before.isEmpty else { return }
            text.before.removeLast()
            tell()
        }

        /// The field redraws at once, and the keyboard hears of it after the edit, as from iOS.
        private func tell() {
            changed()
            guard !telling else { return }
            telling = true
            Task { @MainActor in
                telling = false
                keyboard?.textDidChange(nil)
            }
        }
    }
#endif
