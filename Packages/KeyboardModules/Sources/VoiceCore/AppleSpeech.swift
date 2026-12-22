import AVFoundation
import Foundation
import KeyboardStore
import Speech

/// Apple's SpeechTranscriber (the iOS 26 model, not the older one behind the system's dictation key), else the dictation
/// model with punctuation.
public nonisolated enum AppleSpeech {
    /// `recording` written down, listening for `vocabulary`'s words. The app downloads the model's assets when iOS
    /// hasn't yet; a keyboard (`installs` false) leaves that to the app and throws `NotInstalled`, since a download
    /// started there ends with the keyboard.
    public static func write(
        _ recording: [Float], vocabulary: [String] = [], installs: Bool = true,
        localeIdentifier: String = Locale.current.identifier
    ) async throws
        -> String
    {
        let (module, heard) = try await transcriber(localeIdentifier: localeIdentifier)
        defer { heard.cancel() }
        try await ensureAssets(module, installs: installs)
        try Task.checkCancellation()
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw Unconvertible()
        }
        guard let sound = Recording.converted(recording, to: format) else { throw Unconvertible() }
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        let analyzer = SpeechAnalyzer(modules: [module])
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            try? await analyzer.setContext(context)
        }
        return try await withTaskCancellationHandler {
            try await analyzer.start(inputSequence: stream)
            input.yield(AnalyzerInput(buffer: sound))
            input.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            let text = try await heard.value
            let edges = CharacterSet.whitespacesAndNewlines.union(
                CharacterSet(charactersIn: "\u{200E}\u{200F}\u{061C}"))
            return text.trimmingCharacters(in: edges)
        } onCancel: {
            input.finish()
            heard.cancel()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    /// Only the containing app may download speech assets. The extension checks readiness without installing.
    public static func prepare(localeIdentifier: String, installs: Bool) async throws {
        let (module, heard) = try await transcriber(localeIdentifier: localeIdentifier)
        defer { heard.cancel() }
        try await ensureAssets(module, installs: installs)
    }

    private static func ensureAssets(_ module: any SpeechModule, installs: Bool) async throws {
        if await AssetInventory.status(forModules: [module]) == .installed { return }
        guard installs else { throw NotInstalled() }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
        try Task.checkCancellation()
        guard await AssetInventory.status(forModules: [module]) == .installed else { throw NotInstalled() }
    }

    private static func transcriber(localeIdentifier: String) async throws -> (
        any SpeechModule, Task<String, any Error>
    ) {
        let requested = Locale(identifier: localeIdentifier)
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested)
        {
            let module = SpeechTranscriber(locale: locale, preset: .transcription)
            return (
                module,
                Task {
                    var text = ""
                    for try await result in module.results where result.isFinal {
                        text += String(result.text.characters)
                    }
                    return text
                }
            )
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: requested) else {
            throw Unsupported(language: localeIdentifier)
        }
        let module = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [],
            attributeOptions: [])
        return (
            module,
            Task {
                var text = ""
                for try await result in module.results where result.isFinal { text += String(result.text.characters) }
                return text
            }
        )
    }

    private struct Unsupported: LocalizedError {
        let language: String
        var errorDescription: String? { "Apple's model can't write \(language) on this device." }
    }

    private struct NotInstalled: LocalizedError {
        var errorDescription: String? { "Apple's model isn't downloaded yet." }
    }

    private struct Unconvertible: LocalizedError {
        var errorDescription: String? { "This recording can't be read by Apple's model." }
    }
}

nonisolated extension SpeechModel {
    public static let apple = Self(
        id: "apple", title: "Apple", detail: "Built into iOS. Used automatically for Hebrew.",
        app: .ready { try await AppleSpeech.write($0) },
        keyboard: .onDevice { try await AppleSpeech.write($0, vocabulary: $1, installs: false) },
        acceptsSavedRecordings: true)
}
