import Foundation
import Testing

@testable import VoiceCore

struct TranscriberTests {
    @Test func registeredSpeechModelsRetainTheirSettingsAndKeyboardRoutes() {
        let ids = SpeechModel.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for model in SpeechModel.all {
            #expect(!model.id.isEmpty && !model.title.isEmpty)
            #expect(SpeechModel.selected(model.id) == model)
        }
        #expect(SpeechModel.selected(nil) == .v3)
        #expect(SpeechModel.selected("app-only") == nil)
        guard case .onDevice = SpeechModel.selected("apple")?.keyboard,
            case .ready = SpeechModel.apple.app,
            case .managed(let v3) = SpeechModel.selected("v3")?.keyboard, v3.id == "v3",
            case .load(false, _) = SpeechModel.v3.app,
            case .managed(let ultra) = SpeechModel.selected("ultra")?.keyboard, ultra.id == v3.id,
            case .load(true, _) = SpeechModel.ultra.app
        else {
            Issue.record("Existing models must keep their load and keyboard behavior")
            return
        }
    }

    @Test func anAppOnlyEngineCannotReceiveAnOldRecordingByDefault() {
        let model = SpeechModel(id: "local", title: "Local", detail: "", app: SpeechModel.apple.app)
        #expect(!model.keyboard.available)
        #expect(model.accepts(.dictation(startedWith: "local")))
        #expect(!model.accepts(.dictation(startedWith: "apple")))
        #expect(!model.accepts(.saved))
        #expect(model.provider(for: .saved) == .apple)
        #expect(model.provider(for: .dictation(startedWith: "local")) == model)
        #expect(model.provider(for: .dictation(startedWith: "apple")) == nil)
        #expect(model.provider(for: .replaceApple) == nil)
        #expect(SpeechModel.ultra.provider(for: .saved) == .ultra)
        #expect(!model.accepts(.replaceApple))
        #expect(SpeechModel.apple.accepts(.saved))
        #expect(!SpeechModel.apple.accepts(.replaceApple))
        #expect(SpeechModel.v3.accepts(.replaceApple))
        #expect(SpeechModel.ultra.accepts(.replaceApple))
    }

    @Test func halfADownloadIsntADownload() throws {
        let parent = URL.temporaryDirectory.appending(path: "transcriber-\(UUID().uuidString)")
        let folder = parent.appending(path: "parakeet-tdt-0.6b-v3-coreml")
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(!Transcriber.isDownloaded(.v3, in: folder))
        try FileManager.default.createDirectory(
            at: folder.appending(path: "Preprocessor.mlmodelc"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: folder.appending(path: "parakeet_vocab.json"))
        try Data().write(to: folder.appending(path: "Encoder.mlmodelc.partial"))
        #expect(!Transcriber.isDownloaded(.v3, in: folder))
        #expect(!Transcriber.isDownloaded(.apple, in: folder))
    }

    @Test func theEncodersPlaceIsReadFromTheNeuralEnginesMemoryWhereIOSCountsIt() {
        let megabyte = 1_048_576
        #expect(Transcriber.onNeuralEngine(neuralBefore: 0, neuralAfter: 0) == nil)
        #expect(Transcriber.onNeuralEngine(neuralBefore: 0, neuralAfter: 240 * megabyte) == true)
        #expect(Transcriber.onNeuralEngine(neuralBefore: 5 * megabyte, neuralAfter: 20 * megabyte) == false)
    }
}
