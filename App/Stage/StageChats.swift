#if STAGE
    import Foundation
    import Network

    /// A chats extension answering on this device, with scripts/chats.ts's chats, for the stage's Chats scenes
    /// (docs/extensions.md, "What iikb asks"): the list, and each chat's messages, then holding the next read, since
    /// nothing changes.
    final class StageChats {
        static let shared = StageChats()
        static let port: UInt16 = 2598
        static let url = URL(string: "http://127.0.0.1:\(port)/")!

        private var listener: NWListener?
        var listening: Bool { listener?.state == .ready }
        private var open: [NWConnection] = []

        private static let chats:
            [(id: String, name: String, line: String, pinned: Bool, messages: [[String: String]])] = [
                (
                    "notes", "Notes", "Pick up the **film** at 5", true,
                    [
                        ["from": "me", "text": "Remind me what's left for Saturday"],
                        [
                            "from": "notes",
                            "text": "Two things: pick up the **film** at 5, and send the photos to the group.",
                        ],
                        ["from": "me", "text": "And the café?"],
                        ["from": "notes", "text": "Booked for 11. It's the one on `Valencia`."],
                        ["from": "notes", "text": "Want me to set a reminder?"],
                    ]
                ),
                (
                    "design", "Design", "The new bar looks right", false,
                    [
                        ["from": "design", "text": "The new bar looks right in dark mode."],
                        ["from": "me", "text": "Nice, ship it"],
                    ]
                ),
                (
                    "trip", "Trip", "Flights are booked", false,
                    [["from": "trip", "text": "Flights are booked. *Window seats* both ways."]]
                ),
            ]

        func start() {
            guard listener == nil,
                let listener = try? NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: Self.port)!)
            else { return }
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.answer(connection) }
            }
            listener.start(queue: .main)
            self.listener = listener
        }

        private func answer(_ connection: NWConnection) {
            open.append(connection)
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                MainActor.assumeIsolated {
                    let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                    guard !target.contains("after="), let body = Self.body(for: target) else { return }
                    let head =
                        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    connection.send(
                        content: Data(head.utf8) + body,
                        completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }

        private static func body(for target: String) -> Data? {
            let path = target.split(separator: "?").first.map { $0.trimmingCharacters(in: ["/"]) } ?? ""
            let answer: Any
            if path.isEmpty {
                answer = ["chats": chats.map { ["id": $0.id, "name": $0.name, "line": $0.line, "pinned": $0.pinned] }]
            } else if let chat = chats.first(where: { $0.id == path }) {
                answer = ["version": "1", "messages": chat.messages]
            } else {
                return nil
            }
            return try? JSONSerialization.data(withJSONObject: answer)
        }
    }
#endif
