import Foundation

// WARNING: whisper.cpp and llama.cpp expose incompatible ggml headers if both reach VoiceModels.
@_implementationOnly import whisper

package actor Whisper {
    nonisolated package enum Failure: LocalizedError {
        case download(String)
        case load, memory, decode

        package var errorDescription: String? {
            switch self {
            case .download(let reason): reason
            case .load: "Whisper couldn’t open its model."
            case .memory: "There isn’t enough memory for Whisper."
            case .decode: "Whisper couldn’t transcribe the recording."
            }
        }
    }

    private let context: OpaquePointer

    package init(at file: URL) throws {
        try Task.checkCancellation()
        var options = whisper_context_default_params()
        options.use_gpu = false
        guard let context = whisper_init_from_file_with_params_no_state(file.path(percentEncoded: false), options)
        else { throw Failure.load }
        self.context = context
    }

    isolated deinit {
        whisper_free(context)
    }

    package func write(_ samples: [Float]) throws -> String {
        try Task.checkCancellation()
        guard samples.count >= 1_600, samples.contains(where: { $0 != 0 }) else { return "" }
        guard let count = Int32(exactly: samples.count), samples.allSatisfy(\.isFinite) else { throw Failure.decode }
        guard let state = whisper_init_state(context) else { throw Failure.memory }
        defer { whisper_free_state(state) }

        var options = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        options.language = nil
        options.no_timestamps = count <= WHISPER_SAMPLE_RATE * WHISPER_CHUNK_SIZE
        options.print_progress = false
        options.print_timestamps = false
        options.suppress_nst = true
        options.greedy.best_of = 1
        options.temperature_inc = 0
        options.abort_callback = { _ in Task.isCancelled }
        let status = whisper_full_with_state(context, state, options, samples, count)
        try Task.checkCancellation()
        guard status == 0 else { throw Failure.decode }

        var text = ""
        let segments = whisper_full_n_segments_from_state(state)
        if segments == 1, whisper_full_n_tokens_from_state(state, 0) <= 4,
            whisper_full_get_segment_no_speech_prob_from_state(state, 0) > options.no_speech_thold
        {
            return ""
        }
        for segment in 0..<segments {
            text += String(cString: whisper_full_get_segment_text_from_state(state, segment))
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
