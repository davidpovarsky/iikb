import Foundation
import SwiftUI
import UIKit

struct NivContinuousHost: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> NivContinuousHostController {
        NivContinuousHostController()
    }

    func updateUIViewController(_ controller: NivContinuousHostController, context: Context) {}
}

final class NivContinuousHostController: UIViewController, UITextViewDelegate {
    private let field = UITextView()
    private let status = UILabel()
    private let instanceID = UUID().uuidString
    private let environment = ProcessInfo.processInfo.environment
    private var shownAt: UInt64 = 0
    private var focusRequestedAt: UInt64 = 0
    private var changeCount = 0

    private var now: UInt64 { UInt64(Date().timeIntervalSince1970 * 1000) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        field.accessibilityIdentifier = "qa.continuous.field"
        field.font = .systemFont(ofSize: 24)
        field.keyboardType = .default
        field.autocorrectionType = environment["NIV_AB_AUTOCORRECTION"] == "1" ? .yes : .no
        field.spellCheckingType = .yes
        field.autocapitalizationType = .none
        field.smartInsertDeleteType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.delegate = self
        field.text = ""
        let rtl = environment["NIV_AB_LANGUAGE"] == "he"
        field.textAlignment = rtl ? .right : .left
        field.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
        status.text = "Continuous keyboard QA"
        status.accessibilityIdentifier = "qa.continuous.status"
        status.isAccessibilityElement = true
        status.numberOfLines = 1
        let stack = UIStackView(arrangedSubviews: [status, field])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            field.heightAnchor.constraint(equalToConstant: 180),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardDidShow(_:)),
            name: UIResponder.keyboardDidShowNotification, object: nil
        )
        publishStatus()
    }

    @objc private func keyboardDidShow(_ notification: Notification) {
        // UIKit keyboard notifications originate on the main thread.
        shownAt = now
        publishStatus()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        focusRequestedAt = now
        field.becomeFirstResponder()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func textViewDidChange(_ textView: UITextView) {
        changeCount += 1
    }

    private func publishStatus() {
        let payload: [String: Any] = [
            "schema": "niv-installed-ab-host/1",
            "hostInstanceID": instanceID,
            "runID": environment["NIV_AB_RUN_ID"] ?? "",
            "fixtureID": environment["NIV_AB_FIXTURE_ID"] ?? "",
            "phase": environment["NIV_AB_PHASE"] ?? "",
            "language": environment["NIV_AB_LANGUAGE"] ?? "",
            "hebrewMode": environment["NIV_AB_HEBREW_MODE"] ?? "",
            "autocorrection": field.autocorrectionType == .yes,
            "autocapitalization": false,
            "keyboardShownAtEpochMs": shownAt,
            "focusRequestedAtEpochMs": focusRequestedAt,
            "observedAtEpochMs": now,
            "changeCount": changeCount,
            "hasFirstResponder": field.isFirstResponder,
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            status.accessibilityValue = String(decoding: data, as: UTF8.self)
            let directory = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            )
            try data.write(to: directory.appendingPathComponent("niv-ab-host.json"), options: .atomic)
        } catch {
            status.accessibilityValue = "{\"status\":\"receipt_unavailable\"}"
        }
    }
}
