import KeyboardStore
import SwiftUI

struct TypingLogBox: View {
    private let model = SettingsModel.shared
    @State private var saved: [SessionLogs.Saved] = []
    @State private var confirmsDelete = false
    @State private var failed = false
    @State private var status = SessionLogs.Status.unavailable

    private func refresh() {
        status = SessionLogs.status
        saved = SessionLogs.saved()
    }

    var body: some View {
        Box(
            header: LabL10n.text("Typing Log"),
            // Looked up before the device name goes in, or the key never matches its translation.
            footer: String(
                format: LabL10n.text(
                    "Keeps each session on this %@ so you can share one that went wrong: what you type, the field’s text and app, your learned words, snippets, text replacements and contact names. Never in password, code or card fields, never backed up. Turning it off deletes it. Needs Full Access."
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
            ForEach(saved) { session in
                ShareLink(item: session.url) {
                    HStack {
                        RowText(
                            title: session.date.formatted(date: .abbreviated, time: .shortened),
                            detail: session.size.formatted(.byteCount(style: .file)))
                        Spacer()
                        Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                    }
                    .row()
                }
            }
            if status == .pendingDeletion {
                ActionRow(title: LabL10n.text("Try Again"), role: .destructive) { deleteLogs() }
            } else if !saved.isEmpty || status == .unavailable {
                ActionRow(title: LabL10n.text("Delete Typing Log"), role: .destructive) { confirmsDelete = true }
            }
        }
        .onAppear { refresh() }
        .onChange(of: model.settings.sessionLog) { refresh() }
        .alert(LabL10n.text("Shared data unavailable"), isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete every typing session on this \(ThisDevice.name)?", isPresented: $confirmsDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { deleteLogs() }
        }
    }

    private func deleteLogs() {
        let success = SettingsStore.deleteSessionLogs()
        refresh()
        if status != .unavailable { model.reload() }
        failed = !success
    }
}
