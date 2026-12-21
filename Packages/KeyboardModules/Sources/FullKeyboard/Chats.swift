import Foundation
import KeyboardCore
import KeyboardStore
import Network

/// The chats of the extensions you added (docs/extensions.md): every extension's list, pinned chats first, and the open
/// chat's messages, which it asks for again as soon as each answer comes, so the extension holds the request until
/// they change and a reply shows the moment it's written. It stops when the panel closes. A read that fails asks
/// again when the network changes, you send, you touch the chat or the keyboard appears, never on a clock, so an
/// extension keeps its own address answering through its restarts. What you send is kept until its extension has it
/// (`UnsentStore`), and goes again whenever the keyboard appears or an extension answers.
final class Chats {
    nonisolated struct Chat: Hashable, Sendable {
        let service: ChatAccount
        let id: String
        let name: String
        let line: String?
        let pinned: Bool

        var key: String { service.id + id }

        func holds(_ message: UnsentMessage) -> Bool { message.service == service.id && message.chat == id }
    }

    nonisolated struct Message: Codable, Hashable, Sendable {
        let from: String
        let text: String
        var pending: Bool?
        /// Pending, and its chat's last try to send failed.
        var failed: Bool?
        var files: [File]?

        var mine: Bool { from == "me" }

        init(from: String, text: String, pending: Bool? = nil, files: [File]? = nil) {
            (self.from, self.text, self.pending, self.files) = (from, text, pending, files)
        }

        /// Yours on its way, its photos read from the keyboard's own copies.
        init(pending message: UnsentMessage, failed: Bool = false) {
            self.init(
                from: "me", text: message.text, pending: true,
                files: message.photos?.map {
                    File(
                        name: $0.name, url: $0.url.absoluteString, type: "image/jpeg", width: Double($0.width),
                        height: Double($0.height))
                })
            self.failed = failed ? true : nil
        }

        /// A file sent with the message, at `url` relative to the extension's address.
        struct File: Codable, Hashable, Sendable {
            let name: String
            let url: String
            var type: String?
            var width: Double?
            var height: Double?
        }
    }

    var changed: () -> Void = {}
    private(set) var list: [Chat] = []
    private(set) var open: Chat?
    /// The open chat as its extension last gave it, then what you sent that the extension doesn't have yet.
    var messages: [Message] {
        guard let open else { return [] }
        return said
            + unsent.filter { open.holds($0) }.map {
                Message(pending: $0, failed: stuck.contains($0.service + $0.chat))
            }
    }
    private var said: [Message] = []
    /// Each chat's last answer, by its extension and id, so switching back to a chat shows it at once.
    private var seen: [String: [Message]] = [:]
    private var unsent: [UnsentMessage] = []
    /// The chats, by extension and id, whose last send failed, so what waits in them shows as not sent.
    private var stuck: Set<String> = []
    /// Counts the open chat's answers, so a send knows whether one came while it was on its way.
    private var answers = 0
    /// The open chat's messages have come at least once.
    private(set) var loaded = false
    /// Every extension has answered with its chats, or failed to.
    private(set) var listed = false
    /// Why something can't be shown or sent, like an extension that doesn't answer.
    private(set) var problem: String?
    /// Counts every change, so the panel redraws only when there's one.
    private(set) var revision = 0
    private(set) var services: [ChatAccount] = []
    private var listing: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var sending: Task<Void, Never>?
    /// The open chat's last read failed, so nothing is asking for its messages.
    private var dropped = false
    private var network: Task<Void, Never>?

    func reload() {
        let current = ChatAccountStore.load()
        if current != services {
            stop(disabling: true)
            services = current
            list = []
            open = nil
            listed = false
        }
        UnsentStore.prune()
        if list.isEmpty { restore() }
        deliver()
        again()
    }

    /// Reads the open chat again if its last read failed.
    func again() {
        if dropped { pick(open) }
    }

    /// What the chats showed as the keyboard last went away: the list and each chat's last answer, so a new keyboard,
    /// as after iOS ends one, shows them at once while it asks again.
    struct Shown: Codable {
        struct Listed: Codable {
            var service: String
            var id: String
            var name: String
            var line: String?
            var pinned: Bool
        }

        var list: [Listed]
        var seen: [String: [Message]]
    }

    static let shown = StoredFile<Shown>(URL.applicationSupportDirectory.appending(path: "chats-shown.json"))

    /// Notes the list and the last 40 messages of each chat seen, as the keyboard goes away.
    func keep() {
        guard listed, !list.isEmpty else { return }
        let ids = Set(list.map(\.key))
        Self.shown.save(
            Shown(
                list: list.map {
                    .init(service: $0.service.id, id: $0.id, name: $0.name, line: $0.line, pinned: $0.pinned)
                },
                seen: seen.filter { ids.contains($0.key) }.mapValues { Array($0.suffix(40)) }))
    }

