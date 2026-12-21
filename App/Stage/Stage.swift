#if STAGE
    import FullKeyboard
    import KeyboardCore
    import KeyboardStore
    import UIKit

    /// The keyboard in a named scene, drawn in the app's own window, so it can be looked at without turning it on in
    /// Settings or a UI test (`-iikbStage <scene>`, scripts/stage): the real `FullKeyboardViewController` docked under a
    /// made-up field, with made-up clipboard, transcripts, snippets and chats, taken into the scene by the steps a finger
    /// would take. Only the stage's builds have it (`STAGE`: scripts/stage's on a Mac, scripts/expo's here).
    struct Stage {
        var text = "Coffee at "
        var settings: (inout KeyboardSettings) -> Void = { _ in }
        /// What the app says its microphone is doing, held for the scene.
        var mic: Dictation.Status?
        var chats = false
        var steps: [StageStep] = []

        /// The microphone's lock, held as the app holds it while its microphone is on, for the life of the launch.
        private static var micLock: Int32?

        /// The scene `-iikbStage` names, if it's one of these.
        static var requested: (name: String, stage: Stage)? {
            guard let name = UserDefaults.standard.string(forKey: "iikbStage") else { return nil }
            return scenes.first { $0.name == name }
        }

        /// Every scene, in the order they're shot, named as scripts/parity has named its screens since before the stage.
        static let scenes: [(name: String, stage: Stage)] = [
            ("keyboard-letters", Stage()),
            ("keyboard-shift", Stage(steps: [.press(.shift)])),
            ("keyboard-caps", Stage(steps: [.press(.shift, taps: 2)])),
            ("keyboard-numbers", Stage(steps: [.press(.layer(.numbers))])),
            ("keyboard-symbols", Stage(steps: [.press(.layer(.numbers)), .press(.layer(.symbols))])),
            ("keyboard-typing", Stage(text: "", steps: [.type("Coffee at th")])),
            ("keyboard-autocorrect", Stage(text: "", steps: [.type("Coffee at teh")])),
            ("keyboard-autocorrected", Stage(text: "", steps: [.type("Coffee at teh ")])),
            (
                "keyboard-suggestions-off",
                Stage(text: "", settings: { $0.predictiveText = false }, steps: [.type("the")])
            ),
            ("keyboard-number-row", Stage(settings: { $0.numberRow = true })),
            ("keyboard-one-handed-left", Stage(settings: { $0.oneHanded = .left })),
            ("keyboard-one-handed-right", Stage(settings: { $0.oneHanded = .right })),
            ("keyboard-theme-clear", Stage(settings: { $0.theme = .clear })),
            ("keyboard-theme-physical", Stage(settings: { $0.theme = .physical })),
            ("keyboard-theme-mechanical", Stage(settings: { $0.theme = .mechanical })),
            ("keyboard-theme-classic", Stage(settings: { $0.theme = .classic })),
            ("menu", Stage(steps: [.more])),
            ("menu-end", Stage(steps: [.more, .menuEnd])),
            ("emoji", Stage(steps: [.panel(.emoji)])),
            ("emoji-keys", Stage(steps: [.panel(.emoji), .raiseKeys])),
            ("emoji-search", Stage(steps: [.panel(.emoji), .raiseKeys, .type("pizza")])),
            ("gif", Stage(steps: [.panel(.gif)])),
            ("gif-keys", Stage(steps: [.panel(.gif), .raiseKeys])),
            ("gif-search", Stage(steps: [.panel(.gif), .raiseKeys, .type("cat")])),
            ("clipboard", Stage(steps: [.panel(.clipboard)])),
            ("clipboard-keys", Stage(steps: [.panel(.clipboard), .raiseKeys])),
            ("clipboard-search", Stage(steps: [.panel(.clipboard), .raiseKeys, .type("sight")])),
            ("transcripts", Stage(steps: [.panel(.transcripts)])),
            ("transcripts-keys", Stage(steps: [.panel(.transcripts), .raiseKeys])),
            ("transcripts-search", Stage(steps: [.panel(.transcripts), .raiseKeys, .type("the")])),
            ("snippets", Stage(steps: [.panel(.snippets)])),
            ("quicklinks", Stage(steps: [.panel(.quicklinks)])),
            ("text-styles", Stage(text: "Dinner for four was 21 ", steps: [.panel(.textStyles)])),
            ("change-case", Stage(text: "Dinner for four was 21 ", steps: [.panel(.changeCase)])),
            ("panel-chat-shelf", Stage(chats: true, steps: [.more, .shelf(.chats)])),
            ("panel-chat", Stage(chats: true, steps: [.panel(.chats)])),
            ("panel-chat-keys", Stage(chats: true, steps: [.panel(.chats), .raiseKeys])),
            ("panel-chat-typing", Stage(chats: true, steps: [.panel(.chats), .raiseKeys, .type("ok")])),
            ("dictation-listening", Stage(mic: .init(listening: true), steps: Stage.voice)),
            ("dictation-writing", Stage(mic: .init(writing: [6.4]))),
            ("dictation-waiting", Stage(mic: .init(writing: [6.4, 3.1, 9.8], waiting: "Model loading…"))),
            ("dictation-record-key", Stage(settings: { $0.micKey = true })),
            (
                "extensions-off",
                Stage(settings: {
                    $0.micKey = true
                    $0.actionsInBar = true
                    $0.extensions.subtract([.voice, .chats])
                })
            ),
            (
                "dictation-record-key-listening",
                Stage(settings: { $0.micKey = true }, mic: .init(listening: true), steps: Stage.voice)
            ),
        ]

        /// Seven seconds of a voice, as `LaunchOptions.speak` gives the app's bar.
        static let voice: [StageStep] = (0..<82).map { step in
            let wave = abs(sin(Double(step) * 0.55)) * (0.6 + 0.4 * abs(sin(Double(step) * 0.13)))
            return .hear(Float(0.002 + 0.08 * wave * wave), recorded: Double(step + 1) * 0.085)
        }

        /// Apple's settings with the scene's, then any the launch arguments set (`LaunchOptions`), and the made-up
        /// things the keyboard shows, written where the keyboard reads them.
        func prepare() {
            var keyboard = KeyboardSettings()
            settings(&keyboard)
            SettingsStore.reset(to: keyboard)
            LaunchOptions.applySettings()
            LaunchOptions.applyLook()
            StageData.write(chats: chats)
            Dictation.publish(mic ?? Dictation.Status())
            if mic != nil { Self.micLock = Dictation.lockMic() }
            if mic?.listening == true { Dictation.publish(level: 0.04, recorded: 7) }
        }
    }

    /// Made-up history for the keyboard's panels, as shots/demo/make.py writes it for the app, counting back from now.
    enum StageData {
        static let copied: [(minutes: Double, text: String, pinned: Bool)] = [
            (6, "Meet at Sightglass on 7th, 4pm?", false),
            (41, "https://en.wikipedia.org/wiki/International_Typographic_Style", false),
            (110, "#FF6B00", false),
            (180, "https://www.youtube.com/watch?v=aircAruvnKk", false),
            (300, "https://github.com/swiftlang/swift/pull/80000", false),
            (1500, "oat milk\nlemons\ntwo avocados\nsourdough", false),
            (1560, "(415) 555-0132", false),
            (2900, "hello@example.com", true),
            (4400, "https://x.com/vercel/status/1985000000000000001?s=46", false),
            (8800, "The best way to get a project done faster is to start sooner.", false),
        ]

        static let said: [(minutes: Double, text: String)] = [
            (12, "On my way, grabbing coffee first, want anything?"),
            (47, "Can we push the design review to Thursday afternoon so the new screens are in?"),
            (125, "Remind me to renew the car registration before the end of the month."),
            (1500, "The flight lands at six so dinner at eight should work if the table is still free."),
            (2950, "Thanks for the notes on the draft, I'll fold them in tonight."),
        ]

        static func write(chats: Bool) {
            let now = Date.now.timeIntervalSince1970
            if let folder = ClipboardStore.shared {
                let saved = copied.reversed().map { item in
                    [
                        "content": ["text": ["_0": item.text]], "found": now - item.minutes * 60,
                        "pinned": item.pinned,
                    ] as [String: Any]
                }
                let history: [String: Any] = ["history": ["saved": saved], "seen": 0, "refused": false]
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                // file: the stage's made-up clipboard history
                try? JSONSerialization.data(withJSONObject: history).write(to: folder.appending(path: "history.json"))
            }
            UIPasteboard.general.string = copied[0].text
            TranscriptFeed.share(
                said.map {
                    TranscriptFeed.Entry(
                        id: UUID(uuid: uuid($0.text)).uuidString, date: now - $0.minutes * 60, text: $0.text)
                })
            SnippetStore.save([
                Snippet(
                    id: "demo-address", name: "Home Address", text: "221 Maple Avenue\nPortland, OR 97205",
                    keyword: "!addr", tag: "Personal"),
                Snippet(
                    id: "demo-email", name: "Email", text: "sam.rivera@example.com", keyword: "!em", tag: "Personal"),
                Snippet(
                    id: "demo-meet", name: "Meeting",
                    text:
                        "Could we meet at {argument name=\"Place\" default=\"the office\"} on {argument name=\"Day\"}? {cursor}",
                    keyword: "!meet", tag: "Work"),
                Snippet(
                    id: "demo-thanks", name: "Thanks", text: "Thank you so much, {argument name=\"Name\"}! {cursor}",
                    keyword: "!ty"),
                Snippet(id: "demo-shrug", name: "Shrug", text: "¯\\_(ツ)_/¯", keyword: "!shrug"),
            ])
            SnippetStore.save([
                Quicklink(
                    id: "demo-search", name: "Search the Web",
                    link: "https://duckduckgo.com/?q={argument name=\"Query\"}"),
                Quicklink(
                    id: "demo-wiki", name: "Wikipedia",
                    link: "https://en.wikipedia.org/w/index.php?search={argument name=\"Topic\"}"),
                Quicklink(id: "demo-weather", name: "Weather", link: "https://weather.com"),
            ])
            ChatAccountStore.save(chats ? [ChatAccount(name: "Notes", url: StageChats.url)] : [])
            if chats { StageChats.shared.start() }
        }

        /// The same id for the same text on every launch.
        private static func uuid(_ text: String) -> uuid_t {
            var bytes = [UInt8](repeating: 0, count: 16)
            for (at, byte) in text.utf8.enumerated() { bytes[at % 16] = bytes[at % 16] &* 31 &+ byte }
            return (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9],
                bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            )
        }
    }
#endif
