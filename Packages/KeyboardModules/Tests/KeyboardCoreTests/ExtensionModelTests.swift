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
                .closeMenu, .setDictationHost, .say(nil), .disarmLocal, .startApp, .redraw,
            ])
        #expect(voice.status.phase == .starting)
        voice.appUpdated(micIsOn: false, status: .init(), recorded: 0)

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
        #expect(voice.tap(fullAccess: true, micIsOn: true) == [.closeMenu, .setDictationHost, .finishApp, .redraw])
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

    @Test func twoRapidAppMicTapsStopEvenBeforeStartAcknowledgement() {
        var voice = VoiceInput()
        voice.appUpdated(micIsOn: true, status: .init(), recorded: 0)
        #expect(voice.tap(fullAccess: true, micIsOn: true).contains(.startApp))
        #expect(voice.status.phase == .starting)
        voice.appUpdated(micIsOn: true, status: .init(), recorded: 0)
        #expect(voice.arm(fullAccess: true, micIsOn: true).isEmpty)
        #expect(voice.tap(fullAccess: true, micIsOn: true).contains(.finishApp))
        #expect(voice.status.phase == .writing)
        // A delayed start notification must not put the key back into recording mode.
        voice.appUpdated(micIsOn: true, status: .init(listening: true), recorded: 0.2)
        #expect(voice.status.phase == .writing)
        #expect(voice.tap(fullAccess: true, micIsOn: true).contains(.finishApp))
        voice.appUpdated(micIsOn: true, status: .init(writing: [0.2]), recorded: 0.2)
        #expect(voice.status.phase == .writing)
        voice.appUpdated(micIsOn: false, status: .init(), recorded: 0)
        #expect(voice.status.phase == .off)
        #expect(voice.tap(fullAccess: true, micIsOn: false).contains(.startLocal))
    }

    @Test func aSecondTapDuringLocalTailCannotRestartCapture() {
        var voice = VoiceInput()
        voice.localUpdated(.init(isRecording: true, hears: true))
        #expect(voice.tap(fullAccess: true, micIsOn: false).contains(.stopLocal))
        voice.localUpdated(.init(writing: [2.0], isStopping: true))
        #expect(voice.status.phase == .writing)
        #expect(voice.arm(fullAccess: true, micIsOn: false).isEmpty)
        #expect(voice.tap(fullAccess: true, micIsOn: false).isEmpty)
        voice.localUpdated(.init(writing: [2.0]))
        #expect(voice.tap(fullAccess: true, micIsOn: false).contains(.startLocal))
    }
}
