import Foundation

/// Links into iikb's app.
public enum AppLink {
    /// Opens Settings › Apps › iikb, where Full Access (under Keyboards) and Paste from Other Apps are.
    public static let settings = URL(string: "niv://settings")!
    /// Opens iikb's app on its keyboard settings.
    public static let keyboard = URL(string: "niv://keyboard")!
    /// Opens iikb's app on its Appearance settings, from the keyboard menu's Theme and Stop Animation.
    public static let appearance = URL(string: "niv://keyboard/appearance")!
    public static let media = URL(string: "niv://keyboard/media")!
    /// Opens iikb with its microphone on, from Control Center's iikb Mic.
    public static let mic = URL(string: "niv://mic")!
    /// Opens iikb's Snippets settings, on the snippet with `id` when there is one, as holding one in the keyboard's Edit
    /// does.
    public static func snippets(_ id: String? = nil) -> URL {
        URL(string: "niv://snippets" + (id.map { "/" + $0 } ?? ""))!
    }
    /// Opens iikb's Quicklinks settings, on the quicklink with `id` when there is one.
    public static func quicklinks(_ id: String? = nil) -> URL {
        URL(string: "niv://quicklinks" + (id.map { "/" + $0 } ?? ""))!
    }

    /// Opens iikb to ask iOS for access to your photos, which the keyboard's Chats shares, then reopens `back`, the app
    /// you were typing in.
    public struct Photos: Equatable, Sendable {
        public var back: String?

        public init(back: String?) {
            self.back = back
        }

        public init?(_ link: URL) {
            guard ["niv", "hanlin-iikb", "iikb"].contains(link.scheme ?? ""), link.host() == "photos" else {
                return nil
            }
            back =
                URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "back" }?.value
        }

        public var url: URL {
            let link = URL(string: "niv://photos")!
            return back.map { link.appending(queryItems: [URLQueryItem(name: "back", value: $0)]) } ?? link
        }
    }
}
