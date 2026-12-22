import KeyboardStore
import SwiftUI
import VoiceCapture
import VoiceCore
import VoiceModels

/// What's done with a transcript, right under its text: its words copied or shared, and, when iikb kept its sound, that
/// played back, or sent on in a new message in Messages' own audio format or as a voice memo through the share sheet.
struct TranscriptActions: View {
    let transcript: Transcript
    @State private var failure: String?

    var body: some View {
        let kept = Transcripts.shared.hasRecording(transcript.id)
        if !transcript.text.isEmpty || kept {
            Box {
                if !transcript.text.isEmpty {
                    CopyRow(text: transcript.text)
                    ShareLink(item: transcript.text) {
                        HStack(spacing: 10) {
                            Text("Share Text")
                            Spacer()
                            Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Color.blue)
                        .row()
                    }
                    .buttonStyle(.plain)
                }
                if kept {
                    let playing = RecordingPlayer.shared.playing == transcript.id
                    ActionRow(
                        title: playing ? "Stop" : "Play Recording", symbol: playing ? "stop.fill" : "play.fill"
                    ) { play() }
                    ActionRow(title: LabL10n.text("Send in Messages"), symbol: "message") { send(as: .message) }
                    ActionRow(title: LabL10n.text("Share Recording"), symbol: "square.and.arrow.up") { send(as: .memo) }
                }
                if let failure { Text(failure).foregroundStyle(.red).row() }
            }
            .onDisappear(perform: stop)
            .onChange(of: transcript.id) { old, _ in stop(old) }
        }
    }

    private func stop() { stop(transcript.id) }

    private func stop(_ id: Transcript.ID) {
        if RecordingPlayer.shared.playing == id { RecordingPlayer.shared.stop() }
    }

    private func play() {
        failure = nil
        do { try RecordingPlayer.shared.toggle(transcript.id) } catch { failure = error.localizedDescription }
    }

    private func send(as kind: Recording.Export) {
        failure = nil
        do { try RecordingShare.send(transcript, as: kind) } catch { failure = error.localizedDescription }
    }
}

/// The microphone a transcript was said into and whether voice processing heard it, and, when iikb kept its sound,
/// writing it again with the voice model picked now, to keep or not.
struct RecordingSection: View {
    let transcript: Transcript
    @State private var again: VoiceModel.Written?
    @State private var writing = false
    @State private var failure: String?

    var body: some View {
        let kept = Transcripts.shared.hasRecording(transcript.id)
        let canRewrite = kept && VoiceModel.shared.model.accepts(.saved)
        if canRewrite || transcript.mic != nil || transcript.voiceProcessing != nil || transcript.capture != nil {
            Box(
                footer: canRewrite
                    ? String(
                        format: LabL10n.text(
                            "iikb keeps the sound of each dictation on this %@, so it can be sent or written again with %@."
                        ), ThisDevice.name, VoiceModel.shared.model.title)
                    : nil
            ) {
                if let mic = transcript.mic { Fact(title: LabL10n.text("Microphone"), value: mic) }
                if let voiceProcessing = transcript.voiceProcessing {
                    Fact(title: LabL10n.text("Voice Processing"), value: LabL10n.text(voiceProcessing ? "On" : "Off"))
                }
                if let capture = transcript.capture.flatMap(Capture.init) {
                    Fact(title: LabL10n.text("Heard As"), value: capture.title)
                }
                if canRewrite {
                    ActionRow(
                        title: writing
                            ? VoiceModel.shared.state == .ready
                                ? "Transcribing Again…"
                                : String(
                                    format: LabL10n.text("Transcribing Again once %@ is ready…"),
                                    VoiceModel.shared.model.title)
                            : "Transcribe Again", symbol: "arrow.clockwise"
                    ) { Task { await write() } }
                    .disabled(writing)
                }
                if let again, again.text.isEmpty {
                    RowText(
                        verbatim: LabL10n.text("Nothing heard"),
                        detail: String(format: LabL10n.text("Written by %@"), again.model)
                    ).row()
                } else if let again {
                    RowText(verbatim: again.text, detail: String(format: LabL10n.text("Written by %@"), again.model))
                        .textSelection(.enabled)
                        .row()
                    ActionRow(title: LabL10n.text("Use This Transcript")) {
                        Transcripts.shared.replace(
                            transcript.id, with: again.text, heard: again.heard, model: again.model,
                            clean: again.clean)
                        self.again = nil
                    }
                    CopyRow(text: again.text)
                }
                if let failure { Text(failure).foregroundStyle(.red).row() }
            }
        }
    }

    private func write() async {
        writing = true
        failure = nil
        defer { writing = false }
        do {
            again = try await VoiceModel.shared.write(
                try Recording.read(Transcripts.shared.recording(of: transcript.id)), for: transcript.app,
                localeIdentifier: transcript.dictationLocale)
        } catch {
            failure = error.localizedDescription
        }
    }
}
