import KeyboardStore
import SwiftUI

struct TypingLogBox: View {
    private let model = SettingsModel.shared
    @State private var saved: [SessionLogs.Saved] = []
    @State private var confirmsDelete = false
    @State private var failed = false

    var body: some View {
        Box(
            header: LabL10n.text("Typing Log"),
            footer: String(
                format: LabL10n.text(
                    "Keeps each session on this %@ so you can share one that went wrong: what you type, the field’s text and app, your learned words, snippets, text replacements and contact names. Never in password, code or card fields, never backed up. Turning it off deletes it. Needs Full Access."
                ),
                ThisDevice.name)
        ) {
            ToggleRow(
                title: LabL10n.text("Keep a Typing Log"),
                isOn: Binding {
                    model.settings.sessionLog
                } set: { on in
                    guard SettingsStore.setSessionLog(on) else {
                        failed = true
                        return
                    }
                    model.reload()
                    if !on { saved = [] }
                })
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
            if !saved.isEmpty {
                ActionRow(title: LabL10n.text("Delete Typing Log"), role: .destructive) { confirmsDelete = true }
            }
        }
        .onAppear { saved = SessionLogs.saved() }
        .alert(LabL10n.text("Shared data unavailable"), isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete every typing session on this \(ThisDevice.name)?", isPresented: $confirmsDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if SessionLogs.deleteAll() {
                    saved = []
                } else {
                    failed = true
                }
            }
        }
    }
}
