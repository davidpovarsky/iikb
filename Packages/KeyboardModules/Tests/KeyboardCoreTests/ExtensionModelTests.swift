import Foundation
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

        #expect(voice.startFailed(canReturn: false) == [.say("Turn on the mic in Niv first"), .redraw])
        #expect(voice.startFailed(canReturn: true) == [.say("Turn on the mic in Niv first"), .redraw])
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

    @Test func appStopAcknowledgesWhileMicrophoneIsStillOn() {
        var voice = VoiceInput()
        voice.appUpdated(micIsOn: true, status: .init(listening: true), recorded: 2)
        #expect(voice.tap(fullAccess: true, micIsOn: true).contains(.finishApp))
        #expect(voice.awaitsAppCommand)
        voice.appUpdated(micIsOn: true, status: .init(writing: [2]), recorded: 2)
        #expect(!voice.awaitsAppCommand)
        #expect(voice.status.phase == .writing)
        voice.appUpdated(micIsOn: true, status: .init(), recorded: 0)
        #expect(voice.status.phase == .on)
        #expect(voice.tap(fullAccess: true, micIsOn: true).contains(.startApp))
    }

    @Test func previousWritingCannotAcknowledgeTheNewStop() {
        var voice = VoiceInput()
        voice.appUpdated(micIsOn: true, status: .init(writing: [3.0]), recorded: 0)
        #expect(voice.tap(fullAccess: true, micIsOn: true).contains(.startApp))
        #expect(voice.pendingAppCommand == .start)
        #expect(voice.tap(fullAccess: true, micIsOn: true).contains(.finishApp))
        #expect(voice.pendingAppCommand == .stop)
        voice.appUpdated(micIsOn: true, status: .init(writing: [3.0]), recorded: 0)
        #expect(voice.pendingAppCommand == .stop)
        voice.appUpdated(micIsOn: true, status: .init(), recorded: 0)
        #expect(voice.pendingAppCommand == .stop)
        voice.appUpdated(micIsOn: true, status: .init(listening: true), recorded: 0.1)
        #expect(voice.status.phase == .writing)
        voice.appUpdated(micIsOn: true, status: .init(writing: [0.1]), recorded: 0.1)
        #expect(voice.pendingAppCommand == nil)
        voice.appUpdated(micIsOn: false, status: .init(), recorded: 0)
        #expect(voice.status.phase == .off)
    }

    @Test func unacknowledgedMicCommandEndsWithoutOpeningAnApp() {
        var voice = VoiceInput()
        voice.appUpdated(micIsOn: true, status: .init(), recorded: 0)
        #expect(voice.tap(fullAccess: true, micIsOn: true).contains(.startApp))
        #expect(voice.awaitsAppCommand)
        let timeout = voice.appCommandTimedOut()
        #expect(timeout.contains(.cancelApp))
        #expect(!timeout.contains(.openApp))
        #expect(!voice.awaitsAppCommand)
        #expect(voice.status.phase == .on)
        #expect(voice.appCommandTimedOut().isEmpty)
        #expect(!voice.startFailed(canReturn: true).contains(.openApp))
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

    @Test func dictationLocaleFollowsTheSelectedLayoutRatherThanLanguageOrder() {
        var settings = KeyboardSettings()
        settings.languages = [.english, .hebrew]
        settings.layout = LetterLayout.hebrew.id
        #expect(settings.dictationLocale == "he_IL")
        let recordedLocale = settings.dictationLocale
        settings.layout = LetterLayout.qwerty.id
        #expect(settings.dictationLocale == "en_US")
        #expect(recordedLocale == "he_IL")
        settings.languages = [.hebrew, .english]
        #expect(settings.dictationLocale == "en_US")
        settings.layout = nil
        #expect(settings.dictationLocale == "he_IL")
        settings.languages = [.french]
        #expect(settings.dictationLocale == "fr_FR")
    }

    @Test func hebrewSpeechIsInsertedAndTrackedAfterSwitchingToEnglish() {
        let doc = LineDocument()
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew, .english]
        engine.settings.layout = LetterLayout.hebrew.id
        let heard = "שלום היום אני בודק את המקלדת בעברית"
        engine.settings.layout = LetterLayout.qwerty.id
        engine.write(.dictated(heard, plain: heard, id: "he-speech", localeIdentifier: "he_IL"), in: doc)
        #expect(doc.text == heard)
        engine.leaveField()
        #expect(engine.takeDictations().map(\.id) == ["he-speech"])
    }

    @Test func aHebrewDictationDoesNotApplyEnglishCleanupToMixedWords() {
        let doc = LineDocument()
        var engine = TypingEngine()
        engine.settings.languages = [.english, .hebrew]
        let phrase = "אני רוצה לשמור את One Two Three ו-OpenAI בדיוק."
        engine.write(.dictated(phrase, plain: phrase, id: "mixed", localeIdentifier: "he_IL"), in: doc)
        #expect(doc.text == phrase)
        engine.write(.dictated("שלום", plain: "שלום", id: "he2", localeIdentifier: "he_IL"), in: doc)
        #expect(doc.text == phrase + " שלום")
    }

    @Test func legacyDictationEventsStillDecodeWithoutLocale() throws {
        let event = KeyboardEvent.dictated("Hello", plain: "Hello", id: "legacy")
        let encoded = try JSONEncoder().encode(event)
        #expect(try JSONDecoder().decode(KeyboardEvent.self, from: encoded) == event)
        let old = Data(#"{"dictated":{"_0":"Hello","plain":"Hello","id":"legacy"}}"#.utf8)
        #expect(try JSONDecoder().decode(KeyboardEvent.self, from: old) == event)
        let he = KeyboardEvent.dictated("שלום", plain: "שלום", id: "he", localeIdentifier: "he_IL")
        #expect(try JSONDecoder().decode(KeyboardEvent.self, from: JSONEncoder().encode(he)) == he)
    }
}
