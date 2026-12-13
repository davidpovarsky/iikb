import KeyboardStore
import SwiftUI

struct NivCloudPredictionSettings: View {
    private let model = SettingsModel.shared
    private let registration = NivCloudRegistration.shared

    var body: some View {
        Box(
            header: LabL10n.text("Cloud Prediction"),
            footer: LabL10n.text(
                "A short typing context is sent to the cloud to improve Hebrew suggestions."
            )
        ) {
            ToggleRow(
                title: LabL10n.text("Improve Word Suggestions"),
                isOn: Binding(
                    get: { model.settings.cloudHebrewPrediction },
                    set: { value in
                        model.update { $0.cloudHebrewPrediction = value }
                        registration.sync()
                    }))
            if model.settings.cloudHebrewPrediction, registration.status != .ready {
                Text(LabL10n.text(registration.status.title))
                    .font(.footnote).foregroundStyle(.secondary).row()
            }
            DisclosureGroup(LabL10n.text("Privacy")) {
                Text(
                    LabL10n.text(
                        "With Full Access, cloud prediction sends a short recent Hebrew typing context to Niv. Registration is automatic. Passwords, dedicated input fields, selections and Torah mode stay local. Local suggestions always work."
                    )
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            }
            .row()
            .accessibilityIdentifier("niv.cloudPrivacy")
        }
        .onAppear { registration.sync() }
    }
}
