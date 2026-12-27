import Testing
import UIKit

@testable import KeyboardCore
@testable import KeyboardUI

/// Touches on the keys as UIKit delivers them, a finger at a time: holds, slides, flicks and swipes, and what each
/// sends. A hold's timer is fired by hand, as its time passing would.
@MainActor
struct KeyboardViewTouchTests {
    private static let phone = Size(width: 402, height: 874)

    @Test func fingerReleasedAcrossLogSegmentsCannotTimeAnotherKey() throws {
        var engine = TypingEngine()
        let clock = SessionLog.Clock { 0 }
        engine.log = SessionLog(clock: clock)
        engine.log?.segmenting(recording: "ניסוי") { _ in }
        let touches = KeyboardView.TouchLog(
            clock: clock, next: { engine.log?.nextStep },
            save: { engine.recordTouch($0, at: $1) })
        let field = LineDocument()
        let finger = Finger(at: .zero)
        let key = Key(.character("ג"))
        touches.begin(finger, key: key, arrival: 0)
        touches.committing(ObjectIdentifier(finger))
        engine.handle(.type(key, Tap(x: 2, y: 3, key: "ג")), in: field)
        engine.log?.budget?.events = 1
        engine.handle(.down(key, tapCount: 1), in: field)
        touches.end(finger, arrival: 1)
        #expect(engine.log?.segment?.number == 1)
        #expect(engine.log?.steps.first?.touch == nil)
    }

