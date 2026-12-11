import GameController
import SwiftUI

@main struct QAHarness: App {
    @State private var normal = ""
    @State private var ascii = ""
    @State private var email = ""
    @FocusState private var focus: Int?
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 20) {
                Text(GCKeyboard.coalesced == nil ? "No physical keyboard" : "Physical keyboard connected")
                    .accessibilityIdentifier("qa.hardwareState")
                TextEditor(text: $normal).accessibilityIdentifier("registration.normal")
                    .frame(height: 140).focused($focus, equals: 0)
                TextField("ASCII field", text: $ascii).keyboardType(.asciiCapable)
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("registration.ascii")
                    .focused($focus, equals: 1)
                TextField("Email field", text: $email).keyboardType(.emailAddress)
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("registration.email")
                    .focused($focus, equals: 2)
                Spacer()
            }.padding().task { focus = 0 }
        }
    }
}
