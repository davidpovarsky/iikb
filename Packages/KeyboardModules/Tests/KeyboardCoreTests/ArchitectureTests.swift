import Foundation
import Testing

struct ArchitectureTests {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardized

    @Test func coreImportsNothing() throws {
        let sources = Self.files(in: "Packages/KeyboardModules/Sources/KeyboardCore").filter {
            $0.pathExtension == "swift"
        }
        #expect(sources.count > 20)
        for file in sources {
            let imports = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter {
                $0.hasPrefix("import ")
            }
            #expect(imports.isEmpty, "\(file.lastPathComponent): \(imports)")
        }
    }

    @Test func everyTimerIsOneAgentsAllows() throws {
        let waits = [
            "asyncAfter", "afterDelay", "Timer.", "Timer(", ".sleep(", "usleep(", "makeTimerSource", "timeoutInterval",
            "timeout:",
        ]
        let timers = [
            "key repeat", "long-press", "source answer", "Keep Mic On", "stop waits for quiet", "probe",
            "a stalled dictation", "a lost touch-up", "a hang watchdog",
            // The app's one-second drawing after installing ends by itself, and leaves after 6 s whatever happens.
            "the opening",
        ]
        let sources = ["App", "Keyboard", "web/Sources", "Packages/KeyboardModules/Sources", "Packages/Voice/Sources"]
            .flatMap(Self.files).filter { $0.pathExtension == "swift" }
        #expect(sources.count > 100)
        for file in sources {
            let lines = try Self.lines(of: file)
            for (number, line) in lines.enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//"), waits.contains(where: code.contains) else { continue }
                let place = "\(Self.relative(file)):\(number + 1)"
                guard let which = Self.marker("timer", at: number, in: lines) else {
                    Issue.record(
                        "\(place) waits on a clock. iikb follows real events (a Darwin notification, the recording's end, textDidChange); a timer is only for what is timed by nature or a backup for an event that can be missed (AGENTS.md › Rules). Mark the line, or the line above it, with `// timer: <which>`, one of: \(timers.joined(separator: ", ")), or add a new one to this list with its reason."
                    )
                    continue
                }
                #expect(
                    timers.contains(where: which.hasPrefix),
                    "\(place) marks `// timer: \(which)`, which this list doesn't have; use one of: \(timers.joined(separator: ", ")), or add it here with its reason."
                )
            }
        }
    }

    /// From the background iOS refuses to start a stopped microphone, so a restart iikb chooses there turned his
    /// microphone off after each dictation (Duo, Nov 6). Only iOS's own stops, or a function that checks iikb is in front,
    /// may start it again.
    @Test func theMicrophoneRestartsByChoiceOnlyInFront() throws {
        let reasons = ["iOS stopped it", "a picked microphone came or went", "in front"]
        var restarts = 0
        for file in ["App", "Packages/Voice/Sources"].flatMap(Self.files).filter({ $0.pathExtension == "swift" }) {
            let lines = try Self.lines(of: file)
            for (number, line) in lines.enumerated()
            where line.contains("restart(") && !line.contains("func restart(")
                && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
            {
                restarts += 1
                let place = "\(Self.relative(file)):\(number + 1)"
                guard let marker = Self.marker("restart", at: number, in: lines),
                    let reason = reasons.first(where: marker.hasPrefix)
                else {
                    Issue.record(
                        "\(place) restarts the microphone without saying why; mark it, or the line above it, `// restart: <why>`, one of: \(reasons.joined(separator: ", "))."
                    )
                    continue
                }
                guard reason == "in front" else { continue }
                let body = lines[..<number].reversed().prefix { !$0.contains("func ") }
                #expect(
                    body.contains { $0.contains("inFront") },
                    "\(place) restarts the microphone by choice in a function that doesn't check `Microphone.inFront` first."
                )
            }
        }
        #expect(restarts >= 4)
    }

    /// A probe's launch is the iikb the keyboard dictates into, so quitting it while the microphone is on turned it off.
    @Test func onlyAFinishedProbeQuits() throws {
        for file in ["App", "Packages/Voice/Sources"].flatMap(Self.files).filter({ $0.pathExtension == "swift" }) {
            let lines = try Self.lines(of: file)
            for (number, line) in lines.enumerated()
            where line.contains("exit(") && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                #expect(
                    Self.marker("exit", at: number, in: lines) == "a probe's launch is done"
                        && file.lastPathComponent == "AppDelegate.swift",
                    "\(Self.relative(file)):\(number + 1) quits iikb; a probe ends with `Probe.end()`, which stays while the microphone is on."
                )
            }
        }
    }

    @Test func keptDataGoesThroughStoredFile() throws {
        let direct = [
            "Data(contentsOf:", "NSData(contentsOf:", "String(contentsOf:", "String(contentsOfFile:", ".write(to:",
            ".write(toFile:",
            "FileHandle(forWritingTo:", "FileHandle(forUpdating", "FileHandle(forReadingFrom:", "createFile(atPath:",
            "contents(atPath:",
            "AVAudioFile(forWriting:", "O_CREAT",
        ]
        let sources = ["App", "Packages/KeyboardModules/Sources", "Packages/Voice/Sources"].flatMap(Self.files).filter {
            $0.pathExtension == "swift" && $0.lastPathComponent != "StoredFile.swift"
        }
        #expect(sources.count > 100)
        for file in sources {
            let lines = try Self.lines(of: file)
            for (number, line) in lines.enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//"), direct.contains(where: code.contains) else { continue }
                if Self.marker("file", at: number, in: lines)?.trimmingCharacters(in: .whitespaces).isEmpty != false {
                    Issue.record(
                        "\(Self.relative(file)):\(number + 1) reads or writes a file directly. Kept data goes through StoredFile (KeyboardStore/StoredFile.swift), which never saves over a file it couldn't read; if this isn't kept data, mark the line, or the line above it, `// file: <what it is>`."
                    )
                }
            }
        }
    }

    @Test func agentsNamesOnlyCodeThatExists() throws {
        let files = Self.files(in: ".")
        var words = Set(files.map { $0.deletingPathExtension().lastPathComponent })
        for file in files where file.pathExtension != "md" {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let code =
                file.pathExtension == "swift"
                ? text.split(separator: "\n").map { $0.split(separator: "//", maxSplits: 1).first ?? "" }.joined(
                    separator: " ") : text
            words.formUnion(code.split { !($0.isLetter || $0.isNumber || $0 == "_") }.map(String.init))
        }
        let docs = files.filter { $0.lastPathComponent == "AGENTS.md" }
        #expect(docs.count > 5)
        for doc in docs {
            let agents = try String(contentsOf: doc, encoding: .utf8)
            for quoted in agents.split(separator: "`").enumerated().filter({ $0.offset % 2 == 1 }).map(\.element) {
                let name = quoted.split(separator: "(").first ?? quoted
                let parts = name.split(separator: ".", omittingEmptySubsequences: false)
                guard
                    parts.allSatisfy({
                        $0.first.map { $0.isLetter || $0 == "_" } == true
                            && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
                    }),
                    parts.count == 1 || parts[0].first!.isUppercase
                else { continue }
                let stale = parts.contains { !words.contains(String($0)) }
                #expect(
                    !stale,
                    "\(Self.relative(doc)) names `\(quoted)`, which no code declares or uses; rename it to what replaced it or drop it."
                )
            }
        }
    }

    /// Controls leaves KeyboardStore out, so it spells the app's names for the microphone itself.
    @Test func controlsSpellsTheAppsMicNames() throws {
        let control = try String(contentsOf: Self.root.appending(path: "Controls/MicControl.swift"), encoding: .utf8)
        let store = try ["Dictation.swift", "AppLink.swift"].map {
            try String(
                contentsOf: Self.root.appending(path: "Packages/KeyboardModules/Sources/KeyboardStore/\($0)"),
                encoding: .utf8)
        }.joined()
        let project = try String(contentsOf: Self.root.appending(path: "project.yml"), encoding: .utf8)
        let prefix = try #require(
            project.split(separator: "\n").first {
                $0.trimmingCharacters(in: .whitespaces).hasPrefix("bundleIdPrefix:")
            }
        ).split(separator: ":")[1].trimmingCharacters(in: .whitespaces)
        let schemeRow = try #require(
            project.split(separator: "\n").first {
                $0.trimmingCharacters(in: .whitespaces).hasPrefix("CFBundleURLSchemes:")
            })
        let scheme = schemeRow.split(separator: "[").last!.split(separator: "]").first!
        for name in [
            "\"" + prefix + ".dictation.micoff\"", "\"" + prefix + ".mic\"", "\"mic.lock\"", "\"" + scheme + "://mic\"",
        ] {
            #expect(
                store.contains(name),
                "KeyboardStore no longer has \(name); spell the new name the same in Controls/MicControl.swift and here."
            )
            #expect(
                control.contains(name),
                "Controls/MicControl.swift doesn't spell \(name) as KeyboardStore does, so iikb Mic would miss the app."
            )
        }
    }

    /// iOS tears a keyboard's text proxy down when its app goes to the background, not always with word to the keyboard,
    /// and reading it then crashes. Sources', chats' and rankings' answers draw after that (Nov 4, 10 and 11), so only
    /// UIKit's calls in and taps read the proxy, and drawing reads what they kept (`hostField`).
    @Test func onlyUIKitsCallsReadTheTextProxy() throws {
        let readers = ["syncWithDocument", "selection", "hostDocument"]
        let folder = "Packages/KeyboardModules/Sources/FullKeyboard"
        for file in Self.files(in: folder) where file.pathExtension == "swift" {
            let lines = try Self.lines(of: file)
            for (number, line) in lines.enumerated()
            where line.contains("textDocumentProxy") && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                let declaration = lines[...number].reversed().lazy.compactMap { line in
                    ["func ", " var "].lazy.compactMap { line.range(of: $0) }.first.map {
                        line[$0.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                    }
                }.first
                #expect(
                    declaration.map { readers.contains(String($0)) } == true,
                    "\(Self.relative(file)):\(number + 1) reads textDocumentProxy in `\(declaration ?? "")`, which a late answer can reach after iOS tore the proxy down. Read what it needs in syncWithDocument into `hostField`, and draw from that."
                )
            }
        }
    }

    @Test func fullKeyboardViewControllerRoutesVoiceAndChatsThroughExtensions() throws {
        let file = Self.root.appending(
            path: "Packages/KeyboardModules/Sources/FullKeyboard/FullKeyboardViewController.swift")
        let lines = try Self.lines(of: file)
        for (number, line) in lines.enumerated() {
            let code = line.split(separator: "//", maxSplits: 1).first ?? ""
            for forbidden in [
                "voice.", "Dictation.", ".chats", "Chats(", "ChatPanel", "ChatShelf", "ChatPhotos", "ChatSeen",
                "KeptChat", "observePhotos", "onChat",
            ] where code.contains(forbidden) {
                Issue.record(
                    "\(Self.relative(file)):\(number + 1) references `\(forbidden)`. Route input through `InputControl`, panel documents through `DocumentPanel`, and lifecycle events through `KeyboardMoment`."
                )
            }
        }
    }

    @Test func noConflictMarkers() {
        for file in Self.files(in: ".") {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where ["<<<<<<<", "|||||||", ">>>>>>>"].contains(where: { line == $0 || line.hasPrefix($0 + " ") }) {
                Issue.record(
                    "\(Self.relative(file)):\(number + 1) is a merge conflict marker; keep the side that's right, merge the two, and delete the markers."
                )
            }
        }
    }

    static func files(in folder: String) -> [URL] {
        let skipped: Set = [
            ".git", "build", ".build", ".swiftpm", "DerivedData", "node_modules", "dist", "raw", "xtool", ".scratch",
            ".vercel",
        ]
        guard
            let walk = FileManager.default.enumerator(
                at: root.appending(path: folder), includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
        else { return [] }
        var files: [URL] = []
        for case let url as URL in walk {
            if skipped.contains(url.lastPathComponent)
                || url.lastPathComponent == "worktrees"
                    && url.deletingLastPathComponent().lastPathComponent == ".claude"
            {
                walk.skipDescendants()
                continue
            }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true, values?.fileSize ?? 0 < 2_000_000 { files.append(url) }
        }
        return files
    }

    static func lines(of file: URL) throws -> [Substring] {
        try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
    }

    /// A marker such as `// file: <what>` ends its line or is the whole line above it, where formatting leaves it.
    static func marker(_ name: String, at number: Int, in lines: [Substring]) -> Substring? {
        let tag = "// \(name): "
        if let found = lines[number].range(of: tag) { return lines[number][found.upperBound...] }
        let above = number > 0 ? lines[number - 1].drop { $0 == " " } : ""
        return above.hasPrefix(tag) ? above.dropFirst(tag.count) : nil
    }

    static func relative(_ file: URL) -> String {
        String(file.standardized.path(percentEncoded: false).dropFirst(root.path(percentEncoded: false).count))
    }
}
