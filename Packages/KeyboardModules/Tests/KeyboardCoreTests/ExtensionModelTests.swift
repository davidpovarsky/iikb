import KeyboardCore
import Testing

struct ExtensionModelTests {
    @Test func settingsEnablesAllExtensionsByDefault() {
        #expect(KeyboardSettings().extensions == Set(ExtensionID.allCases))
        #expect(ExtensionID.allCases == [.voice, .chats, .clipboard, .gifs, .snippets])
    }

    @Test func panelOwnersMatchExtensions() {
        #expect(Panel.transcripts.owner == .voice)
        #expect(Panel.chats.owner == .chats)
        #expect(Panel.clipboard.owner == .clipboard)
        #expect(Panel.gif.owner == .gifs)
        #expect(Panel.snippets.owner == .snippets)
        #expect(Panel.quicklinks.owner == .snippets)
        #expect(Panel.form.owner == .snippets)
        #expect(Panel.emoji.owner == nil)
        #expect(Panel.textStyles.owner == nil)
        #expect(Panel.changeCase.owner == nil)
    }

    @Test func typingEngineStripsTranscriptIDInPrivateFields() {
        let publicDoc = LineDocument()
        var publicEngine = TypingEngine(traits: InputTraits(isPrivate: false))
        publicEngine.write(.dictated("hello", plain: "hello", id: "t-public"), in: publicDoc)
        #expect(publicDoc.text == "Hello")
        publicEngine.leaveField()
        #expect(publicEngine.takeDictations().map(\.id) == ["t-public"])

        let privateDoc = LineDocument()
        var privateEngine = TypingEngine(traits: InputTraits(isPrivate: true))
        privateEngine.write(.dictated("secret", plain: "secret", id: "t-private"), in: privateDoc)
        #expect(privateDoc.text == "Secret")
        privateEngine.leaveField()
        #expect(privateEngine.takeDictations().isEmpty)
    }

    @Test func typingEngineWritesPlainText() {
        let doc = LineDocument()
        var engine = TypingEngine()
        engine.write(.text("copied clip"), in: doc)
        #expect(doc.text == "copied clip")
    }

    @Test func onlyLeavingAKnownDestinationInvalidatesDictation() {
        var voice = VoiceInput()
        voice.appUpdated(micIsOn: true, status: .init(listening: true), recorded: 1)
        let attached = voice.move(to: "host")
        let unchanged = voice.move(to: "host")
        let opening = voice.move(to: nil)
        let firstChat = voice.move(to: "host/one")
        let nextChat = voice.move(to: "host/two")
        let disabled = voice.move(to: "host")
        let returned = voice.move(to: "host")
        #expect(!attached && !unchanged && !firstChat && !returned)
        #expect(opening && nextChat && disabled)
    }

    @Test func voiceInputTapAndArmDecisions() {
        var voice = VoiceInput()

        #expect(
            voice.tap(fullAccess: false, micIsOn: false) == [
                .say("Voice needs Allow Full Access in Settings › Apps › iikb › Keyboards"),
                .redraw,
            ])

        #expect(voice.arm(fullAccess: false, micIsOn: false) == [])
        #expect(voice.arm(fullAccess: true, micIsOn: true) == [])
        #expect(voice.arm(fullAccess: true, micIsOn: false) == [.armLocal])
        #expect(voice.disarm() == [.disarmLocal])

        #expect(
            voice.tap(fullAccess: true, micIsOn: false) == [
                .closeMenu, .setDictationHost, .say(nil), .startLocal, .redraw,
            ])
        #expect(
            voice.tap(fullAccess: true, micIsOn: true) == [
                .closeMenu, .setDictationHost, .say(nil), .disarmLocal, .startApp,
            ])
        #expect(voice.status.phase == .on)

        voice.localUpdated(.init(isRecording: true, hears: false))
        #expect(voice.status.phase == .starting)
        #expect(voice.arm(fullAccess: true, micIsOn: false) == [])
        #expect(voice.tap(fullAccess: true, micIsOn: false) == [.closeMenu, .setDictationHost, .stopLocal])
        #expect(voice.cancel() == [.cancelLocal])

        voice.localUpdated(.init(isRecording: true, hears: true))
        #expect(voice.status.phase == .listening)

        voice.localUpdated(.init())
        voice.appUpdated(
            micIsOn: true, status: .init(listening: true, writing: [2.0], waiting: "Loading"), recorded: 3.5)
        #expect(voice.status == InputStatus(phase: .listening, recorded: 3.5, writing: [2.0], waiting: "Loading"))
        #expect(voice.tap(fullAccess: true, micIsOn: true) == [.closeMenu, .setDictationHost, .finishApp])
        #expect(voice.cancel() == [.cancelApp])

        voice.appUpdated(
            micIsOn: false, status: .init(listening: true, writing: [2.0], waiting: "Loading"), recorded: 0)
        #expect(voice.status == InputStatus(phase: .off, recorded: 0, writing: [], waiting: nil))
    }

    @Test func voiceInputStartFailureAndWritingStatus() {
        var voice = VoiceInput()
        voice.localUpdated(.init(writing: [4.0], waiting: "Model loading…"))
        #expect(voice.status == InputStatus(phase: .writing, recorded: 0, writing: [4.0], waiting: "Model loading…"))
        #expect(voice.hasActiveDictation)

        #expect(voice.startFailed(canReturn: false) == [.say("Turn on the mic in iikb first"), .redraw])
        #expect(voice.startFailed(canReturn: true) == [.redraw, .openApp])
    }
}