    private func restore() {
        guard let shown = Self.shown.read().value else { return }
        list = shown.list.compactMap { listed in
            services.first { $0.id == listed.service }.map {
                Chat(service: $0, id: listed.id, name: listed.name, line: listed.line, pinned: listed.pinned)
            }
        }
        guard !list.isEmpty else { return }
        listed = true
        seen.merge(shown.seen) { now, _ in now }
        report()
    }

    /// Every extension's chats, pinned first, kept on show until the new list comes; then, `opening` them (the panel
    /// rather than the menu's shelf), `kept` open again, or the first. A `kept` chat already on show opens at once.
    func start(at kept: String? = nil, opening: Bool = true) {
        stop()
        if list.isEmpty { listed = false }
        if opening {
            if let shown = list.first(where: { $0.key == kept || $0.id == kept }) {
                pick(shown)
            } else {
                open = nil
                said = []
                loaded = false
            }
        }
        listing = Task { [weak self, services] in
            var all: [Chat] = []
            var unreachable: [String] = []
            for service in services {
                guard !Task.isCancelled else { return }
                if let chats = await Self.list(service) { all += chats } else { unreachable.append(service.name) }
            }
            guard let self, !Task.isCancelled else { return }
            listing = nil
            list = all.filter(\.pinned) + all.filter { !$0.pinned }
            listed = true
            problem = unreachable.isEmpty ? nil : "Can’t reach \(unreachable.joined(separator: ", "))."
            deliver()
            if opening {
                let target = open?.key ?? kept
                pick(target == nil ? list.first : list.first { $0.key == target || $0.id == target })
            } else {
                report()
            }
        }
    }

    #if STAGE
        func stageReady(shelf: Bool) -> Bool {
            guard listing == nil, listed, problem == nil, !list.isEmpty else { return false }
            return shelf || (open != nil && answers > 0 && !messages.isEmpty)
        }
    #endif

    func pick(_ chat: Chat?) {
        reading?.cancel()
        dropped = false
        if chat != open {
            let last = chat.flatMap { seen[$0.key] }
            (said, loaded) = (last ?? [], last != nil)
        }
        open = chat
        report()
        guard let chat else { return }
        reading = Task { [weak self] in await self?.follow(chat) }
        network =
            network
            ?? Task { [weak self] in
                for await _ in NWPathMonitor() { self?.again() }
            }
    }

    func stop(disabling: Bool = false) {
        listing?.cancel()
        reading?.cancel()
        network?.cancel()
        (listing, reading, network, dropped) = (nil, nil, nil, false)
        guard disabling else { return }
        sending?.cancel()
        sending = nil
    }

    /// Keeps `text` and `photos` for the open chat, shown as pending, and sends them. False with no chat open to keep
    /// them for.
    func send(_ text: String, photos: [UnsentPhoto] = []) -> Bool {
        guard let chat = open else { return false }
        UnsentStore.add(UnsentMessage(service: chat.service.id, chat: chat.id, text: text, photos: photos))
        deliver()
        again()
        return true
    }

    /// Sends what's kept, oldest first, each to its chat's extension until the extension has it. A chat whose message
    /// can't go waits for the next send, answer or keyboard, and the other chats' go on. One the open chat's next
    /// answer hasn't shown yet stays in it as pending.
    private func deliver() {
        let kept = UnsentStore.load()
        if kept != unsent {
            unsent = kept
            report()
        }
        guard sending == nil else { return }
        sending = Task { [weak self] in
            var waiting: Set<String> = []
            while !Task.isCancelled, let self, let (next, service) = oldest(outside: waiting),
                SettingsStore.isEnabled(.chats), ChatAccountStore.load().contains(service)
            {
                let answered = answers
                let delivered = await Self.send(next, to: service)
                guard !Task.isCancelled else { return }
                guard delivered else {
                    waiting.insert(next.service + next.chat)
                    stuck.insert(next.service + next.chat)
                    problem = "Can’t reach \(service.name). What you sent is kept and goes again."
                    report()
                    continue
                }
                stuck.remove(next.service + next.chat)
                UnsentStore.remove(next)
                unsent.removeAll { $0 == next }
                if let open, open.holds(next), answers == answered {
                    said.append(Message(pending: next))
                }
                report()
            }
            guard !Task.isCancelled else { return }
            self?.sending = nil
            self?.report()
        }
    }

    /// The oldest kept message of a chat not in `waiting`, with the chat account it goes to.
    private func oldest(outside waiting: Set<String>) -> (UnsentMessage, ChatAccount)? {
        for message in unsent where !waiting.contains(message.service + message.chat) {
            if let service = services.first(where: { $0.id == message.service }) { return (message, service) }
        }
        return nil
    }

