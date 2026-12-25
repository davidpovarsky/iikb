import Foundation
import KeyboardStore
import VoiceCore
import VoiceWhisper
import os

nonisolated extension SpeechModel {
    static let whisperSmall = Self(
        id: "whisper-small", title: "Whisper Small",
        // Niv gives it English alone (`SpeechModel.writes`), so upstream's "Detects the language you speak" isn't said.
        detail: "English dictation. Runs in the app. Downloads once, about 190 MB.",
        app: .load(keepWarm: false) { report in
            let model = try await WhisperWeights.shared.load(report)
            return { try await model.write($0) }
        }, acceptsSavedRecordings: true)
}

private actor WhisperWeights {
    static let shared = WhisperWeights()

    private let download = Download(
        url: URL(
            string:
                "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-small-q5_1.bin"
        )!,
        size: 190_085_487, sha256: "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb")
    private let file = URL.applicationSupportDirectory.appending(path: "Whisper/small.bin")
    private var resumeData: Data?

    func load(_ report: @escaping SpeechModel.Progress) async throws -> Whisper {
        try Task.checkCancellation()
        if (try? download.matches(file)) != true {
            try Task.checkCancellation()
            let resume = resumeData
            resumeData = nil
            do {
                try await download.fetch(to: file, resumingFrom: resume) { report($0) }
            } catch {
                resumeData = error.resumeData
                try Task.checkCancellation()
                throw Whisper.Failure.download(error.reason)
            }
        }
        try Task.checkCancellation()
        report(nil)
        let available = os_proc_available_memory()
        guard available == 0 || available >= 512 << 20 else { throw Whisper.Failure.memory }
        return try Whisper(at: file)
    }
}
