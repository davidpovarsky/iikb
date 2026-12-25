import KeyboardStore
import Photos
import SwiftUI
import UIKit
import VoiceCore
import VoiceModels

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        guard !VoiceProbe.asked, !RankingProbe.asked, !JudgeProbe.asked else { return true }
        #if STAGE
            if Stage.requested != nil { return true }
        #endif
        AppOpening.shared.install(.niv)
        let photos = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        Dictation.photosAllowed = photos == .authorized || photos == .limited
        if SettingsStore.voiceEnabled { VoiceModel.shared.prepareEnabledLanguages() }
        LanguageDownloads.shared.reload()
        CleanModel.shared.prepare()
        Task {
            await Transcripts.shared.recover()
            Backup.syncApp()
            await Transcripts.shared.rewriteApple()
        }
        return true
    }
}

/// A probe's launch (`VoiceProbe`, `RankingProbe`, `JudgeProbe`) is the iikb the keyboard dictates into while it runs.
enum Probe {
    /// Quits once the probe is done, unless you've turned the microphone on in it since: then iikb stays, as it would
    /// have, so the microphone stays on.
    @MainActor static func end() {
        guard !Listener.shared.isMicOn else { return }
        exit(0)  // exit: a probe's launch is done
    }
}

/// Which tab shows, and which settings page, so a tile, a link or the keyboard's menu can open one.
@Observable final class Router {
    static let shared = Router()

    enum Destination: String { case home, transcripts, clipboard, stats, settings }

    /// The settings page open on its own, or, wide, the one beside the list.
    var settingsPath: [SettingsPage.Page] = []
    /// Stats' pill.
    var stats = LaunchOptions.statsSection ?? .overview
    /// The computer Stats shows (docs/computers.md), or nil for the iPhone.
    var statsComputer = LaunchOptions.statsComputer
    /// The snippet's or quicklink's editor open over Settings, kept here so it stays open when Settings changes from one
    /// column to two and builds its page again.
    var editor: SettingsEditor?
    @ObservationIgnored weak var tabs: UITabBarController?

    func show(_ destination: Destination, settings page: SettingsPage.Page? = nil) {
        if destination == .settings { settingsPath = page.map { [$0] } ?? [] }
        tabs?.selectedTab = tabs?.tab(forIdentifier: destination.rawValue)
    }

    @discardableResult
    func restoreAllTabs() -> Bool {
        guard let tabs = tabs as? Tabs else { return false }
        tabs.restoreAllTabs()
        return true
    }

    func show(_ section: StatsPage.Section) {
        stats = section
        show(.stats)
    }

    func show(_ link: EditLink) {
        let model = SettingsModel.shared
        editor =
            switch link.page {
            case .quicklinks: model.quicklinks.first { $0.id == link.id }.map(SettingsEditor.quicklink)
            default: model.snippets.first { $0.id == link.id }.map(SettingsEditor.snippet)
            }
        show(.settings, settings: link.page)
    }
}

/// `niv://snippets/<id>` or `niv://quicklinks/<id>` (`AppLink`), from Edit on one held in the keyboard: its page in
/// Settings, with its editor open when the link names it.
struct EditLink {
    let page: SettingsPage.Page
    let id: String?

    init?(_ link: URL) {
        guard ["niv", "hanlin-iikb", "iikb"].contains(link.scheme ?? ""),
            let page = SettingsPage.Page(rawValue: link.host() ?? ""),
            page == .snippets || page == .quicklinks
        else { return nil }
        self.page = page
        id = link.pathComponents.dropFirst().first
    }
}

/// The five tabs, with the dictation going on in their accessory (`DictationBar`) for as long as `Listener` has one to
/// show. In a window narrower than `Arrangement.wide`, as a 13-inch iPad's Split View half, iPadOS's tab bar across the
/// top has no room for all five and scrolls them, so there the window takes the bar an iPhone has, as its pages already
/// take one column.
private final class Tabs: UITabBarController {
    private let dictation = DictationBar()
    private lazy var accessory = UITabAccessory(contentView: dictation)
    private var originalTabs: [UITab] = []

    // A new persistence namespace recovers installations whose former editable tabs were all removed.
    private static let layoutKey = "niv.tabBar.layout"
    private static let initialLayout = "niv.tabBar.v2"

    func configure(_ items: [UITab]) {
        originalTabs = items
        customizationIdentifier = UserDefaults.standard.string(forKey: Self.layoutKey) ?? Self.initialLayout
        setTabs(items, animated: false)
    }

