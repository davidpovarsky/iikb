import KeyboardCore
import KeyboardStore
import KeyboardUI
import SwiftUI
import UIKit

#if DEBUG && targetEnvironment(simulator)
    import CryptoKit
    import ImageIO
    import Photos
    import Synchronization
    import UniformTypeIdentifiers
#endif

/// iikb's home (docs/design.md, "The app"): whether the keyboard is on and what's left to set up, the microphone's
/// switch, a field to try it, tiles for today's dictation and your taps, and a card for each setting you reach for,
/// opening its page in Settings. The keys cover the page rather than resize it, so its layout holds still while you
/// type, and the page stays as it is under them. Done, a tap anywhere but the field, or scrolling the page puts them
/// away.
final class HomeViewController: UIHostingController<AnyView>, UIGestureRecognizerDelegate {
    private let field: UITextView
    private let state: HomeState

    init() {
        let field = TryTextView()
        let state = HomeState()
        self.field = field
        self.state = state
        super.init(rootView: AnyView(NavigationStack { HomeView(state: state, field: field) }.readsWindow()))
        field.host = self
        title = "iikb"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppStyle.page
        field.font = .preferredFont(forTextStyle: .title3)
        field.adjustsFontForContentSizeCategory = true
        field.backgroundColor = .clear
        field.textContainerInset = UIEdgeInsets(top: 16, left: 14, bottom: 16, right: 14)
        field.accessibilityLabel = LabL10n.text("Try iikb")
        // Keep UIKit’s system edit shortcuts on the host text field. The extension has its own native-style controls.
        LaunchOptions.configure(field)
        #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-nivRichPasteProbe") {
                field.allowsEditingTextAttributes = true
            }
            if ProcessInfo.processInfo.arguments.contains("-nivSeedMediaFile") {
                seedSelectedFileFixture()
            }
            if ProcessInfo.processInfo.arguments.contains("-nivSeedPhotoFixtures") {
                Task { [state] in
                    do {
                        let fixtures = try await NivPhotoFixtureSeed.create()
                        state.photoFixtureReceipt =
                            "ready:"
                            + String(
                                decoding: try JSONEncoder().encode(fixtures), as: UTF8.self)
                    } catch {
                        state.photoFixtureReceipt = "failed:" + error.localizedDescription
                    }
                }
            }
        #endif
        state.typed = !field.text.isEmpty
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(edited), name: UITextView.textDidChangeNotification, object: field)
        NotificationCenter.default.addObserver(
            self, selector: #selector(focused), name: UITextView.textDidBeginEditingNotification, object: field)
        NotificationCenter.default.addObserver(
            self, selector: #selector(focused), name: UITextView.textDidEndEditingNotification, object: field)
        let tap = UITapGestureRecognizer(target: self, action: #selector(endTyping))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        view.addGestureRecognizer(tap)
    }

    #if DEBUG && targetEnvironment(simulator)
        private func seedSelectedFileFixture() {
            let folder = URL.temporaryDirectory.appending(path: "NivMediaQA-" + UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                defer { try? FileManager.default.removeItem(at: folder) }
                let file = folder.appending(path: "Niv-Clipboard-QA.pdf")
                // file: a synthetic simulator fixture, removed after MediaShelf imports it.
                try Data("%PDF-1.7\nNiv selected file fixture\n%%EOF".utf8).write(to: file)
                _ = try MediaShelf().add(file)
            } catch {
                assertionFailure("Niv media fixture: \(error)")
            }
        }
    #endif

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let orientation = LaunchOptions.orientation {
            view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: orientation))
        }
        if let style = LaunchOptions.appearance {
            view.window?.overrideUserInterfaceStyle = style
            field.keyboardAppearance = style == .dark ? .dark : .light
        }
        if LaunchOptions.focus { field.becomeFirstResponder() }
    }

    @objc private func refresh() {
        state.refresh()
    }

    @objc private func edited() {
        state.typed = !field.text.isEmpty
        #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-nivRichPasteProbe") {
                let content = field.attributedText ?? NSAttributedString(string: "")
                var bold = 0
                var italic = 0
                content.enumerateAttribute(.font, in: NSRange(location: 0, length: content.length)) { value, range, _ in
                    guard let font = value as? UIFont else { return }
                    if font.fontDescriptor.symbolicTraits.contains(.traitBold) { bold += range.length }
                    if font.fontDescriptor.symbolicTraits.contains(.traitItalic) { italic += range.length }
                }
                let digest = SHA256.hash(data: Data(content.string.utf8)).map { String(format: "%02x", $0) }.joined()
                state.richPasteReceipt = "received:\(digest):bold=\(bold):italic=\(italic)"
            }
        #endif
    }

    @objc private func focused() {
        withAnimation(.snappy(duration: 0.25)) { state.typing = field.isFirstResponder }
    }

    @objc private func endTyping() {
        field.resignFirstResponder()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touch.view?.isDescendant(of: field) != true
    }
}

