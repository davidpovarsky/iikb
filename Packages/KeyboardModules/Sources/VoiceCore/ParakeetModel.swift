import FluidAudio
import Foundation

nonisolated extension SpeechModel {
    private static var keyboardV3: KeyboardModel {
        KeyboardModel(
            id: "v3", title: "Parakeet v3", available: { Transcriber.isDownloaded(.v3) },
            load: { neuralMemory in
                do {
                    let engine = try await Transcriber.load(.v3, in: .keyboard(neuralMemory: neuralMemory))
                    return { try await engine.write($0) }
                } catch is Transcriber.OffNeuralEngine {
                    throw UnavailableInKeyboard()
                }
            })
    }

    public static let v3: Self = parakeet(
        id: keyboardV3.id, version: .v3, title: keyboardV3.title,
        detail: "Fast and accurate. Downloads once, about 500 MB.")

    public static let ultra = parakeet(
        id: "ultra", version: .ultra, title: "Parakeet Ultra",
        detail:
            "A little more accurate. It takes minutes to get ready each time iikb opens and can make your device hot. With the mic off, the keyboard uses v3 if it's downloaded."
    )

    private static func parakeet(id: String, version: AsrModelVersion, title: String, detail: String) -> Self {
        Self(
            id: id, title: title, detail: detail,
            app: .load(keepWarm: version == .ultra) { report in
                let folder = try await AsrModels.download(to: version.folder, version: version) { progress in
                    if case .downloading = progress.phase {
                        report(progress.fractionCompleted)
                    } else {
                        report(nil)
                    }
                }
                try Task.checkCancellation()
                let transcriber = try await Transcriber.load(version, from: folder)
                return { try await transcriber.write($0) }
            }, keyboard: .managed(keyboardV3), acceptsSavedRecordings: true)
    }

    public var version: AsrModelVersion? {
        if self == .v3 { return .v3 }
        if self == .ultra { return .ultra }
        return nil
    }
}

nonisolated extension Transcriber {
    /// The picked Parakeet from where the app downloaded it, with Silero; it fails until it's downloaded.
    public static func load(_ model: SpeechModel, in process: Process = .app) async throws -> Transcriber {
        guard let version = model.version else { throw CocoaError(.featureUnsupported) }
        return try await load(version, from: version.folder, in: process)
    }

    /// Whether the app has finished downloading this Parakeet: FluidAudio downloads into its folder file by file, so a
    /// folder there may still be half a download, which loading would finish from Hugging Face.
    public static func isDownloaded(_ model: SpeechModel) -> Bool {
        guard let version = model.version else { return false }
        return isDownloaded(model, in: version.folder)
    }

    static func isDownloaded(_ model: SpeechModel, in folder: URL) -> Bool {
        guard let version = model.version else { return false }
        return AsrModels.modelsExist(at: folder, version: version)
    }
}
