import SwiftUI
import KeyboardStore

struct NivCloudPredictionSettings: View {
    private let model = SettingsModel.shared
    @State private var code = ""
    @State private var hasCode = NivCloudAccess.load() != nil
    @State private var failed = false

    var body: some View {
        Box(header: LabL10n.text("Cloud Hebrew Prediction"),
            footer: LabL10n.text("Optional pilot. With Full Access, modern Hebrew predictions send a short recent Hebrew typing context to the Niv server. Passwords, other input fields, selections and Torah mode stay local. Turning this off stops cloud requests. Local suggestions always work.")) {
            ToggleRow(title: LabL10n.text("Enable Cloud Prediction"), isOn: model.binding(\.cloudHebrewPrediction))
            SecureField(LabL10n.text("Pilot access code"), text: $code)
                .textInputAutocapitalization(.never).autocorrectionDisabled().row()
            Button(LabL10n.text("Save access code")) {
                failed = !NivCloudAccess.save(code)
                code = ""
                hasCode = NivCloudAccess.load() != nil
            }
            .disabled(!NivCloudAccess.valid(code))
            .row()
            if hasCode {
                Button(LabL10n.text("Remove access code"), role: .destructive) {
                    model.update { $0.cloudHebrewPrediction = false }
                    failed = !NivCloudAccess.remove()
                    hasCode = NivCloudAccess.load() != nil
                }.row()
            }
            if failed {
                Text(LabL10n.text("Unable to save or remove access code.")).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .onDisappear { code = "" }
    }
}