/// What the home screen reads that isn't the keyboard's status, read again whenever iikb comes forward.
@Observable final class HomeState {
    var taps = 0
    var copied = 0
    var typed = false
    /// The field has the keys.
    var typing = false
    #if DEBUG && targetEnvironment(simulator)
        var richPasteReceipt = "ready"
        var photoFixtureReceipt = "loading"
    #endif
    @ObservationIgnored private lazy var clipboard: ClipboardStore = {
        let store = ClipboardStore()
        store.onChange = { [unowned self, unowned store] in copied = store.history.items.count }
        return store
    }()

    func refresh() {
        AppStatus.shared.refresh()
        taps = MemoryStore.sharedTouches()?.signatures.reduce(0) { $0 + $1.taps } ?? 0
        clipboard.reload()
    }
}

/// One dashboard that fills the window and scrolls only when it can't: the field taking what the rest leaves, what
/// iikb has gathered under it, then the settings' cards. A window wider than tall sets the cards beside the field, two
/// across, filling the height; a wide upright one, three across under it. The field is in the tree once, whatever the
/// shape, so it's never handed from one host to another (a first responder that is hangs SwiftUI).
struct HomeView: View {
    let state: HomeState
    let field: UITextView
    private let status = AppStatus.shared
    @Environment(\.arrangement) private var arrangement
    @Environment(\.window) private var window
    /// From the page's top to the window's bottom, which the keys never change.
    @State private var reach: CGFloat = 0
    /// What the bars take at the bottom with no keys up; iOS adds the keys to it on the open Duo.
    @State private var bars: CGFloat = 0

