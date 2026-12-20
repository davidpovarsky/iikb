import KeyboardStore
import SwiftUI
import UIKit

/// What iOS keeps for iikb in Settings › Apps › iikb, read again whenever iikb comes forward, as it does when you come back
/// from Settings.
@Observable final class AppStatus {
    static let shared = AppStatus()

    private(set) var isAdded = false
    private(set) var fullAccess = false
    private(set) var pasteAllowed = false
    private(set) var accessObserved = false
    private(set) var groupAvailable = AppGroup.library != nil
    private(set) var keyboardObserved = false
    private(set) var keyboardRegistered = false
    private var accessToken: Int32?

    var isSetUp: Bool { isAdded && fullAccess && pasteAllowed && groupAvailable }

    #if !APP_STORE
        private let clipboard = ClipboardStore()
    #endif

    private init() {
        #if !APP_STORE
            clipboard.onChange = { [weak self] in self?.readPaste() }
        #endif
        refresh()
        accessToken = KeyboardAccessReport.observe { [weak self] in self?.refresh() }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { AppStatus.shared.refresh() }
        }
    }

    func refresh() {
        let entries = UserDefaults.standard.array(forKey: "AppleKeyboards") as? [String] ?? []
        let ids = Self.installedKeyboardIdentifiers()
        let registered = ids.contains { id in
            entries.contains { $0 == id || $0.hasPrefix(id + ";") || $0.hasPrefix(id + "@") }
        }
        let observed = KeyboardAccessReport.latest()
        keyboardObserved = observed != nil
        keyboardRegistered = registered
        isAdded = registered || keyboardObserved
        groupAvailable = AppGroup.library != nil && (observed?.fullAccess != true || observed?.groupAvailable == true)
        NivSupport.shared.readiness(available: groupAvailable && isAdded)
        #if APP_STORE
            // The host cannot query another process's TCC permissions via public APIs.
            // Display only what our extension actually observed, including independent paste evidence.
            accessObserved = observed != nil
            fullAccess = observed?.fullAccess == true
            pasteAllowed = fullAccess && observed?.pasteObserved == true
        #else
            accessObserved = true
            fullAccess = Self.allowed("kTCCServiceKeyboardNetwork")
            readPaste()
            clipboard.reload()
        #endif
    }

    #if !APP_STORE
        /// TCC grants the app Paste from Other Apps at Ask as at Allow, since the app itself can ask; the keyboard can't,
        /// so at Ask iOS refuses its reads, which the clipboard history keeps (`ClipboardStore.refused`).
        private func readPaste() {
            pasteAllowed = Self.allowed("kTCCServicePasteboard") && !clipboard.refused
        }

        /// Asks TCC, where iOS keeps privacy switches, through its private `TCCAccessPreflight`. iOS files the keyboard's Full
        /// Access under the app.
        private static func allowed(_ service: String) -> Bool {
            typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
            guard let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY),
                let preflight = dlsym(tcc, "TCCAccessPreflight")
            else { return false }
            return unsafeBitCast(preflight, to: Preflight.self)(service as CFString, nil) == 0
        }
    #endif

    private static func installedKeyboardIdentifiers() -> [String] {
        guard let folder = Bundle.main.builtInPlugInsURL else { return [] }
        // file: installed extension bundles (their actual identifiers may change on re-signing)
        let bundles = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return bundles.compactMap { url in
            guard let bundle = Bundle(url: url),
                let extensionInfo = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
                extensionInfo["NSExtensionPointIdentifier"] as? String == "com.apple.keyboard-service"
            else { return nil }
            return bundle.bundleIdentifier
        }
    }

    static func openSettings() {
        UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
    }

    /// iOS lists Paste from Other Apps under Settings › Apps › iikb only once the app itself has asked to paste; the
    /// keyboard's reads are refused without asking, so a fresh install never shows it. Reading the clipboard here asks.
    static func openPasteSetting() {
        #if APP_STORE
            if !shared.pasteAllowed { _ = UIPasteboard.general.string }
        #else
            if !allowed("kTCCServicePasteboard") { _ = UIPasteboard.general.string }
        #endif
        openSettings()
    }
}
