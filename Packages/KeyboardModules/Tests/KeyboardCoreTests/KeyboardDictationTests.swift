import Testing

@testable import KeyboardCore

struct KeyboardDictationTests {
    typealias Effect = KeyboardDictation.Effect

    static let megabyte = 1_048_576
    static let a = 1
    static let b = 2

    static func room(limit: Int, left: Int) -> KeyboardDictation.Room {
        KeyboardDictation.Room(limit: limit * megabyte, available: left * megabyte)
    }

    static let roomy = room(limit: 177, left: 100)

    static func recording(in keyboard: KeyboardDictation.Keyboard = a, seconds: Double = 2) -> KeyboardDictation {
        var dictation = KeyboardDictation()
        dictation.appeared(keyboard, in: "field")
        _ = dictation.start(keyboard, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        _ = dictation.audioRead(take, othersPlaying: false)
        dictation.opened(take, at: 0.5)
        _ = dictation.sound(take, seconds: seconds, level: 0.1, at: 1)
        return dictation
    }

    @Test func aTouchDownHearsUnseenAndATapKeepsIt() {
        var dictation = KeyboardDictation()
        let armed = dictation.arm(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        #expect(armed == [.attach(Self.a), .readAudio(take), .watch(take)])
        #expect(dictation.recording?.phase == .armed)
        #expect(!dictation.isRecording(in: Self.a))
        #expect(dictation.start(Self.a, in: "field", at: 0.2, canStart: true) == [.changed(Self.a)])
        #expect(dictation.recording?.phase == .starting)
        #expect(dictation.isRecording(in: Self.a))
        #expect(dictation.recording?.take == take)
    }

    @Test func aFingerThatLeavesOrRestsThrowsWhatItHeardAway() {
        var dictation = KeyboardDictation()
        _ = dictation.arm(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        #expect(dictation.disarm(Self.a) == [.stopCapture, .discard(take), .changed(Self.a)])
        #expect(dictation.recording == nil)

        _ = dictation.arm(Self.a, in: "field", at: 10, canStart: true)
        let resting = dictation.recording!.take
        _ = dictation.audioRead(resting, othersPlaying: false)
        dictation.opened(resting, at: 10.5)
        _ = dictation.sound(resting, seconds: 1, level: 0.1, at: 11)
        #expect(dictation.deadline(resting) == 13)
        #expect(dictation.due(resting, at: 12.9).isEmpty)
        #expect(dictation.due(resting, at: 13) == [.stopCapture, .discard(resting), .changed(Self.a)])
    }

    @Test func theMicShowsStartingUntilTheFirstSound() {
        var dictation = KeyboardDictation()
        _ = dictation.start(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        _ = dictation.audioRead(take, othersPlaying: false)
        dictation.opened(take, at: 0.4)
        #expect(!dictation.hears(in: Self.a))
        #expect(dictation.recording?.phase == .starting)
        #expect(dictation.sound(take, seconds: 0.25, level: 0.1, at: 0.6) == [.changed(Self.a)])
        #expect(dictation.hears(in: Self.a))
        #expect(dictation.recording?.phase == .recording)
        #expect(dictation.sound(take, seconds: 0.5, level: 0.1, at: 0.8).isEmpty)
    }

    @Test func aTapWhileStartingUndoesTheStart() {
        var dictation = KeyboardDictation()
        _ = dictation.start(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        #expect(dictation.stop(Self.a, at: 2) == [.stopCapture, .discard(take), .changed(Self.a)])
        #expect(dictation.recording == nil)
        #expect(dictation.writing.isEmpty)

        _ = dictation.start(Self.a, in: "field", at: 1, canStart: true)
        let opened = dictation.recording!.take
        dictation.opened(opened, at: 1.2)
        #expect(dictation.stop(Self.a, at: 2) == [.stopCapture, .changed(Self.a)])
        #expect(dictation.recording?.phase == .stopping)
        #expect(dictation.ended(opened) == [.stopCapture, .discard(opened), .changed(Self.a)])
        #expect(dictation.writing.isEmpty)
    }

    @Test func aStopWritesWhatWasHeardAndTypesIt() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        _ = dictation.stop(Self.a, at: 2)
        #expect(dictation.ended(take) == [.stopCapture, .write(take), .changed(Self.a)])
        #expect(dictation.writing(in: Self.a) == [2])
        #expect(dictation.isLive(take))
        #expect(
            dictation.written(take, .words) == [.type(take, in: Self.a), .leave(take, typed: true), .changed(Self.a)])
        #expect(!dictation.isLive(take))
    }

    @Test func dictationsAreTypedInTheOrderSaid() {
        var dictation = Self.recording()
        let first = dictation.recording!.take
        _ = dictation.ended(first)
        _ = dictation.start(Self.a, in: "field", at: 5, canStart: true)
        let second = dictation.recording!.take
        dictation.opened(second, at: 5)
        _ = dictation.sound(second, seconds: 1, level: 0.1, at: 6)
        _ = dictation.ended(second)
        #expect(dictation.written(second, .words).isEmpty)
        #expect(
            dictation.written(first, .words) == [
                .type(first, in: Self.a), .leave(first, typed: true), .changed(Self.a), .type(second, in: Self.a),
                .leave(second, typed: true), .changed(Self.a),
            ])
    }

    @Test func whatIsntTypedIsLeftForTheAppWithWhy() {
        for (outcome, notice) in [
            (KeyboardDictation.Outcome.unwritten, KeyboardDictation.Notice.notWritten), (.noWords, .noWords),
        ] {
            var dictation = Self.recording()
            let take = dictation.recording!.take
            _ = dictation.ended(take)
            #expect(
                dictation.written(take, outcome) == [
                    .leave(take, typed: false), .notice(notice, Self.a), .changed(Self.a),
                ])
        }
    }

    @Test func aDeafMicrophoneThrowsItsWebViewAway() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        _ = dictation.ended(take)
        #expect(
            dictation.written(take, .silent) == [
                .leave(take, typed: false), .letGoOfCapture, .notice(.noSound, Self.a), .changed(Self.a),
            ])
        #expect(!dictation.hasCapture)
        #expect(!dictation.canStart(micAllowed: true, canWrite: true, room: Self.room(limit: 177, left: 30)))
        #expect(dictation.canStart(micAllowed: true, canWrite: true, room: Self.room(limit: 177, left: 32)))
    }

    @Test func aCanceledDictationIsLeftForTheAppUntyped() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        #expect(dictation.cancel(Self.a) == [.stopCapture, .leave(take, typed: false), .changed(Self.a)])
        #expect(dictation.writing.isEmpty)
    }

    @Test func aTapTheKeyboardCantHearOpensTheApp() {
        var dictation = KeyboardDictation()
        #expect(dictation.start(Self.a, in: "field", at: 0, canStart: false) == [.openApp(Self.a)])
        #expect(dictation.arm(Self.a, in: "field", at: 0, canStart: false).isEmpty)
        _ = dictation.start(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        #expect(dictation.failed(take) == [.stopCapture, .discard(take), .changed(Self.a), .openApp(Self.a)])

        _ = dictation.arm(Self.a, in: "field", at: 1, canStart: true)
        let armed = dictation.recording!.take
        #expect(dictation.failed(armed) == [.stopCapture, .discard(armed), .changed(Self.a)])
    }

    @Test func aStartNeedsMoreRoomUntilThePageIsLoaded() {
        var dictation = KeyboardDictation()
        let tight = Self.room(limit: 177, left: 28)
        #expect(!dictation.canStart(micAllowed: true, canWrite: true, room: tight))
        _ = dictation.prepare(Self.a, canStart: true)
        #expect(dictation.canStart(micAllowed: true, canWrite: true, room: tight))
        #expect(!dictation.canStart(micAllowed: false, canWrite: true, room: tight))
        #expect(!dictation.canStart(micAllowed: true, canWrite: false, room: tight))
        #expect(KeyboardDictation().canStart(micAllowed: true, canWrite: true, room: .init(limit: 0, available: 0)))
    }

    @Test func otherAudioIsReadBeforeThePageStarts() {
        var dictation = KeyboardDictation()
        let effects = dictation.start(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        #expect(effects.contains(.readAudio(take)))
        #expect(!effects.contains(.startCapture(take)))
        #expect(dictation.audioRead(take, othersPlaying: true) == [.startCapture(take)])
        #expect(dictation.othersPaused)
        #expect(dictation.released().isEmpty)
        _ = dictation.stop(Self.a, at: 2)
        _ = dictation.ended(take)
        #expect(dictation.released() == [.resumeOthers])
        #expect(dictation.released().isEmpty)
    }

    @Test func audioReadForAStaleTakeStartsNothing() {
        var dictation = KeyboardDictation()
        _ = dictation.arm(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        _ = dictation.disarm(Self.a)
        #expect(dictation.audioRead(take, othersPlaying: true).isEmpty)
        #expect(!dictation.othersPaused)
    }

    @Test func nothingPlayingIsNeverAskedToResume() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        _ = dictation.ended(take)
        #expect(dictation.released().isEmpty)
    }

    @Test func quietEndsARecordingWithWhatItHeard() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        #expect(dictation.deadline(take) == 7)
        #expect(dictation.due(take, at: 6.9).isEmpty)
        #expect(dictation.due(take, at: 7) == [.stopCapture, .write(take), .changed(Self.a)])
    }

    @Test func aStartThatNeverGotTheMicrophoneSaysSo() {
        var dictation = KeyboardDictation()
        _ = dictation.start(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        #expect(
            dictation.due(take, at: 6) == [
                .stopCapture, .discard(take), .changed(Self.a), .notice(.micDidntStart, Self.a),
            ])
    }

    @Test func anInterruptionWaitsLongerThanQuiet() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        dictation.interrupted(take, true, at: 2)
        #expect(dictation.recording?.phase == .interrupted)
        dictation.interrupted(take, true, at: 3)
        #expect(dictation.deadline(take) == 17)
        #expect(dictation.due(take, at: 10).isEmpty)
        dictation.interrupted(take, false, at: 4)
        #expect(dictation.recording?.phase == .recording)
        #expect(dictation.deadline(take) == 10)
        dictation.interrupted(take, true, at: 5)
        #expect(dictation.due(take, at: 20) == [.stopCapture, .write(take), .changed(Self.a)])
    }

    @Test func aHiddenKeyboardTakesTheWebViewOnlyFromItself() {
        var dictation = KeyboardDictation()
        _ = dictation.prepare(Self.a, canStart: true)
        dictation.appeared(Self.b, in: "field")
        _ = dictation.prepare(Self.b, canStart: true)
        #expect(dictation.place == Self.b)
        #expect(dictation.hidden(Self.a).isEmpty)
        #expect(dictation.place == Self.b)
        #expect(dictation.hidden(Self.b) == [.detach(Self.b)])
        #expect(dictation.place == nil)
    }

    @Test func aMemoryWarningNeverStopsAnotherKeyboardsRecording() {
        var dictation = Self.recording(in: Self.b)
        dictation.appeared(Self.a, in: "other")
        #expect(dictation.memoryWarning().isEmpty)
        #expect(dictation.recording?.keyboard == Self.b)
        #expect(dictation.hasCapture)

        let take = dictation.recording!.take
        _ = dictation.ended(take)
        #expect(dictation.memoryWarning() == [.letGoOfCapture])
        #expect(!dictation.hasCapture)
    }

    static func preload(_ dictation: inout KeyboardDictation, room: KeyboardDictation.Room = roomy) -> Int? {
        let effects = dictation.preload(picked: .managed, downloaded: true, dictatedBefore: true, room: room)
        guard case .loadModel(let load) = effects.first else { return nil }
        return load
    }

    static func loaded() -> KeyboardDictation {
        var dictation = KeyboardDictation()
        let load = preload(&dictation)!
        _ = dictation.finishedLoading(load)
        return dictation
    }

    @Test func parakeetLoadsAheadOnceYouveDictatedInTheKeyboard() {
        var dictation = KeyboardDictation()
        #expect(dictation.preload(picked: .ready, downloaded: true, dictatedBefore: true, room: Self.roomy).isEmpty)
        #expect(dictation.preload(picked: .managed, downloaded: false, dictatedBefore: true, room: Self.roomy).isEmpty)
        #expect(dictation.preload(picked: .managed, downloaded: true, dictatedBefore: false, room: Self.roomy).isEmpty)
        let load = Self.preload(&dictation)
        #expect(load != nil)
        #expect(dictation.loadState == .loading(load!))
        #expect(Self.preload(&dictation) == nil)
        let kept = dictation.finishedLoading(load!)
        #expect(kept)
        #expect(Self.preload(&dictation) == nil)
    }

    @Test func parakeetLoadsAheadOnlyWithRoomForTheLoadAndADictationBesideIt() {
        var tight = KeyboardDictation()
        #expect(Self.preload(&tight, room: Self.room(limit: 177, left: 83)) == nil)
        #expect(Self.preload(&tight, room: Self.room(limit: 130, left: 100)) == nil)
        #expect(Self.preload(&tight, room: Self.room(limit: 177, left: 84)) != nil)
        var unmeasured = KeyboardDictation()
        #expect(Self.preload(&unmeasured, room: .init(limit: 0, available: 0)) != nil)
    }

    @Test func parakeetNeverStartsLoadingDuringARecording() {
        var dictation = Self.recording()
        #expect(Self.preload(&dictation) == nil)
        let take = dictation.recording!.take
        _ = dictation.ended(take)
        #expect(Self.preload(&dictation) != nil)
    }

    @Test func aDictationWaitsForParakeetWhileItLoads() {
        var dictation = KeyboardDictation()
        let load = Self.preload(&dictation)!
        #expect(dictation.writer(picked: .managed, seconds: 5, room: Self.room(limit: 177, left: 20)) == .managed)
        #expect(dictation.loadModel().isEmpty)
        _ = dictation.finishedLoading(load)
        #expect(dictation.writer(picked: .managed, seconds: 5, room: Self.roomy) == .managed)
    }

    @Test func parakeetLoadsAtTheWriteWhenItCan() {
        var dictation = KeyboardDictation()
        #expect(dictation.writer(picked: .managed, seconds: 5, room: Self.roomy) == .managed)
        #expect(dictation.loadModel() == [.loadModel(1)])
        #expect(dictation.loadState == .loading(1))
        #expect(dictation.writer(picked: .managed, seconds: 5, room: Self.room(limit: 177, left: 59)) == .managed)
        #expect(
            KeyboardDictation().writer(picked: .managed, seconds: 5, room: Self.room(limit: 177, left: 59)) == .app)
    }

    @Test func disablingVoiceKeepsSoundButNeverInsertsAnOldResult() throws {
        var dictation = Self.recording()
        let first = try #require(dictation.recording?.take)
        _ = dictation.hidden(Self.a)
        dictation.appeared(Self.b, in: "field")
        _ = dictation.start(Self.b, in: "field", at: 10, canStart: true)
        let second = try #require(dictation.recording?.take)
        _ = dictation.sound(second, seconds: 1, level: 0.1, at: 11)
        let effects = dictation.disable()
        #expect(effects.contains(.leave(second, typed: false)))
        #expect(effects.contains(.detach(Self.b)))
        #expect(!dictation.hasCapture)
        dictation.appeared(Self.b, in: "field")
        #expect(dictation.written(first, .words) == [.leave(first, typed: false), .changed(Self.a)])
    }

    @Test func changingEnginesInvalidatesThePreviousLoad() throws {
        var state = KeyboardDictation()
        let old = try #require(Self.preload(&state))
        #expect(state.modelChanged() == [.letGoOfModel])
        let new = try #require(Self.preload(&state))
        state.failedLoading(old, setAside: true)
        let acceptedOld = state.finishedLoading(old)
        let acceptedNew = state.finishedLoading(new)
        #expect(!acceptedOld)
        #expect(acceptedNew)
        #expect(state.writer(picked: .app, seconds: 1, room: Self.roomy) == .app)
        #expect(state.modelChanged() == [.letGoOfModel])
        #expect(state.loadState == .unloaded)
    }

    @Test func applesModelNeverWritesForAPickedParakeet() {
        var loading = KeyboardDictation()
        _ = Self.preload(&loading)
        var setAside = KeyboardDictation()
        setAside.failedLoading(Self.preload(&setAside)!, setAside: true)
        var warned = Self.loaded()
        _ = warned.memoryWarning()
        let states = [KeyboardDictation(), loading, Self.loaded(), setAside, warned]
        let rooms = [
            Self.roomy, Self.room(limit: 177, left: 10), Self.room(limit: 100, left: 90), .init(limit: 0, available: 0),
        ]
        for state in states {
            for room in rooms {
                for seconds in [1.0, 30, 90] {
                    #expect(state.writer(picked: .managed, seconds: seconds, room: room) != .ready)
                    #expect(state.writer(picked: .ready, seconds: seconds, room: room) == .ready)
                }
            }
        }
    }

    @Test func aMemoryWarningWhileWritingLetsParakeetGoAndKeepsTheWriting() {
        var dictation = Self.loaded()
        _ = dictation.start(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        dictation.opened(take, at: 0)
        _ = dictation.sound(take, seconds: 2, level: 0.1, at: 1)
        _ = dictation.ended(take)
        #expect(dictation.memoryWarning() == [.letGoOfCapture, .letGoOfModel])
        #expect(dictation.loadState == .unloaded)
        #expect(dictation.writing(in: Self.a) == [2])
        #expect(dictation.written(take, .words).contains(.type(take, in: Self.a)))
        #expect(dictation.writer(picked: .managed, seconds: 2, room: Self.roomy) == .app)
        #expect(Self.preload(&dictation) == nil)
        dictation.appeared(Self.a, in: "field")
        #expect(Self.preload(&dictation) != nil)
    }

    @Test func aMemoryWarningWhileRecordingKeepsTheRecording() {
        var dictation = Self.loaded()
        _ = dictation.start(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        dictation.opened(take, at: 0)
        _ = dictation.sound(take, seconds: 2, level: 0.1, at: 1)
        #expect(dictation.memoryWarning() == [.letGoOfModel])
        #expect(dictation.recording?.phase == .recording)
        #expect(dictation.hasCapture)
    }

    @Test func aLoadAMemoryWarningOvertookIsntKept() {
        var dictation = KeyboardDictation()
        let load = Self.preload(&dictation)!
        #expect(dictation.memoryWarning() == [.letGoOfModel])
        let kept = dictation.finishedLoading(load)
        #expect(!kept)
        #expect(dictation.loadState == .unloaded)
    }

    @Test func parakeetLoadsOnlyWithRoomForItsFirstLoad() {
        #expect(Self.room(limit: 177, left: 60).loads)
        #expect(!Self.room(limit: 177, left: 59).loads)
        #expect(!Self.room(limit: 130, left: 100).loads)
        #expect(KeyboardDictation.Room(limit: 0, available: 0).loads)
    }

    @Test func writingTakesRoomForTheRecording() {
        #expect(Self.room(limit: 177, left: 34).writes(20))
        #expect(!Self.room(limit: 177, left: 33).writes(20))
    }

    @Test func whatParakeetHasNoRoomForIsLeftForTheApp() {
        let loaded = Self.loaded()
        #expect(loaded.writer(picked: .managed, seconds: 10, room: Self.room(limit: 177, left: 40)) == .managed)
        #expect(loaded.writer(picked: .managed, seconds: 40, room: Self.room(limit: 177, left: 40)) == .app)
        #expect(loaded.writer(picked: .managed, seconds: 10, room: Self.room(limit: 130, left: 100)) == .app)
        #expect(loaded.writer(picked: .ready, seconds: 10, room: Self.roomy) == .ready)
    }

    @Test func anEncoderOnTheCPUSetsParakeetAsideForGood() {
        var dictation = KeyboardDictation()
        let load = Self.preload(&dictation)!
        dictation.failedLoading(load, setAside: true)
        #expect(dictation.loadState == .setAside)
        #expect(dictation.writer(picked: .managed, seconds: 2, room: Self.roomy) == .app)
        dictation.appeared(Self.a, in: "field")
        #expect(dictation.memoryWarning().isEmpty)
        #expect(Self.preload(&dictation) == nil)

        var failed = KeyboardDictation()
        failed.failedLoading(Self.preload(&failed)!, setAside: false)
        #expect(failed.loadState == .unloaded)
        #expect(Self.preload(&failed) != nil)
    }

    @Test func aDictationOutlivingItsKeyboardIsTypedInTheNextInItsField() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        #expect(dictation.hidden(Self.a) == [.stopCapture, .write(take), .changed(Self.a), .detach(Self.a)])
        dictation.appeared(Self.b, in: "field")
        #expect(
            dictation.written(take, .words) == [.type(take, in: Self.b), .leave(take, typed: true), .changed(Self.a)])
    }

    @Test func aDictationOutlivingItsKeyboardIsHeldForItsField() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        _ = dictation.ended(take)
        _ = dictation.hidden(Self.a)
        dictation.appeared(Self.b, in: "elsewhere")
        #expect(
            dictation.written(take, .words) == [.hold(take, in: "field"), .leave(take, typed: false), .changed(Self.a)])
    }

    @Test func aFingerOnTheMicAsTheKeyboardHidesRecordsNothing() {
        var dictation = KeyboardDictation()
        _ = dictation.prepare(Self.a, canStart: true)
        _ = dictation.arm(Self.a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        #expect(dictation.hidden(Self.a) == [.stopCapture, .discard(take), .changed(Self.a), .detach(Self.a)])
    }

    @Test func aStartInAnotherKeyboardEndsTheOneLeftRecording() {
        var dictation = Self.recording(in: Self.a)
        let left = dictation.recording!.take
        dictation.appeared(Self.b, in: "field")
        let effects = dictation.start(Self.b, in: "field", at: 5, canStart: true)
        let take = dictation.recording!.take
        #expect(
            effects == [
                .stopCapture, .write(left), .changed(Self.a), .attach(Self.b), .readAudio(take), .watch(take),
                .changed(Self.b),
            ])
        #expect(dictation.recording?.keyboard == Self.b)
        #expect(dictation.due(left, at: 100).isEmpty)
        #expect(
            dictation.written(left, .words) == [.type(left, in: Self.b), .leave(left, typed: true), .changed(Self.a)])
    }

    @Test func aRecordingStopsAt90SecondsAndIsWritten() {
        var dictation = Self.recording(seconds: 89.9)
        let take = dictation.recording!.take
        #expect(dictation.sound(take, seconds: 90, level: 0.1, at: 91) == [.stopCapture, .notice(.longest, Self.a)])
        #expect(dictation.recording?.phase == .stopping)
        #expect(dictation.sound(take, seconds: 90.2, level: 0.1, at: 91.2).isEmpty)
        #expect(dictation.ended(take) == [.stopCapture, .write(take), .changed(Self.a)])
        #expect(dictation.writing(in: Self.a) == [90.2])
    }

    @Test func aCutOffTakeWaitsForItsFieldThenGoesToTranscripts() {
        let held = [(field: "a", at: 100.0), (field: "b", at: 100.0), (field: "a", at: 60.0)]
        let next = KeyboardDictation.held(held, in: "a", at: 125)
        #expect(next.here == [0])
        #expect(next.kept == [1])
        #expect(next.expired)
        let later = KeyboardDictation.held(held, in: "c", at: 131)
        #expect(later.here.isEmpty && later.kept.isEmpty && later.expired)
    }

    @Test func onlyAMicrophoneSendingZerosGaveNoSound() {
        #expect(KeyboardDictation.sounded([Float](repeating: 0, count: 8000), sampleRate: 16000))
        #expect(!KeyboardDictation.sounded([Float](repeating: 0, count: 16000), sampleRate: 16000))
        let whisper = (0..<16000).map { $0 % 2 == 0 ? Float(30) / 32767 : 0 }
        #expect(KeyboardDictation.sounded(whisper, sampleRate: 16000))
    }

    static func speaking() -> (KeyboardDictation, KeyboardDictation.Take) {
        var dictation = KeyboardDictation()
        _ = dictation.start(a, in: "field", at: 0, canStart: true)
        let take = dictation.recording!.take
        dictation.opened(take, at: 0)
        for chunk in 1...20 {
            _ = dictation.sound(
                take, seconds: Double(chunk) / 10, level: chunk <= 5 ? 0.001 : 0.1, at: Double(chunk) / 10)
        }
        return (dictation, take)
    }

    @Test func aStopHearsOnUntilYoureQuiet() {
        var (dictation, take) = Self.speaking()
        #expect(dictation.stop(Self.a, at: 2) == [.changed(Self.a)])
        #expect(!dictation.isRecording(in: Self.a))
        #expect(dictation.writing(in: Self.a) == [2])
        #expect(dictation.sound(take, seconds: 2.1, level: 0.1, at: 2.1).isEmpty)
        #expect(dictation.sound(take, seconds: 2.2, level: 0.001, at: 2.2).isEmpty)
        #expect(dictation.sound(take, seconds: 2.3, level: 0.001, at: 2.3).isEmpty)
        #expect(dictation.sound(take, seconds: 2.4, level: 0.001, at: 2.4) == [.stopCapture])
        #expect(dictation.sound(take, seconds: 2.5, level: 0.001, at: 2.5).isEmpty)
        #expect(dictation.ended(take) == [.stopCapture, .write(take), .changed(Self.a)])
        #expect(dictation.writing(in: Self.a) == [2.5])
    }

    @Test func aStopAfterAPauseWaitsForSoundFromAfterTheTap() {
        var (dictation, take) = Self.speaking()
        for chunk in 21...23 { _ = dictation.sound(take, seconds: Double(chunk) / 10, level: 0.001, at: 2) }
        #expect(dictation.stop(Self.a, at: 2.3) == [.changed(Self.a)])
        #expect(dictation.sound(take, seconds: 2.35, level: 0.001, at: 2.35).isEmpty)
        #expect(dictation.sound(take, seconds: 2.45, level: 0.001, at: 2.45) == [.stopCapture])
    }

    @Test func aWordStillOnItsWayAtTheTapIsKept() {
        var (dictation, take) = Self.speaking()
        for chunk in 21...23 { _ = dictation.sound(take, seconds: Double(chunk) / 10, level: 0.001, at: 2) }
        _ = dictation.stop(Self.a, at: 2.3)
        #expect(dictation.sound(take, seconds: 2.4, level: 0.1, at: 2.4).isEmpty)
        #expect(dictation.sound(take, seconds: 2.5, level: 0.001, at: 2.5).isEmpty)
        #expect(dictation.sound(take, seconds: 2.6, level: 0.001, at: 2.6).isEmpty)
        #expect(dictation.sound(take, seconds: 2.7, level: 0.001, at: 2.7) == [.stopCapture])
        #expect(dictation.ended(take) == [.stopCapture, .write(take), .changed(Self.a)])
        #expect(dictation.writing(in: Self.a) == [2.7])
    }

    @Test func aStopInALoudRoomHearsOnASecondAtMost() {
        var (dictation, take) = Self.speaking()
        _ = dictation.stop(Self.a, at: 2)
        #expect(dictation.sound(take, seconds: 2.5, level: 0.1, at: 2.9).isEmpty)
        #expect(dictation.sound(take, seconds: 2.6, level: 0.1, at: 3) == [.stopCapture])
    }

    @Test func stoppingWithoutMoreSamplesFlushesAndReleasesCapture() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        #expect(dictation.stop(Self.a, at: 2) == [.changed(Self.a)])
        #expect(dictation.isStopping(in: Self.a))
        #expect(dictation.deadline(take) == 3)
        #expect(dictation.due(take, at: 2.99).isEmpty)
        #expect(dictation.due(take, at: 3) == [.stopCapture])
        #expect(dictation.deadline(take) == 4)
        #expect(dictation.due(take, at: 4) == [.stopCapture, .write(take), .changed(Self.a), .letGoOfCapture])
        #expect(dictation.recording == nil)
        #expect(!dictation.isStopping(in: Self.a))
        #expect(!dictation.hasCapture)
        #expect(dictation.ended(take).isEmpty)
        #expect(
            dictation.written(take, .words) == [.type(take, in: Self.a), .leave(take, typed: true), .changed(Self.a)])
    }

    @Test func aStopAcknowledgementDeadlineCannotBeExtendedByAudio() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        _ = dictation.stop(Self.a, at: 2)
        #expect(dictation.sound(take, seconds: 2.5, level: 0.1, at: 3) == [.stopCapture])
        #expect(dictation.sound(take, seconds: 2.7, level: 0.1, at: 3.9).isEmpty)
        #expect(dictation.deadline(take) == 4)
        #expect(dictation.due(take, at: 4).contains(.letGoOfCapture))
        #expect(dictation.writing(in: Self.a) == [2.7])
    }

    @Test func normalStopAcknowledgementPreservesAudioWithoutForcingRelease() {
        var dictation = Self.recording()
        let take = dictation.recording!.take
        _ = dictation.stop(Self.a, at: 2)
        #expect(dictation.due(take, at: 3) == [.stopCapture])
        _ = dictation.sound(take, seconds: 2.3, level: 0.01, at: 3.1)
        #expect(dictation.ended(take) == [.stopCapture, .write(take), .changed(Self.a)])
        #expect(dictation.writing(in: Self.a) == [2.3])
        #expect(dictation.deadline(take) == nil)
    }
}