    var body: some View {
        let side = arrangement == .side
        let beside = side && window.width > window.height
        let layout =
            beside ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
        ScrollView {
            layout {
                VStack(spacing: side ? 12 : 28) {
                    tryIt.frame(minHeight: side ? (beside ? 160 : 200) : 150, maxHeight: .infinity)
                    stats
                }
                VStack(spacing: beside ? 28 : 12) {
                    if !status.isSetUp { setUp }
                    shortcutCards(across: side && !beside ? 3 : 2, fills: beside)
                }
            }
            .padding([.horizontal, .bottom], 16)
            .padding(.top, side ? 12 : 4)
            .frame(maxWidth: side ? .infinity : Arrangement.wide)
            .frame(maxWidth: .infinity)
            .frame(minHeight: reach - bars, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .scrollsToEndAtLaunch()
        .ignoresSafeArea(.keyboard)
        .onGeometryChange(for: [CGFloat].self) {
            [$0.size.height + $0.safeAreaInsets.bottom, $0.safeAreaInsets.bottom]
        } action: { page in
            reach = page[0]
            if !state.typing { bars = page[1] }
        }
        .appPage()
        #if DEBUG && targetEnvironment(simulator)
            .overlay(alignment: .topTrailing) {
                if ProcessInfo.processInfo.arguments.contains("-nivImageDropProbe")
                    || ProcessInfo.processInfo.arguments.contains("-nivFileDropProbe")
                {
                    ImageDropProbeView()
                    .frame(width: 240, height: 100)
                    .padding(.top, 120)
                    .padding(.trailing, 28)
                }
                if ProcessInfo.processInfo.arguments.contains("-nivDirectPhotoDropProbe") {
                    DirectPhotoDropProbeView()
                    .frame(width: 240, height: 100)
                    .padding(.top, 120)
                    .padding(.trailing, 28)
                }
                if ProcessInfo.processInfo.arguments.contains("-nivDirectClipboardDropProbe") {
                    DirectClipboardDropProbeView()
                    .frame(width: 240, height: 100)
                    .padding(.top, 120)
                    .padding(.trailing, 28)
                }
                if ProcessInfo.processInfo.arguments.contains("-nivSeedPhotoFixtures") {
                    Text("Photo fixture receipt")
                    .font(.caption)
                    .padding(12)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("niv.qa.photoFixtures")
                    .accessibilityValue(state.photoFixtureReceipt)
                    .padding(.top, 40)
                    .padding(.trailing, 28)
                }
                if ProcessInfo.processInfo.arguments.contains("-nivRichPasteProbe") {
                    Text("Rich paste receipt")
                    .font(.caption)
                    .padding(12)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("niv.qa.richPaste")
                    .accessibilityValue(state.richPasteReceipt)
                    .padding(.top, 120)
                    .padding(.trailing, 28)
                }
            }
        #endif
        .navigationTitle(LabL10n.text("Niv"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            if state.typing {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .confirm) { field.resignFirstResponder() }
                        .accessibilityIdentifier("home-done")
                }
            }
            MicSwitchItem()
        }
    }

    private var tryIt: some View {
        TryField(view: field)
            .overlay(alignment: .topLeading) {
                if !state.typed {
                    Text("Type something with iikb")
                        .font(.title3)
                        .foregroundStyle(Color.appSecondary)
                        .padding(.horizontal, 19)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(Color.appCard, in: .rect(cornerRadius: AppStyle.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppStyle.cardRadius, style: .continuous).strokeBorder(Color.appEdge))
    }

    private var setUp: some View {
        Box(header: LabL10n.text("Set Up")) { SetupSteps() }
    }

    /// The settings pages Home links straight to, each showing what it's set to.
    private static let shortcuts: [SettingsPage.Page] = [
        .dictionary, .writing, .voice, .appearance, .typing, .feedback,
    ]

    /// What iikb has gathered, in one card inset as the tiles under it are: a count for each tab that keeps it, opening
    /// that tab. Three across while every count fits at full size, then smaller, then a row each, so a count never runs
    /// out of its card.
    private var stats: some View {
        let today = Transcripts.shared.all.prefix { Calendar.current.isDateInToday($0.date) }.reduce(0) {
            $0 + $1.words
        }
        let counts = [
            Count(
                symbol: "text.bubble.fill", color: .pink, value: today, label: "said today",
                title: today == 1 ? "Word said today" : "Words said today", open: { Router.shared.show(.transcripts) }),
            Count(
                symbol: "list.clipboard.fill", color: .orange, value: state.copied, label: "in clipboard",
                title: LabL10n.text("In clipboard"), open: { Router.shared.show(.clipboard) }),
            Count(
                symbol: "hand.tap.fill", color: .blue, value: state.taps,
                label: state.taps == 1 ? "tap learned" : "taps learned",
                title: state.taps == 1 ? "Tap learned" : "Taps learned",
                open: { Router.shared.show(StatsPage.Section.taps) }),
        ]
        return ViewThatFits(in: .horizontal) {
            CountColumns(counts: counts, size: 28)
            CountColumns(counts: counts, size: 24)
            Box {
                ForEach(counts) { count in
                    CountButton(count: count) { CountRow(count: count) }
                }
            }
        }
    }

    /// The cards `across` a row; filling, their rows share the height they're given.
    private func shortcutCards(across: Int, fills: Bool = false) -> some View {
        let rows = stride(from: 0, to: Self.shortcuts.count, by: across).map {
            Array(Self.shortcuts[$0..<min($0 + across, Self.shortcuts.count)])
        }
        return VStack(spacing: 12) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.self) { page in
                        Button {
                            Router.shared.show(.settings, settings: page)
                        } label: {
                            Tile(symbol: page.glyph.0, color: page.glyph.1, title: page.title, detail: page.value)
                        }
                        .buttonStyle(CardPress())
                        .accessibilityIdentifier("home-\(page.rawValue)")
                    }
                }
                .frame(maxHeight: fills ? .infinity : nil)
                .fixedSize(horizontal: false, vertical: !fills)
            }
        }
    }
}

