#if os(iOS)
    import UIKit

    @MainActor
    final class AppOpening: NSObject {
        static let shared = AppOpening()

        enum Timing {
            static let lead: CFTimeInterval = 0.3
            static let hold: CFTimeInterval = 0.25
            static let fade: CFTimeInterval = 0.3
            static let reducedMotion: CFTimeInterval = 0.5
            static let message: CFTimeInterval = 1.6
            static let limit: CFTimeInterval = 6
        }

        private static let shownKey = "appOpening.shown"

        private var art: AppOpeningArt?
        private var window: UIWindow?
        private var opensDirectly = false
        private var used = false
        private var started = false
        private var shownLongEnough = false
        private var busy = false

        func install(_ art: AppOpeningArt) {
            self.art = art
            guard art.plays != .whenAsked, Self.isWanted() else { return }
            if art.plays == .onceAfterInstall, UserDefaults.standard.bool(forKey: Self.shownKey) { return }
            let center = NotificationCenter.default
            center.addObserver(
                self, selector: #selector(sceneWillConnect),
                name: UIScene.willConnectNotification, object: nil)
            center.addObserver(
                self, selector: #selector(sceneWillEnterForeground),
                name: UIScene.willEnterForegroundNotification, object: nil)
            center.addObserver(
                self, selector: #selector(sceneLeft),
                name: UIScene.didEnterBackgroundNotification, object: nil)
            center.addObserver(
                self, selector: #selector(sceneLeft),
                name: UIScene.didDisconnectNotification, object: nil)
        }

        static func isWanted(
            arguments: [String] = ProcessInfo.processInfo.arguments,
            environment: [String: String] = ProcessInfo.processInfo.environment
        ) -> Bool {
            #if targetEnvironment(macCatalyst)
                return false
            #else
                if ["XCTestConfigurationFilePath", "XCODE_RUNNING_FOR_PREVIEWS"].contains(where: {
                    environment[$0] != nil
                }) {
                    return false
                }
                return arguments.count <= 1 || arguments.contains("-AppOpening")
            #endif
        }

        func connect(_ session: UISceneSession, _ options: UIScene.ConnectionOptions) -> UISceneConfiguration {
            sceneConnects(options)
            let configuration = UISceneConfiguration(name: session.configuration.name, sessionRole: session.role)
            if configuration.delegateClass == nil, session.role == .windowApplication {
                configuration.delegateClass = AppOpeningSceneDelegate.self
            }
            return configuration
        }

        func sceneConnects(_ options: UIScene.ConnectionOptions) {
            if !options.urlContexts.isEmpty || !options.userActivities.isEmpty
                || options.notificationResponse != nil || options.shortcutItem != nil
            {
                opensDirectly = true
            }
        }

        func appIsBusy(_ busy: Bool) {
            self.busy = busy
            leaveIfReady()
        }

        func play() {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let art, window == nil, Self.isWanted(),
                let scene = scenes.first(where: { $0.activationState == .foregroundActive })
            else { return }
            used = true
            started = true
            shownLongEnough = false
            open(art, in: scene)
            run(.whole, art, lead: 0)
        }

        @objc private func sceneWillConnect(_ notification: Notification) {
            guard !used, let art, let scene = notification.object as? UIWindowScene,
                scene.session.role == .windowApplication
            else { return }
            used = true
            open(art, in: scene)
        }

        @objc private func sceneWillEnterForeground(_ notification: Notification) {
            guard !started, let art, let window, window.windowScene === notification.object as? UIWindowScene else {
                return
            }
            started = true
            if art.plays == .onceAfterInstall {
                if opensDirectly { return remove() }
                UserDefaults.standard.set(true, forKey: Self.shownKey)
            }
            run(opensDirectly ? .colourOnly : .whole, art, lead: Timing.lead)
        }

        private enum Extent { case whole, colourOnly }

        private func open(_ art: AppOpeningArt, in scene: UIWindowScene) {
            let window = AppOpeningWindow(windowScene: scene)
            window.windowLevel = .normal + 1
            window.rootViewController = AppOpeningController(art) { [weak self] in self?.leave() }
            window.isHidden = false
            self.window = window
        }

        private func run(_ extent: Extent, _ art: AppOpeningArt, lead: CFTimeInterval) {
            guard let window, let view = window.rootViewController?.view as? AppOpeningView else { return }
            window.layoutIfNeeded()
            let still = UIAccessibility.isReduceMotionEnabled
            let start = CACurrentMediaTime() + lead
            view.showMessage(at: start + Timing.message)
            if extent == .whole { view.play(at: start, still: still) }
            CATransaction.flush()
            let shown = extent == .colourOnly ? 0 : lead + (still ? Timing.reducedMotion : art.seconds) + Timing.hold
            // timer: the opening
            DispatchQueue.main.asyncAfter(deadline: .now() + shown) { [weak self] in
                self?.shownLongEnough = true
                self?.leaveIfReady()
            }
            // timer: the opening
            DispatchQueue.main.asyncAfter(deadline: .now() + Timing.limit) { [weak self] in self?.leave() }
        }

        @objc private func sceneLeft(_ notification: Notification) {
            guard let window, window.windowScene === notification.object as? UIWindowScene else { return }
            remove()
        }

        private func leaveIfReady() {
            if shownLongEnough, !busy { leave() }
        }

        private func leave() {
            guard let window else { return }
            window.isUserInteractionEnabled = false
            UIView.animate(withDuration: Timing.fade, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
                window.alpha = 0
            } completion: { [weak self] _ in
                guard self?.window === window else { return }
                self?.remove()
            }
        }

        private func remove() {
            window?.isHidden = true
            window?.windowScene = nil
            window = nil
        }
    }

    final class AppOpeningSceneDelegate: NSObject, UIWindowSceneDelegate {
        func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
            AppOpening.shared.sceneConnects(options)
        }
    }

    private final class AppOpeningWindow: UIWindow {
        override var canBecomeKey: Bool { false }
    }

    private final class AppOpeningController: UIViewController {
        private let art: AppOpeningArt
        private let skip: () -> Void

        init(_ art: AppOpeningArt, skip: @escaping () -> Void) {
            self.art = art
            self.skip = skip
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func loadView() { view = AppOpeningView(art) }

        override var preferredStatusBarStyle: UIStatusBarStyle { art.ink == .white ? .lightContent : .default }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { skip() }
    }

    struct AppOpeningArt {
        enum Plays { case everyLaunch, onceAfterInstall, whenAsked }

        var plays = Plays.everyLaunch
        var name: String
        var typesName = false
        var ink: UIColor = .white
        var launch: UIColor
        var paper: [UIColor]
        var seconds: CFTimeInterval
        var message: String?
        var draw: @MainActor (AppOpeningCanvas) -> Void

        static func text(hebrew: String, other: String) -> String {
            let language = Bundle.main.preferredLocalizations.first ?? "en"
            return language.hasPrefix("he") || language.hasPrefix("iw") ? hebrew : other
        }
    }

    final class AppOpeningView: UIView {
        private let art: AppOpeningArt
        private let paper = CAGradientLayer()
        private let canvas = AppOpeningCanvas()
        private let name = UILabel()
        private let message = UILabel()

        init(_ art: AppOpeningArt) {
            self.art = art
            super.init(frame: .zero)
            backgroundColor = art.launch
            accessibilityElementsHidden = true
            paper.startPoint = .zero
            paper.endPoint = CGPoint(x: 0.6, y: 1)
            paper.colors = art.paper.map { $0.resolvedColor(with: traitCollection).cgColor }
            layer.addSublayer(paper)
            layer.addSublayer(canvas.layer)
            art.draw(canvas)
            name.text = art.name
            message.text = art.message
            message.font = .preferredFont(forTextStyle: .callout)
            for label in [name, message] {
                label.textColor = art.ink
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = true
                label.alpha = 0
                addSubview(label)
            }
            paper.opacity = 0
            canvas.layer.opacity = 0
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            paper.frame = bounds
            paper.colors = art.paper.map { $0.resolvedColor(with: traitCollection).cgColor }
            let side = min(min(bounds.width, bounds.height) * 0.62, 340)
            let centre = CGPoint(x: bounds.midX, y: bounds.midY - side * 0.1)
            canvas.layer.position = centre
            canvas.layer.transform = CATransform3DMakeScale(side / 512, side / 512, 1)
            CATransaction.commit()
            name.font = .systemFont(ofSize: side * 0.16, weight: .bold)
            let width = min(name.intrinsicContentSize.width + 4, bounds.width - 40)
            name.frame = CGRect(
                x: bounds.midX - width / 2, y: centre.y + side * 0.46, width: width, height: side * 0.24)
            message.frame = CGRect(x: 20, y: name.frame.maxY, width: bounds.width - 40, height: 32)
        }

        func showMessage(at time: CFTimeInterval) {
            if art.message != nil { appear(message.layer, at: time, over: 0.3) }
        }

        func play(at start: CFTimeInterval, still: Bool) {
            appear(paper, at: start - 0.1, over: 0.25)
            if still {
                canvas.freeze(at: art.seconds)
                appear(canvas.layer, at: start, over: 0.3)
                appear(name.layer, at: start, over: 0.3)
                return
            }
            appear(canvas.layer, at: start, over: 0)
            canvas.play(at: start, over: art.seconds)
            if art.typesName {
                typeName(at: start + art.seconds * 0.6, over: art.seconds * 0.36)
            } else {
                appear(name.layer, at: start + art.seconds * 0.72, over: art.seconds * 0.28)
            }
        }

        func freeze(at time: Double) {
            paper.opacity = 1
            canvas.layer.opacity = 1
            name.alpha = max(0, min(1, (time / art.seconds - 0.72) / 0.28))
            canvas.freeze(at: time)
        }

        private func typeName(at start: CFTimeInterval, over duration: CFTimeInterval) {
            let text = art.name
            let font = name.font!
            let full = name.bounds
            let rightToLeft = text.unicodeScalars.contains { (0x0590...0x08FF).contains($0.value) }
            let widths = (0...text.count).map { count in
                (String(text.prefix(count)) as NSString).size(withAttributes: [.font: font]).width
                    + (count == 0 ? 0 : 4)
            }
            let mask = CALayer()
            mask.backgroundColor = UIColor.black.cgColor
            mask.anchorPoint = CGPoint(x: rightToLeft ? 1 : 0, y: 0)
            mask.position = CGPoint(x: rightToLeft ? full.maxX : 0, y: 0)
            mask.bounds = full
            name.layer.mask = mask
            let steps = CAKeyframeAnimation(keyPath: "bounds.size.width")
            steps.values = widths.map { min($0, full.width) }
            steps.calculationMode = .discrete
            steps.keyTimes = (0...widths.count).map { NSNumber(value: Double($0) / Double(widths.count)) }
            steps.duration = duration
            steps.beginTime = mask.convertTime(start, from: nil)
            steps.fillMode = .backwards
            mask.add(steps, forKey: "type")
            appear(name.layer, at: start, over: 0)
        }

        private func appear(_ layer: CALayer, at time: CFTimeInterval, over duration: CFTimeInterval) {
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = 0
            animation.toValue = 1
            animation.duration = max(duration, 0.01)
            animation.beginTime = layer.convertTime(time, from: nil)
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            layer.add(animation, forKey: "appear")
        }
    }

    struct AppOpeningPose {
        var x = 0.0, y = 0.0
        var width = 1.0, height = 1.0
        var turn = 0.0
        var opacity = 1.0

        static func at(x: Double = 0, y: Double = 0, scale: Double = 1, turn: Double = 0, opacity: Double = 1) -> Self {
            .init(x: x, y: y, width: scale, height: scale, turn: turn, opacity: opacity)
        }

        fileprivate var transform: CATransform3D {
            var t = CATransform3DMakeTranslation(x, y, 0)
            t = CATransform3DRotate(t, turn * .pi / 180, 0, 0, 1)
            return CATransform3DScale(t, max(width, 0.001), max(height, 0.001), 1)
        }
    }

    @MainActor
    final class AppOpeningCanvas {
        enum Fill {
            case colour(UIColor)
            case gradient([UIColor], from: CGPoint, to: CGPoint)
            case radial([UIColor], centre: CGPoint, radius: CGFloat)
        }

        typealias Motion = @MainActor (Double) -> AppOpeningPose

        let layer = CALayer()
        private var tracks: [(CALayer, String, @MainActor (Double) -> Any)] = []

        init() { layer.bounds = CGRect(x: 0, y: 0, width: 512, height: 512) }

        func fill(
            _ path: CGPath, _ fill: Fill, evenOdd: Bool = false,
            around pivot: CGPoint = .init(x: 256, y: 256), _ motion: Motion? = nil
        ) {
            let shape = Self.shape(path)
            shape.fillRule = evenOdd ? .evenOdd : .nonZero
            shape.fillColor = UIColor.black.cgColor
            add(shape, fill, around: pivot, motion)
        }

        func fill(
            changing path: @escaping @MainActor (Double) -> CGPath, _ fill: Fill,
            around pivot: CGPoint = .init(x: 256, y: 256),
            _ motion: Motion? = nil
        ) {
            let shape = Self.shape(path(0))
            shape.fillColor = UIColor.black.cgColor
            tracks.append((shape, "path", path))
            add(shape, fill, around: pivot, motion)
        }

        func line(
            _ path: CGPath, _ fill: Fill, width: CGFloat, drawn: (@MainActor (Double) -> Double)? = nil,
            around pivot: CGPoint = .init(x: 256, y: 256), moves motion: Motion? = nil
        ) {
            let shape = Self.shape(path)
            shape.fillColor = nil
            shape.strokeColor = UIColor.black.cgColor
            shape.lineWidth = width
            shape.lineCap = .round
            shape.lineJoin = .round
            if let drawn {
                tracks.append((shape, "strokeEnd", drawn))
                tracks.append((shape, "opacity", { drawn($0) > 0 ? 1.0 : 0.0 }))
            }
            add(shape, fill, around: pivot, motion)
        }

        func group(
            around pivot: CGPoint = .init(x: 256, y: 256), clip: (@MainActor (Double) -> CGPath)? = nil,
            _ motion: Motion? = nil, _ pieces: @MainActor (AppOpeningCanvas) -> Void
        ) {
            let inner = AppOpeningCanvas()
            pieces(inner)
            inner.layer.frame = layer.bounds
            tracks += inner.tracks
            let place = place(around: pivot, motion)
            if let clip {
                let mask = Self.shape(clip(0))
                mask.fillColor = UIColor.black.cgColor
                tracks.append((mask, "path", clip))
                inner.layer.mask = mask
            }
            place.addSublayer(inner.layer)
        }

        private func add(_ shape: CAShapeLayer, _ fill: Fill, around pivot: CGPoint, _ motion: Motion?) {
            let place = place(around: pivot, motion)
            let gradient = CAGradientLayer()
            gradient.frame = layer.bounds
            func unit(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / 512, y: p.y / 512) }
            switch fill {
            case .colour(let colour):
                if shape.fillColor != nil {
                    shape.fillColor = colour.cgColor
                } else {
                    shape.strokeColor = colour.cgColor
                }
                place.addSublayer(shape)
                return
            case .gradient(let colours, let from, let to):
                gradient.colors = colours.map(\.cgColor)
                gradient.startPoint = unit(from)
                gradient.endPoint = unit(to)
            case .radial(let colours, let centre, let radius):
                gradient.type = .radial
                gradient.colors = colours.map(\.cgColor)
                gradient.startPoint = unit(centre)
                gradient.endPoint = unit(CGPoint(x: centre.x + radius, y: centre.y + radius))
            }
            gradient.mask = shape
            place.addSublayer(gradient)
        }

        private func place(around pivot: CGPoint, _ motion: Motion?) -> CALayer {
            let place = CALayer()
            place.bounds = layer.bounds
            place.anchorPoint = CGPoint(x: pivot.x / 512, y: pivot.y / 512)
            place.position = pivot
            layer.addSublayer(place)
            if let motion {
                tracks.append((place, "transform", { NSValue(caTransform3D: motion($0).transform) }))
                tracks.append((place, "opacity", { motion($0).opacity }))
            }
            return place
        }

        private static func shape(_ path: CGPath) -> CAShapeLayer {
            let shape = CAShapeLayer()
            shape.frame = CGRect(x: 0, y: 0, width: 512, height: 512)
            shape.contentsScale = 3
            shape.path = path
            return shape
        }

        func freeze(at time: Double) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (layer, key, value) in tracks { layer.setValue(value(time), forKey: key) }
            CATransaction.commit()
        }

        func play(at start: CFTimeInterval, over seconds: Double) {
            freeze(at: seconds)
            let frames = max(2, Int(seconds * 60))
            for (layer, key, value) in tracks {
                let animation = CAKeyframeAnimation(keyPath: key)
                animation.values = (0...frames).map { value(seconds * Double($0) / Double(frames)) }
                animation.duration = seconds
                animation.beginTime = layer.convertTime(start, from: nil)
                animation.fillMode = .backwards
                layer.add(animation, forKey: key)
            }
        }
    }

    func openingPart(_ time: Double, _ from: Double, _ to: Double) -> Double {
        min(1, max(0, (time - from) / (to - from)))
    }

    func openingEase(_ p: Double) -> Double { 1 - pow(1 - p, 3) }

    func openingSpring(_ p: Double) -> Double { p <= 0 ? 0 : p >= 1 ? 1 : 1 - exp(-6 * p) * cos(9 * p) }

    func openingMix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }

    extension CGPath {
        static func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ corner: Double = 0) -> CGPath {
            CGPath(
                roundedRect: CGRect(x: x, y: y, width: width, height: height),
                cornerWidth: min(corner, width / 2, height / 2),
                cornerHeight: min(corner, width / 2, height / 2), transform: nil)
        }

        static func disc(_ x: Double, _ y: Double, _ radius: Double) -> CGPath {
            CGPath(
                ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }

        static func joined(_ paths: CGPath...) -> CGPath {
            let all = CGMutablePath()
            paths.forEach { all.addPath($0) }
            return all
        }

        static func svg(_ data: String) -> CGPath {
            let path = CGMutablePath()
            let scanner = Scanner(string: data)
            scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,\n")
            func number() -> Double { scanner.scanDouble() ?? 0 }
            func point() -> CGPoint {
                let x = number()
                return CGPoint(x: x, y: number())
            }
            var command: Character = "M"
            while !scanner.isAtEnd {
                for next in scanner.scanCharacters(from: CharacterSet(charactersIn: "MLHVQCZ")) ?? "" {
                    if next == "Z" { path.closeSubpath() } else { command = next }
                }
                if scanner.isAtEnd { break }
                switch command {
                case "M":
                    path.move(to: point())
                    command = "L"
                case "L": path.addLine(to: point())
                case "H": path.addLine(to: CGPoint(x: number(), y: path.currentPoint.y))
                case "V": path.addLine(to: CGPoint(x: path.currentPoint.x, y: number()))
                case "Q":
                    let control = point()
                    path.addQuadCurve(to: point(), control: control)
                case "C":
                    let a = point()
                    let b = point()
                    path.addCurve(to: point(), control1: a, control2: b)
                default: return path
                }
            }
            return path
        }
    }

    extension UIColor {
        convenience init(opening hex: UInt32, _ alpha: CGFloat = 1) {
            self.init(
                red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
        }
    }
#endif