    @Test func holdingALetterAndSlidingOntoAnAccentTypesIt() throws {
        let (view, sent) = Self.keyboard()
        let finger = Finger(at: try Self.center(of: .character("e"), in: view))
        view.touchesBegan([finger], with: nil)
        try Self.hold(view)
        finger.move(to: try Self.center(of: "é", in: view.alternates, view: view))
        view.touchesMoved([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        #expect(sent.typed == ["é"])
    }

    @Test func holdingAHintedLetterAndLettingGoTypesItsDigit() throws {
        var settings = KeyboardSettings()
        settings.numberHints = true
        let (view, sent) = Self.keyboard(
            LayoutContext(device: .phone, layer: .letters, screen: Self.phone, settings: settings))
        let finger = Finger(at: try Self.center(of: .character("w"), in: view))
        view.touchesBegan([finger], with: nil)
        try Self.hold(view)
        view.touchesEnded([finger], with: nil)
        #expect(sent.typed == ["2"])
    }

    @Test func aTapThatWandersStaysATap() throws {
        let (view, sent) = Self.keyboard()
        let g = try Self.center(of: .character("g"), in: view)
        let finger = Finger(at: g)
        view.touchesBegan([finger], with: nil)
        finger.move(to: CGPoint(x: g.x + 8, y: g.y + 4), at: 0.02)
        view.touchesMoved([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        #expect(sent.typed == ["g"])
        #expect(sent.swipes.isEmpty)
    }

    @Test func aDragFromKeyToKeyIsASwipe() throws {
        let (view, sent) = Self.keyboard()
        let t = try Self.center(of: .character("t"), in: view)
        let o = try Self.center(of: .character("o"), in: view)
        let finger = Finger(at: t)
        view.touchesBegan([finger], with: nil)
        for step in 1...20 {
            let share = Double(step) / 20
            finger.move(to: CGPoint(x: t.x + (o.x - t.x) * share, y: t.y), at: share * 0.2)
            view.touchesMoved([finger], with: nil)
        }
        view.touchesEnded([finger], with: nil)
        #expect(sent.typed.isEmpty)
        let path = try #require(sent.swipes.first)
        #expect(sent.swipes.count == 1)
        #expect(abs(path.first!.x - t.x) < 1 && abs(path.last!.x - o.x) < 1)
    }

    @Test func holdingSpaceAndSlidingMovesTheCaretAlongAndAcrossLines() throws {
        let (view, sent) = Self.keyboard()
        view.lineHeight = { 25 }
        let space = try Self.center(of: .space, in: view)
        let finger = Finger(at: space)
        view.touchesBegan([finger], with: nil)
        try Self.hold(view)
        for step in 1...10 {
            finger.move(to: CGPoint(x: space.x - Double(step) * 4, y: space.y), at: Double(step) * 0.1)
            view.touchesMoved([finger], with: nil)
        }
        #expect(sent.cursor < 0, "a slide left moves the caret back")
        for step in 1...10 {
            finger.move(to: CGPoint(x: space.x - 40, y: space.y - Double(step) * 3.75), at: 1 + Double(step) * 0.1)
            view.touchesMoved([finger], with: nil)
        }
        view.touchesEnded([finger], with: nil)
        #expect(sent.lines == -1, "a line and a half up moves it a line")
        #expect(sent.typed.isEmpty)
    }

    @Test func slidingLeftFromDeleteTakesAWordForEachKeyWidth() throws {
        let (view, sent) = Self.keyboard()
        let key = try #require(view.keyViews.first { $0.key.action == .delete })
        let finger = Finger(at: key.center)
        view.touchesBegan([finger], with: nil)
        finger.move(to: CGPoint(x: key.center.x - key.frame.width * 1.8, y: key.center.y), at: 0.2)
        view.touchesMoved([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        #expect(sent.deleted == [2])
    }

    @Test func aFlickDownOnAPadKeyTypesItsSecondary() throws {
        let context = LayoutContext(device: .pad, layer: .letters)
        let metrics = KeyboardMetrics.pad(shortSide: 820, landscape: false)
        let (view, sent) = Self.keyboard(context, metrics: metrics, size: CGSize(width: 820, height: 330))
        let q = try Self.center(of: .character("q"), in: view)
        let finger = Finger(at: q)
        view.touchesBegan([finger], with: nil)
        finger.move(to: CGPoint(x: q.x, y: q.y + metrics.keyHeight * 0.6), at: 0.05)
        view.touchesMoved([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        #expect(sent.typed == ["1"])
    }

    @Test func aFastTapThatDragsDownAPadKeyStillTypesItsLetter() throws {
        let context = LayoutContext(device: .pad, layer: .letters)
        let metrics = KeyboardMetrics.pad(shortSide: 820, landscape: false)
        let (view, sent) = Self.keyboard(context, metrics: metrics, size: CGSize(width: 820, height: 330))
        let q = try Self.center(of: .character("q"), in: view)
        let finger = Finger(at: q)
        view.touchesBegan([finger], with: nil)
        finger.move(to: CGPoint(x: q.x, y: q.y + metrics.keyHeight * 0.45), at: 0.05)
        view.touchesMoved([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        #expect(sent.typed == ["q"])
    }

    @Test func theGapOverAPadsKeysIsTheSuggestionsAndTheKeysWithoutOne() throws {
        let context = LayoutContext(device: .pad, layer: .letters)
        let metrics = KeyboardMetrics.pad(shortSide: 820, landscape: false)
        let (view, _) = Self.keyboard(context, metrics: metrics, size: CGSize(width: 820, height: 330))
        let bar = SuggestionBar(frame: CGRect(x: 0, y: -36, width: 820, height: 36))
        bar.toolbar = Toolbar(top: 0, bar: 36, results: 46, field: 34, slot: 154.5)
        bar.keys = (0..<12).map { (index: Int) -> (minX: Double, maxX: Double) in
            let minX = 8 + Double(index) * 67
            return (minX: minX, maxX: minX + 63)
        }
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 820, height: 400))
        view.frame.origin.y = 36
        bar.frame.origin.y = 0
        host.addSubview(bar)
        host.addSubview(view)
        view.suggestionAbove = { bar.suggestion(above: view.convert($0, to: bar)) }
        let gaps: [CGFloat] = [-4, -1, 1, metrics.topInset - 1]
        bar.update([], emoji: [], enabled: true, theme: .lightCurrent)
        bar.layoutIfNeeded()
        for y in gaps { #expect(view.hitTest(CGPoint(x: 410, y: y), with: nil)?.isDescendant(of: view) == true) }

        let words = ["one", "two", "three"].map { Suggestion($0, .candidate) }
        bar.update(words, emoji: [], enabled: true, theme: .lightCurrent)
        bar.layoutIfNeeded()
        for y in gaps {
            let hit = view.hitTest(CGPoint(x: 410, y: y), with: nil)
            #expect(hit?.accessibilityLabel == "two", "\(y) from the keys' top")
        }
        let key = try #require(view.hitTest(CGPoint(x: 410, y: metrics.topInset + 1), with: nil))
        #expect(key.isDescendant(of: view), "the key itself still types")
    }

    @Test func aPhonesTopRowKeepsItsReach() {
        let (view, _) = Self.keyboard()
        view.suggestionAbove = { _ in UILabel() }
        #expect(view.hitTest(CGPoint(x: 200, y: 1), with: nil)?.isDescendant(of: view) == true)
    }

    @Test func holdingTheEmojiKeyOffersEmojiAboveTheMenuEndingInSettings() throws {
        let context = LayoutContext(
            device: .phone, layer: .letters, showsGlobe: true, screen: Self.phone, settings: KeyboardSettings())
        let (view, sent) = Self.keyboard(context)
        view.menu = (context.menuKeys(in: Layouts.layout(for: context)), context.menu, context.menuPick)
        view.heldEmoji = { ["🍕", "🌮", "🍣", "🍜"] }
        let emoji = try Self.center(of: .emoji, in: view)

        let finger = Finger(at: emoji)
        view.touchesBegan([finger], with: nil)
        try Self.hold(view)
        finger.move(to: try Self.center(of: "🌮", in: view.alternates, view: view), at: 1)
        view.touchesMoved([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        #expect(sent.events.contains(.emoji("🌮", base: nil)))
        #expect(context.menu.last == .settings)

        let again = Finger(at: emoji, time: 2)
        view.touchesBegan([again], with: nil)
        try Self.hold(view)
        let gear = try #require(
            Self.labels(in: view.alternates).max { ($0.frame.maxY, $0.frame.minX) < ($1.frame.maxY, $1.frame.minX) })
        again.move(to: gear.convert(CGPoint(x: gear.bounds.midX, y: gear.bounds.midY), to: view), at: 3)
        view.touchesMoved([again], with: nil)
        view.touchesEnded([again], with: nil)
        #expect(sent.events.last { if case .up = $0 { false } else { true } } == .settings)
    }

    /// Holding an emoji at the screen's right edge offers its tones over it, and letting go where the hold began picks
    /// the emoji held: the panel slides the finger's place onto the picked tone's middle (`EmojiPanel`).
    @Test func lettingGoWhereAHoldAtTheRightEdgeBeganPicksTheOneHeld() {
        let tones = AlternatesView()
        let key = CGRect(x: 360, y: 200, width: 40, height: 44)
        tones.show(
            ["👋", "👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"], selected: 0, over: key,
            in: CGRect(x: 0, y: 0, width: 402, height: 300), metrics: .phone(width: 402), theme: .lightCurrent)
        tones.track(CGPoint(x: tones.selectedMidX, y: key.midY))
        #expect(tones.selection == 0)
    }

    @Test func holdingDeleteSpeedsUpToWholeWordsAfterTwentyCharacters() {
        var words: [Bool] = []
        let repeating = DeleteRepeat { words.append($0) }
        for _ in 0..<25 { repeating.fire() }
        #expect(words == Array(repeating: false, count: 20) + Array(repeating: true, count: 5))
    }

    private static func keyboard(
        _ context: LayoutContext = LayoutContext(device: .phone, layer: .letters),
        metrics: KeyboardMetrics = .phone(width: 402), size: CGSize = CGSize(width: 402, height: 226)
    ) -> (KeyboardView, Sent) {
        let view = KeyboardView(frame: CGRect(origin: .zero, size: size))
        let sent = Sent()
        view.onEvent = { sent.events.append($0) }
        let faces = KeyFaceContext(
            device: context.device, layer: context.layer, kind: .text, shift: .off, returnKind: .default,
            returnEnabled: true)
        view.update(
            layout: Layouts.layout(for: context), signature: "touches", metrics: metrics, faces: faces,
            theme: .lightCurrent)
        view.layoutIfNeeded()
        return (view, sent)
    }

    private static func center(of action: KeyAction, in view: KeyboardView) throws -> CGPoint {
        try #require(view.keyViews.first { $0.key.action == action }, "no \(action) key").center
    }

    private static func center(of text: String, in alternates: AlternatesView, view: KeyboardView) throws -> CGPoint {
        let label = try #require(labels(in: alternates).first { $0.text == text }, "\(text) isn't offered")
        return label.convert(CGPoint(x: label.bounds.midX, y: label.bounds.midY), to: view)
    }

    private static func labels(in view: UIView) -> [UILabel] {
        view.subviews.flatMap { ($0 as? UILabel).map { [$0] } ?? labels(in: $0) }
    }

    /// The hold's time passes: the key's accents, the menu or the trackpad come up.
    private static func hold(_ view: KeyboardView) throws {
        try #require(view.tracked.values.first?.hold, "nothing waits on the hold").fire()
    }
}

@MainActor
private final class Sent {
    var events: [KeyboardEvent] = []
    var typed: [String] { events.compactMap { if case .type(_, let tap) = $0 { tap.key } else { nil } } }
    var swipes: [[SwipePoint]] { events.compactMap { if case .swipe(let path) = $0 { path } else { nil } } }
    var cursor: Int { events.reduce(0) { if case .cursor(let offset) = $1 { $0 + offset } else { $0 } } }
    var lines: Int { events.reduce(0) { if case .cursorLines(let lines) = $1 { $0 + lines } else { $0 } } }
    var deleted: [Int] { events.compactMap { if case .deleteSlide(let words) = $0 { words } else { nil } } }
}

/// One finger, moved by hand between the calls UIKit would make.
private final class Finger: UITouch {
    private var point: CGPoint
    private var time: TimeInterval

    init(at point: CGPoint, time: TimeInterval = 0) {
        self.point = point
        self.time = time
        super.init()
    }

    func move(to point: CGPoint, at time: TimeInterval? = nil) {
        self.point = point
        if let time { self.time = time }
    }

    override func location(in view: UIView?) -> CGPoint { point }
    override var timestamp: TimeInterval { time }
    override var tapCount: Int { 1 }
}