/// One of Home's counts, opening the tab that keeps it.
private struct Count: Identifiable {
    let symbol: String
    let color: Color
    let value: Int
    /// What it counts under the number, three across, and beside it, in a row.
    let label: String
    let title: String
    let open: () -> Void

    var id: String { symbol }
}

private struct CountButton<Label: View>: View {
    let count: Count
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: count.open) {
            label.contentShape(.rect).accessibilityElement(children: .combine)
        }
        .buttonStyle(CardPress())
    }
}

/// The counts three across in one card, split by hairlines.
private struct CountColumns: View {
    let counts: [Count]
    let size: CGFloat

    var body: some View {
        EqualColumns {
            ForEach(counts) { count in
                CountButton(count: count) {
                    VStack(alignment: .leading, spacing: 14) {
                        Glyph(symbol: count.symbol, color: count.color, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            SlotText(count.value.formatted(), shrink: 1)
                                .font(.display(size))
                                .tracking(-0.02 * size)
                            Text(LabL10n.text(count.label))
                                .font(.subheadline)
                                .foregroundStyle(Color.appSecondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .overlay(alignment: .leading) {
                    if count.id != counts.first?.id {
                        Rectangle().fill(Color.appDivider).frame(width: 1).padding(.vertical, 18)
                    }
                }
            }
        }
        .background(Color.appCard, in: .rect(cornerRadius: AppStyle.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: AppStyle.cardRadius, style: .continuous).strokeBorder(Color.appEdge))
    }
}

/// A count as a row: its glyph and what it counts, the number at the right.
private struct CountRow: View {
    let count: Count

    var body: some View {
        HStack(spacing: 14) {
            Glyph(symbol: count.symbol, color: count.color, size: 28)
            Text(LabL10n.text(count.title)).lineLimit(1)
            Spacer(minLength: 12)
            SlotText(count.value.formatted())
                .font(.display(22))
                .tracking(-0.02 * 22)
                .layoutPriority(1)
        }
        .row()
    }
}

/// The field to try iikb in: a UITextView, so launch options can set its keyboard and return key as tests ask. Its
/// responder chain goes straight to Home's controller, past SwiftUI's containers.
private final class TryTextView: UITextView {
    weak var host: UIViewController?

    // WHY: walked through SwiftUI's containers under Core Animation's lock, it deadlocked SwiftUI's async renderer.
    override var next: UIResponder? { host ?? super.next }
}

/// The field to try iikb in, as SwiftUI hosts it.
private struct TryField: UIViewRepresentable {
    let view: UITextView

    func makeUIView(context: Context) -> UITextView { view }
    func updateUIView(_ uiView: UITextView, context: Context) {}
}

#if DEBUG && targetEnvironment(simulator)
    /// A receiving process for installed-keyboard drag tests, never included in distribution builds.
    private struct ImageDropProbeView: UIViewRepresentable {
        func makeUIView(context: Context) -> ImageDropProbe { ImageDropProbe() }
        func updateUIView(_ uiView: ImageDropProbe, context: Context) {}
    }

    private final class ImageDropProbe: UILabel, UIDropInteractionDelegate {
        private let isFile = ProcessInfo.processInfo.arguments.contains("-nivFileDropProbe")
        private var receivedName: String?
        private var receipts = 0
        private var dropGeneration = 0
        private var dropSessionID: ObjectIdentifier?
        private var receivedDigest: String?
        private var dropConcluded = false
        init() {
            super.init(frame: .zero)
            text = isFile ? "Drop file here" : "Drop image here"
            textAlignment = .center
            backgroundColor = .secondarySystemBackground
            layer.cornerRadius = 12
            clipsToBounds = true
            isUserInteractionEnabled = true
            isAccessibilityElement = true
            accessibilityIdentifier = isFile ? "niv.qa.fileDrop" : "niv.qa.imageDrop"
            accessibilityLabel = isFile ? "File drop receiver" : "Image drop receiver"
            accessibilityValue = "ready"
            addInteraction(UIDropInteraction(delegate: self))
        }

        required init?(coder: NSCoder) { fatalError() }

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            let type = isFile ? UTType.pdf.identifier : UTType.image.identifier
            let supported = session.hasItemsConforming(toTypeIdentifiers: [type])
            accessibilityValue = "offered:\(isFile ? "file" : "image")=\(supported)"
            return supported
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession)
            -> UIDropProposal
        {
            accessibilityValue = "hovering"
            return UIDropProposal(operation: .copy)
        }

        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
            guard let provider = session.items.first?.itemProvider else { return }
            dropGeneration += 1
            let generation = dropGeneration
            dropSessionID = ObjectIdentifier(session as AnyObject)
            receivedDigest = nil
            receivedName = nil
            dropConcluded = false
            accessibilityValue = "loading"
            if isFile {
                let name = provider.suggestedName ?? ""
                provider.loadFileRepresentation(forTypeIdentifier: UTType.pdf.identifier) { [weak self] url, error in
                    // file: the receiver's temporary drop file, read inside its completion.
                    let digest = url.flatMap { try? Data(contentsOf: $0) }.map {
                        SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined()
                    }
                    let failure = error?.localizedDescription
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.dropGeneration == generation, self.dropSessionID != nil else { return }
                        if let digest {
                            receivedDigest = digest
                            receivedName = name
                            accessibilityValue = "loaded:" + digest
                            publishCompletedDrop()
                        } else {
                            dropSessionID = nil
                            accessibilityValue = "failed:" + (failure ?? "file unavailable")
                            text = "File failed"
                        }
                    }
                }
                return
            }
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, error in
                let digest = data.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
                let failure = error?.localizedDescription
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.dropGeneration == generation, self.dropSessionID != nil else { return }
                    if let data, let digest, UIImage(data: data) != nil {
                        receivedDigest = digest
                        accessibilityValue = "loaded:" + digest
                        publishCompletedDrop()
                    } else {
                        dropSessionID = nil
                        accessibilityValue = "failed:" + (failure ?? "not an image")
                        text = "Image failed"
                    }
                }
            }
        }

        func dropInteraction(_ interaction: UIDropInteraction, concludeDrop session: UIDropSession) {
            guard dropSessionID == ObjectIdentifier(session as AnyObject) else { return }
            dropConcluded = true
            publishCompletedDrop()
        }

        private func publishCompletedDrop() {
            guard dropConcluded, let digest = receivedDigest else { return }
            receivedDigest = nil
            dropSessionID = nil
            receipts += 1
            if isFile {
                accessibilityValue = "received:" + digest + ":name=" + (receivedName ?? "")
            } else if ProcessInfo.processInfo.arguments.contains("-nivImageDropSequence") {
                accessibilityValue = "received:" + String(receipts) + ":" + digest
            } else {
                accessibilityValue = "received:" + digest
            }
            text = isFile ? "File received" : "Image received"
        }
    }
    nonisolated private struct NivPhotoFixtureReceipt: Codable, Sendable {
        let assetID: String
        let type: String
        let name: String
        let digest: String
        let bytes: Int
    }

    nonisolated private struct NivEncodedPhotoFixture: Sendable {
        let type: String
        let name: String
        let data: Data
    }

    nonisolated private final class NivPhotoSeedRecords: Sendable {
        let values = Mutex<[NivPhotoFixtureReceipt]>([])
    }

    @MainActor private enum NivPhotoFixtureSeed {
        static func create() async throws -> [NivPhotoFixtureReceipt] {
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            guard status == .authorized || status == .limited else { throw CocoaError(.fileReadNoPermission) }
            if !Dictation.photosAllowed {
                Dictation.photosAllowed = true
                Dictation.send(.photos)
            }
            let encoded = try await Task.detached(priority: .userInitiated) { try images() }.value
            let records = NivPhotoSeedRecords()
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
                PHPhotoLibrary.shared().performChanges {
                    for fixture in encoded {
                        let request = PHAssetCreationRequest.forAsset()
                        let options = PHAssetResourceCreationOptions()
                        options.originalFilename = fixture.name
                        options.contentType = UTType(fixture.type)
                        request.addResource(with: .photo, data: fixture.data, options: options)
                        guard let id = request.placeholderForCreatedAsset?.localIdentifier else { continue }
                        let digest = SHA256.hash(data: fixture.data).map { String(format: "%02x", $0) }.joined()
                        records.values.withLock {
                            $0.append(
                                NivPhotoFixtureReceipt(
                                    assetID: id, type: fixture.type, name: fixture.name, digest: digest,
                                    bytes: fixture.data.count))
                        }
                    }
                } completionHandler: { success, error in
                    if success {
                        done.resume()
                    } else {
                        done.resume(throwing: error ?? CocoaError(.fileWriteUnknown))
                    }
                }
            }
            let receipts = records.values.withLock { $0 }
            guard receipts.count == encoded.count else { throw CocoaError(.fileWriteUnknown) }
            return receipts
        }

        nonisolated private static func images() throws -> [NivEncodedPhotoFixture] {
            guard
                let context = CGContext(
                    data: nil, width: 128, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { throw CocoaError(.fileWriteUnknown) }
            context.setFillColor(CGColor(red: 0.1, green: 0.65, blue: 0.55, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 128, height: 96))
            context.setFillColor(CGColor(red: 0.95, green: 0.8, blue: 0.1, alpha: 1))
            context.fill(CGRect(x: 12, y: 16, width: 42, height: 56))
            guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
            let token = UUID().uuidString
            let formats: [(UTType, String)] = [(.png, "png"), (.jpeg, "jpg"), (.heic, "heic")]
            return try formats.map { type, ext in
                guard let buffer = CFDataCreateMutable(nil, 0),
                    let destination = CGImageDestinationCreateWithData(buffer, type.identifier as CFString, 1, nil)
                else { throw CocoaError(.fileWriteUnknown) }
                CGImageDestinationAddImage(
                    destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
                guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
                return NivEncodedPhotoFixture(
                    type: type.identifier, name: "Niv-Direct-Photo-" + token + "." + ext, data: buffer as Data)
            }
        }
    }

    nonisolated private struct NivPhotoReadReceipt: Codable, Sendable {
        let digest: String
        let bytes: Int
        let type: String
        let name: String?
    }

    nonisolated private struct NivPhotoDropReceipt: Codable, Sendable {
        let count: Int
        let type: String
        let name: String
        let registeredTypes: [String]
        let representations: [String: NivPhotoReadReceipt]
    }

    private struct DirectPhotoDropProbeView: UIViewRepresentable {
        func makeUIView(context: Context) -> DirectPhotoDropProbe { DirectPhotoDropProbe() }
        func updateUIView(_ uiView: DirectPhotoDropProbe, context: Context) {}
    }

    private final class DirectPhotoDropProbe: UILabel, UIDropInteractionDelegate {
        private let expectedType: String
        private let rejects: Bool
        private var generation = 0
        private var sessionID: ObjectIdentifier?
        private var concluded = false
        private var receipt: NivPhotoDropReceipt?
        private var count = 0

        init() {
            let arguments = ProcessInfo.processInfo.arguments
            let option = arguments.firstIndex(of: "-nivPhotoDropType")
            expectedType = option.flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil } ?? ""
            rejects = arguments.contains("-nivRejectPhotoDrop")
            super.init(frame: .zero)
            text = rejects ? "Photo drop disabled" : "Drop original photo here"
            textAlignment = .center
            numberOfLines = 2
            backgroundColor = .secondarySystemBackground
            layer.cornerRadius = 12
            clipsToBounds = true
            isUserInteractionEnabled = true
            isAccessibilityElement = true
            accessibilityIdentifier = "niv.qa.directPhotoDrop"
            accessibilityLabel = "Original photo drop receiver"
            accessibilityValue = "ready"
            addInteraction(UIDropInteraction(delegate: self))
        }

        required init?(coder: NSCoder) { fatalError() }

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            let supported =
                session.items.count == 1 && UTType(expectedType)?.conforms(to: .image) == true
                && session.hasItemsConforming(toTypeIdentifiers: [expectedType, UTType.image.identifier])
            accessibilityValue = rejects && supported ? "rejected:" + expectedType : "offered:\(supported)"
            return supported && !rejects
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession)
            -> UIDropProposal
        {
            UIDropProposal(operation: rejects ? .forbidden : .copy)
        }

        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
            guard !rejects, session.items.count == 1, let provider = session.items.first?.itemProvider else { return }
            generation += 1
            let current = generation
            sessionID = ObjectIdentifier(session as AnyObject)
            concluded = false
            receipt = nil
            let type = expectedType
            let name = provider.suggestedName ?? ""
            let registered = provider.registeredTypeIdentifiers
            guard registered.contains(type), registered.contains(UTType.image.identifier) else {
                accessibilityValue = "failed:missing original type or public.image"
                sessionID = nil
                return
            }
            accessibilityValue = "loading"
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let concreteData = try await data(provider, type: type)
                    let imageData = try await data(provider, type: UTType.image.identifier)
                    let concreteFile = try await file(provider, type: type)
                    let imageFile = try await file(provider, type: UTType.image.identifier)
                    guard generation == current, sessionID != nil else { return }
                    receipt = NivPhotoDropReceipt(
                        count: count + 1, type: type, name: name, registeredTypes: registered,
                        representations: [
                            "concreteData": concreteData, "imageData": imageData,
                            "concreteFile": concreteFile, "imageFile": imageFile,
                        ])
                    publish()
                } catch {
                    guard generation == current else { return }
                    receipt = nil
                    sessionID = nil
                    accessibilityValue = "failed:" + error.localizedDescription
                    text = "Photo failed"
                }
            }
        }

        func dropInteraction(_ interaction: UIDropInteraction, concludeDrop session: UIDropSession) {
            guard sessionID == ObjectIdentifier(session as AnyObject) else { return }
            concluded = true
            publish()
        }

        private func publish() {
            guard concluded, let receipt else { return }
            do {
                accessibilityValue =
                    "received:" + String(receipt.count) + ":"
                    + String(
                        decoding: try JSONEncoder().encode(receipt), as: UTF8.self)
                count = receipt.count
                self.receipt = nil
                sessionID = nil
                text = "Original photo received"
            } catch {
                self.receipt = nil
                sessionID = nil
                accessibilityValue = "failed:" + error.localizedDescription
            }
        }

        private func data(_ provider: NSItemProvider, type: String) async throws -> NivPhotoReadReceipt {
            try await withCheckedThrowingContinuation { done in
                provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
                    do {
                        guard let data else { throw error ?? CocoaError(.fileReadUnknown) }
                        done.resume(returning: try Self.inspect(data, name: nil))
                    } catch { done.resume(throwing: error) }
                }
            }
        }

        private func file(_ provider: NSItemProvider, type: String) async throws -> NivPhotoReadReceipt {
            try await withCheckedThrowingContinuation { done in
                provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                    do {
                        guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                        guard values.isRegularFile == true, let size = values.fileSize, size > 0,
                            size <= ClipboardStore.maximumRepresentationBytes
                        else { throw CocoaError(.fileReadTooLarge) }
                        // file: the receiver's temporary photo drop file, read before its completion returns.
                        let data = try Data(contentsOf: url, options: .mappedIfSafe)
                        done.resume(returning: try Self.inspect(data, name: url.lastPathComponent))
                    } catch { done.resume(throwing: error) }
                }
            }
        }

        nonisolated private static func inspect(_ data: Data, name: String?) throws -> NivPhotoReadReceipt {
            guard !data.isEmpty, data.count <= ClipboardStore.maximumRepresentationBytes,
                let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
                let type = CGImageSourceGetType(source)
            else { throw CocoaError(.fileReadCorruptFile) }
            return NivPhotoReadReceipt(
                digest: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                bytes: data.count, type: type as String, name: name)
        }
    }

    nonisolated private struct NivClipboardReadReceipt: Codable, Sendable {
        let type: String
        let data: Data
        let digest: String
        let bytes: Int
    }

    nonisolated private struct NivClipboardItemReceipt: Codable, Sendable {
        let registeredTypes: [String]
        let name: String?
        let representations: [String: NivClipboardReadReceipt]
    }

    nonisolated private struct NivClipboardDropReceipt: Codable, Sendable {
        let count: Int
        let items: [NivClipboardItemReceipt]
    }

    private struct DirectClipboardDropProbeView: UIViewRepresentable {
        func makeUIView(context: Context) -> DirectClipboardDropProbe { DirectClipboardDropProbe() }
        func updateUIView(_ uiView: DirectClipboardDropProbe, context: Context) {}
    }

    private final class DirectClipboardDropProbe: UILabel, UIDropInteractionDelegate {
        private var generation = 0
        private var sessionID: ObjectIdentifier?
        private var concluded = false
        private var receipt: NivClipboardDropReceipt?
        private var count = 0

        init() {
            super.init(frame: .zero)
            text = "Drop original clipboard items here"
            textAlignment = .center
            numberOfLines = 2
            backgroundColor = .secondarySystemBackground
            layer.cornerRadius = 12
            clipsToBounds = true
            isUserInteractionEnabled = true
            isAccessibilityElement = true
            accessibilityIdentifier = "niv.qa.directClipboardDrop"
            accessibilityLabel = "Original clipboard drop receiver"
            accessibilityValue = "ready"
            addInteraction(UIDropInteraction(delegate: self))
        }

        required init?(coder: NSCoder) { fatalError() }

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            let supported = (1...4).contains(session.items.count)
            accessibilityValue = "offered:" + String(session.items.count)
            return supported
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession)
            -> UIDropProposal
        {
            UIDropProposal(operation: (1...4).contains(session.items.count) ? .copy : .forbidden)
        }

        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
            guard (1...4).contains(session.items.count) else { return }
            let providers = session.items.map(\.itemProvider)
            generation += 1
            let current = generation
            let currentSession = ObjectIdentifier(session as AnyObject)
            sessionID = currentSession
            concluded = false
            receipt = nil
            accessibilityValue = "loading"
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    var items: [NivClipboardItemReceipt] = []
                    var bytes = 0
                    for provider in providers {
                        let types = provider.registeredTypeIdentifiers
                        let name = provider.suggestedName
                        guard (1...8).contains(types.count), Set(types).count == types.count else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        var representations: [String: NivClipboardReadReceipt] = [:]
                        for type in types {
                            let loaded = try await data(provider, type: type)
                            guard generation == current, sessionID == currentSession else { return }
                            guard bytes <= 256 * 1024 - loaded.bytes else { throw CocoaError(.fileReadTooLarge) }
                            bytes += loaded.bytes
                            representations[type] = loaded
                        }
                        items.append(
                            NivClipboardItemReceipt(
                                registeredTypes: types, name: name, representations: representations))
                    }
                    guard generation == current, sessionID == currentSession else { return }
                    receipt = NivClipboardDropReceipt(count: count + 1, items: items)
                    publish()
                } catch {
                    guard generation == current, sessionID == currentSession else { return }
                    receipt = nil
                    sessionID = nil
                    accessibilityValue = "failed:" + error.localizedDescription
                    text = "Clipboard drop failed"
                }
            }
        }

        func dropInteraction(_ interaction: UIDropInteraction, concludeDrop session: UIDropSession) {
            guard sessionID == ObjectIdentifier(session as AnyObject) else { return }
            concluded = true
            publish()
        }

        private func publish() {
            guard concluded, let receipt else { return }
            do {
                accessibilityValue =
                    "received:" + String(receipt.count) + ":"
                    + String(
                        decoding: try JSONEncoder().encode(receipt), as: UTF8.self)
                count = receipt.count
                self.receipt = nil
                sessionID = nil
                text = "Original clipboard items received"
            } catch {
                self.receipt = nil
                sessionID = nil
                accessibilityValue = "failed:" + error.localizedDescription
            }
        }

        private func data(_ provider: NSItemProvider, type: String) async throws -> NivClipboardReadReceipt {
            try await withCheckedThrowingContinuation { done in
                provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
                    do {
                        guard let data else { throw error ?? CocoaError(.fileReadUnknown) }
                        guard data.count <= 64 * 1024 else { throw CocoaError(.fileReadTooLarge) }
                        done.resume(
                            returning: NivClipboardReadReceipt(
                                type: type, data: data,
                                digest: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                                bytes: data.count))
                    } catch { done.resume(throwing: error) }
                }
            }
        }
    }
#endif