    func restoreAllTabs() {
        let selection = selectedTab?.identifier
        let identifier = Self.initialLayout + "." + UUID().uuidString
        UserDefaults.standard.set(identifier, forKey: Self.layoutKey)
        customizationIdentifier = identifier
        for tab in originalTabs {
            tab.isHidden = false
        }
        setTabs(originalTabs, animated: true)
        setTabBarHidden(false, animated: true)
        if let selection, let tab = tab(forIdentifier: selection) {
            selectedTab = tab
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Listener.shared.onLevel = { [dictation] in dictation.hear($0, recorded: $1) }
    }

    override func updateProperties() {
        super.updateProperties()
        let shown = LaunchOptions.dictation ?? Listener.shared.shown
        if let shown { dictation.show(shown) }
        guard (shown != nil) != (bottomAccessory != nil) else { return }
        setBottomAccessory(shown == nil ? nil : accessory, animated: viewIfLoaded?.window != nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if LaunchOptions.dictation == .listening { LaunchOptions.speak(into: dictation) }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let narrow = traitCollection.userInterfaceIdiom == .pad && view.bounds.width < Arrangement.wide
        guard narrow != traitOverrides.contains(UITraitHorizontalSizeClass.self) else { return }
        if narrow {
            traitOverrides.horizontalSizeClass = .compact
        } else {
            traitOverrides.remove(UITraitHorizontalSizeClass.self)
        }
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        AppOpening.shared.sceneConnects(options)
        let window = UIWindow(windowScene: scene)
        #if STAGE
            if let (_, stage) = Stage.requested {
                stage.prepare()
                window.overrideUserInterfaceStyle = LaunchOptions.appearance ?? .unspecified
                window.rootViewController = StageViewController(stage)
                window.makeKeyAndVisible()
                self.window = window
                return
            }
        #endif
        LaunchOptions.resetSettingsIfAsked()
        LaunchOptions.applySettings()
        LaunchOptions.applyLook()
        LaunchOptions.applySnippets()
        AppStyle.applyTitles()
        VoiceProbe.runIfAsked(then: Probe.end)
        RankingProbe.runIfAsked()
        JudgeProbe.runIfAsked()
        let items: [UITab] = [
            UITab(
                title: LabL10n.text("Niv"), image: UIImage(systemName: "house"),
                identifier: Router.Destination.home.rawValue
            ) {
                _ in HomeViewController()
            },
            UITab(
                title: LabL10n.text("Transcripts"), image: UIImage(systemName: "waveform"),
                identifier: Router.Destination.transcripts.rawValue
            ) { _ in
                Self.hosting(TranscriptsPage())
            },
            UITab(
                title: LabL10n.text("Clipboard"), image: UIImage(systemName: "list.clipboard"),
                identifier: Router.Destination.clipboard.rawValue
            ) { _ in
                Self.hosting(ClipboardPage())
            },
            UITab(
                title: LabL10n.text("Stats"), image: UIImage(systemName: "chart.bar.xaxis"),
                identifier: Router.Destination.stats.rawValue
            ) { _ in
                Self.hosting(StatsPage())
            },
            UITab(
                title: LabL10n.text("Settings"), image: UIImage(systemName: "gearshape"),
                identifier: Router.Destination.settings.rawValue
            ) { _ in
                Self.hosting(SettingsPage())
            },
        ]
        for tab in items {
            switch tab.identifier {
            case Router.Destination.home.rawValue:
                tab.preferredPlacement = .fixed
            case Router.Destination.settings.rawValue:
                tab.preferredPlacement = .pinned
            default:
                tab.preferredPlacement = .default
            }
            tab.allowsHiding = false
            tab.isHiddenByDefault = false
        }
        let tabs = Tabs()
        tabs.configure(items)
        Router.shared.tabs = tabs
        LaunchOptions.route()
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        self.window = window
        open(options.urlContexts)
    }

    private static func hosting(_ view: some View) -> UIViewController {
        let controller = UIHostingController(rootView: view.readsWindow())
        controller.view.backgroundColor = AppStyle.page
        return controller
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        NivCloudRegistration.shared.sync()
        let photos = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let allowed = photos == .authorized || photos == .limited
        if Dictation.photosAllowed != allowed {
            Dictation.photosAllowed = allowed
            Dictation.send(.photos)
        }
        UpdateToast.show(in: window)
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        open(contexts)
    }

    private func open(_ contexts: Set<UIOpenURLContext>) {
        if let source = contexts.lazy.compactMap({ Source(link: $0.url) }).first { return offer(source) }
        if let added = contexts.lazy.compactMap({ ChatAccount(link: $0.url) }).first { return offer(added) }
        if let computer = contexts.lazy.compactMap({ Computer(link: $0.url) }).first {
            Computers.shared.add(computer)
            Router.shared.statsComputer = computer.name
            return Router.shared.show(.stats)
        }
        if contexts.contains(where: { $0.url == AppLink.settings }) { return AppStatus.openPasteSetting() }
        if let edit = contexts.lazy.compactMap({ EditLink($0.url) }).first { return Router.shared.show(edit) }
        if contexts.contains(where: { $0.url == AppLink.media }) {
            return Router.shared.show(.settings, settings: .media)
        }
        if contexts.contains(where: { $0.url == AppLink.keyboard }) { return Router.shared.show(.settings) }
        if contexts.contains(where: { $0.url == AppLink.appearance }) {
            return Router.shared.show(.settings, settings: .appearance)
        }
        if contexts.contains(where: { $0.url == AppLink.mic }) {
            guard SettingsStore.voiceEnabled else { return Router.shared.show(.settings, settings: .extensions) }
            Router.shared.show(.home)
            Task { try? await Listener.shared.turnMicOn() }
            return
        }
        if let photos = contexts.lazy.compactMap({ AppLink.Photos($0.url) }).first {
            Task { await allowPhotos(back: photos.back) }
            return
        }
        guard let request = contexts.lazy.compactMap({ Dictation.Request($0.url) }).first else { return }
        guard SettingsStore.voiceEnabled else { return Router.shared.show(.settings, settings: .extensions) }
        let fromSelf = request.host == Bundle.main.bundleIdentifier
        Task { await listen(thenOpen: fromSelf ? nil : request.host, localeIdentifier: request.localeIdentifier) }
    }

    /// Starts listening while iikb is in front, for a tap the keyboard couldn't hear or write itself, then reopens the app
    /// you were typing in. Dictating in iikb's own field it stays put: iOS quits an app that opens itself, and the quit throws
    /// away a Parakeet still getting ready.
    private func listen(thenOpen host: String?, localeIdentifier: String?) async {
        let asked = Date.now
        await Listener.shared.start(localeIdentifier: localeIdentifier)
        guard Listener.shared.isListening else {
            return HostApp.log.notice(
                "not listening after \(Date.now.timeIntervalSince(asked), format: .fixed(precision: 2))s")
        }
        let opened = if let host { await HostApp.open(host) } else { false }
        HostApp.log.notice(
            "back to \(host ?? "none", privacy: .public) \(opened ? "opened" : "failed", privacy: .public) after \(Date.now.timeIntervalSince(asked), format: .fixed(precision: 2))s"
        )
    }

    /// Asks iOS for access to the photos, which only an app in front can, for Chats on the keyboard to show them, then
    /// reopens the app you were typing in. The keyboard goes down while iOS asks, since its question squeezed above the
    /// keys hides its buttons.
    private func allowPhotos(back host: String?) async {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) != .denied else {
            // iOS asks only once: after Don't Allow, only Settings turns photos on.
            _ = await UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            return
        }
        let typing = UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.firstResponder
        typing?.resignFirstResponder()
        let answer = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        Dictation.photosAllowed = answer == .authorized || answer == .limited
        Dictation.send(.photos)
        if let host, host != Bundle.main.bundleIdentifier, await HostApp.open(host) { return }
        typing?.becomeFirstResponder()
    }

    /// A chat account's link asks before its chats open from the bar.
    private func offer(_ added: ChatAccount) {
        let alert = UIAlertController(
            title: "Add “\(added.name)”?",
            message: String(
                format: LabL10n.text(
                    "With Chats and Full Access on, you can open these chats from the keyboard menu. Messages and photos you send there go to %@."
                ), added.url.host() ?? LabL10n.text("this service")),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: LabL10n.text("Cancel"), style: .cancel))
        let add = UIAlertAction(title: LabL10n.text("Add"), style: .default) { _ in
            ChatAccountStore.add(added)
            SettingsModel.shared.reload()
        }
        alert.addAction(add)
        alert.preferredAction = add
        present(alert)
    }

    /// A source's link asks before iikb starts telling it what you type.
    private func offer(_ source: Source) {
        let alert = UIAlertController(
            title: "Add “\(source.name)”?",
            message:
                "With Allow Full Access on, iikb will send \(source.url.host() ?? "it") the text of the field you’re typing in, except passwords and codes, and show the hints it answers with above the keys.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: LabL10n.text("Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: LabL10n.text("Add"), style: .default) { _ in
                SourceStore.add(source)
                SettingsModel.shared.reload()
            })
        present(alert)
    }

    private func present(_ alert: UIAlertController) {
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        top?.present(alert, animated: true)
    }
}

extension UIView {
    /// The view being typed in, this one or one inside it.
    fileprivate var firstResponder: UIView? {
        isFirstResponder ? self : subviews.lazy.compactMap(\.firstResponder).first
    }
}
