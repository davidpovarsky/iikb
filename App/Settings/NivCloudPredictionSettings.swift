import KeyboardStore
import SwiftUI

struct NivCloudPredictionSettings: View {
    private let model = SettingsModel.shared
    private let registration = NivCloudRegistration.shared

    var body: some View {
        Box(
            header: LabL10n.text("Cloud Hebrew Prediction"),
            footer: LabL10n.text(
                "With Full Access, cloud prediction sends a short recent Hebrew typing context to Niv. Registration is automatic. Passwords, dedicated input fields, selections and Torah mode stay local. Local suggestions always work."
            )
        ) {
            ToggleRow(
                title: LabL10n.text("Enable Cloud Prediction"),
                isOn: Binding(
                    get: { model.settings.cloudHebrewPrediction },
                    set: { value in
                        model.update { $0.cloudHebrewPrediction = value }
                        registration.sync()
                    }))
            if model.settings.cloudHebrewPrediction {
                Text(LabL10n.text(registration.status.title))
                    .font(.footnote).foregroundStyle(.secondary).row()
            }
        }
        .onAppear { registration.sync() }
    }
}
