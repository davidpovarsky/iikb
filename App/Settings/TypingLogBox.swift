import KeyboardStore
import SwiftUI

struct TypingLogBox: View {
    private let model = SettingsModel.shared
    @State private var archive: SessionLogs.Archive?
    @State private var isPreparing = false
    @State private var shareFailed = false
    @State private var confirmsDelete = false
    @State private var failed = false
    @State private var status = SessionLogs.Status.unavailable

    private func refresh() {
        // The archive first: reading it finishes a deletion that a crash cut short, and the status then says so.
        archive = SessionLogs.archive()
        status = SessionLogs.status
    }

    var body: some View {
        Box(
            header: LabL10n.text("Typing Log"),
            // Looked up before the device name goes in, or the key never matches its translation.
            footer: String(
                format: LabL10n.text(
                    "Keeps your typing on this %@ so you can share it as one file when something goes wrong: what you type, the field’s text and app, your learned words, snippets, text replacements and contact names, when you typed, how quickly keys and suggestions responded, and the device model, iOS version and keyboard layout. Never in password, code or card fields, never backed up. Turning it off deletes it. Needs Full Access."
                ),
                ThisDevice.name)
        ) {
            ToggleRow(
                title: LabL10n.text("Keep a Typing Log"),
                isOn: Binding {
                    status.generation != nil
                } set: { on in
                    let success = SettingsStore.setSessionLog(on)
                    refresh()
                    if status != .unavailable { model.reload() }
                    failed = !success
                }
            )
            .disabled(status == .pendingDeletion || status == .unavailable)
            if status == .unavailable {
                RowText(title: LabL10n.text("Shared data unavailable")).row()
                ActionRow(title: LabL10n.text("Try Again")) { refresh() }
            }
            if let archive {
                Button(action: share) {
                    HStack {
                        RowText(verbatim: LabL10n.text("Share Typing Log"), detail: period(archive))
                        Spacer()
                        if isPreparing {
                            ProgressView()
                        } else {
                            Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                        }
                    }
                    .row()
                }
                .buttonStyle(.plain)
                .disabled(isPreparing)
            }
            if status == .pendingDeletion {
                ActionRow(title: LabL10n.text("Try Again"), role: .destructive) { deleteLogs() }
            } else if archive != nil || status == .unavailable {
                ActionRow(title: LabL10n.text("Delete Typing Log"), role: .destructive) { confirmsDelete = true }
            }
        }
        .onAppear { refresh() }
        .onChange(of: model.settings.sessionLog) { refresh() }
        .alert(LabL10n.text("Shared data unavailable"), isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
        .alert(LabL10n.text("Couldn’t prepare the typing log"), isPresented: $shareFailed) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete every typing session on this \(ThisDevice.name)?", isPresented: $confirmsDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { deleteLogs() }
        }
    }

    private func period(_ archive: SessionLogs.Archive) -> String {
        guard archive.first < archive.last else {
            return archive.last.formatted(date: .abbreviated, time: .shortened)
        }
        return (archive.first..<archive.last).formatted(date: .abbreviated, time: .shortened)
    }

    private func share() {
        guard !isPreparing else { return }
        isPreparing = true
        Task {
            do {
                let file = try await SessionLogs.makeShareFile()
                // Only the temporary file goes; the kept sessions stay.
                RecordingShare.present(file) { SessionLogs.finishSharing(file) }
            } catch is CancellationError {
                // The log was turned off or deleted while the file was being made.
            } catch {
                shareFailed = true
            }
            isPreparing = false
            refresh()
        }
    }

    private func deleteLogs() {
        let success = SettingsStore.deleteSessionLogs()
        refresh()
        if status != .unavailable { model.reload() }
        failed = !success
    }
}