    private func follow(_ chat: Chat) async {
        var version: String?
        while !Task.isCancelled {
            let read = await Self.read(chat, after: version)
            guard !Task.isCancelled, open == chat else { return }
            guard let read else {
                problem = "Can’t reach \(chat.service.name). Tap the chat to try again."
                dropped = true
                return report()
            }
            guard read.version != version || problem != nil else { continue }
            version = read.version
            said = read.messages
            seen[chat.key] = said
            answers += 1
            loaded = true
            problem = nil
            report()
            deliver()
        }
    }

    private func report() {
        revision += 1
        changed()
    }

    nonisolated private struct Listed: Decodable {
        struct Item: Decodable {
            let id: String
            let name: String
            var line: String?
            var pinned: Bool?
        }

        let chats: [Item]
    }

    /// What a send posts: the words and the photos' JPEGs, in base64 as JSON writes `Data`.
    nonisolated private struct Sent: Encodable {
        struct Photo: Encodable {
            var type = "image/jpeg"
            let data: Data
            let width: Int
            let height: Int
        }

        let text: String
        let id: String
        let files: [Photo]?

        /// A photo whose copy is gone goes without, as the words do; one with nothing left counts as sent.
        var isEmpty: Bool { text.isEmpty && files == nil }

        init(_ message: UnsentMessage) {
            (text, id) = (message.text, message.id)
            let files = (message.photos ?? []).compactMap { photo in
                (try? Data(contentsOf: photo.url)).map {  // file: a photo to send
                    Photo(data: $0, width: photo.width, height: photo.height)
                }
            }
            self.files = files.isEmpty ? nil : files
        }
    }

    nonisolated private struct Read: Decodable {
        let version: String
        let messages: [Message]
    }

    nonisolated private static let session = URLSession(configuration: .ephemeral)

    /// Where the open chat's extension serves `file`: its address, or one under the extension's.
    func url(of file: Message.File) -> URL? {
        guard let service = open?.service else { return nil }
        if let url = URL(string: file.url), url.scheme != nil { return url }
        let base = service.url.absoluteString
        return URL(string: (base.hasSuffix("/") ? base : base + "/") + file.url)
    }

    /// A file's bytes from the open chat's extension, with its token, or a photo of yours on its way from the keyboard.
    func data(at url: URL) async -> Data? {
        guard let open else { return nil }
        if url.isFileURL {
            guard unsent.contains(where: { open.holds($0) && $0.photos?.contains(where: { $0.url == url }) == true })
            else { return nil }
            return await Self.read(url)
        }
        guard let request = Self.attachment(url, for: open.service) else { return nil }
        return await Self.data(request)
    }

    @concurrent nonisolated private static func read(_ file: URL) async -> Data? {
        try? Data(contentsOf: file)  // file: a photo to send
    }

    @concurrent nonisolated private static func data(_ request: URLRequest) async -> Data? {
        guard let (data, response) = try? await session.data(for: request),
            let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status)
        else { return nil }
        return data
    }

    nonisolated static func attachment(_ url: URL, for service: ChatAccount) -> URLRequest? {
        let base = service.url
        if url.scheme == base.scheme, url.host() == base.host(), url.port == base.port {
            return request(url, for: service)
        }
        guard url.scheme == "https", url.host() != nil else { return nil }
        return URLRequest(url: url)
    }

    nonisolated private static func request(_ url: URL, for service: ChatAccount) -> URLRequest {
        var request = URLRequest(url: url)
        if let token = service.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    @concurrent nonisolated private static func list(_ service: ChatAccount) async -> [Chat]? {
        guard let listed: Listed = await get(request(service.url, for: service)) else { return nil }
        return listed.chats.map {
            Chat(service: service, id: $0.id, name: $0.name, line: $0.line, pinned: $0.pinned == true)
        }
    }

    @concurrent nonisolated private static func read(_ chat: Chat, after version: String?) async -> Read? {
        var url = chat.service.url.appending(component: chat.id)
        if let version { url.append(queryItems: [URLQueryItem(name: "after", value: version)]) }
        return await get(request(url, for: chat.service))
    }

    @concurrent nonisolated private static func send(_ message: UnsentMessage, to service: ChatAccount) async -> Bool {
        var request = request(service.url.appending(component: message.chat), for: service)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = Sent(message)
        guard !body.isEmpty else { return true }
        request.httpBody = try? JSONEncoder().encode(body)
        guard let (_, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
    }

    @concurrent nonisolated private static func get<Answer: Decodable>(_ request: URLRequest) async -> Answer? {
        guard let (data, response) = try? await session.data(for: request),
            let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status)
        else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: data)
    }
}
