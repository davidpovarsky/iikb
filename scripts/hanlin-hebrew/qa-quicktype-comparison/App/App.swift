import SwiftUI
import UIKit

@main struct QAApp: App {
    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.environment["NIV_AB_CONTINUOUS"] == "1" {
                NivContinuousHost().ignoresSafeArea(.keyboard, edges: .bottom)
            } else {
                TestHost().ignoresSafeArea(.keyboard, edges: .bottom)
            }
        }
    }
}
struct TestHost: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TestController { TestController() }
    func updateUIViewController(_ vc: TestController, context: Context) {}
}
final class TestController: UIViewController {
    let field = UITextView()
    let nextButton = UIButton(type: .system)
    let reset = UIButton(type: .system)
    let info = UILabel()
    var index = 0
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        field.font = .systemFont(ofSize: 24)
        field.accessibilityIdentifier = "qa.field"
        field.keyboardType = .default
        field.autocorrectionType = .yes
        field.spellCheckingType = .yes
        field.autocapitalizationType = .none
        field.smartInsertDeleteType = .no
        field.textAlignment = .right
        field.semanticContentAttribute = .forceRightToLeft
        nextButton.setTitle("Next sample", for: .normal)
        nextButton.accessibilityIdentifier = "qa.next"
        nextButton.addTarget(self, action: #selector(advance), for: .touchUpInside)
        reset.setTitle("Reset sample", for: .normal)
        reset.accessibilityIdentifier = "qa.reset"
        reset.addTarget(self, action: #selector(showSample), for: .touchUpInside)
        info.accessibilityIdentifier = "qa.sample"
        let buttons = UIStackView(arrangedSubviews: [nextButton, reset, info])
        buttons.axis = .horizontal
        buttons.spacing = 20
        let stack = UIStackView(arrangedSubviews: [buttons, field])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            field.heightAnchor.constraint(equalToConstant: 145),
        ])
        showSample()
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.becomeFirstResponder()
    }
    @objc func advance() {
        index = min(index + 1, samples.count - 1)
        showSample()
    }
    @objc func showSample() {
        // Keep one focused field for all synthetic contexts; the typed portion still uses actual keyboard taps.
        field.text = samples[index].context
        field.selectedRange = NSRange(location: (field.text as NSString).length, length: 0)
        info.text = samples[index].id
        if !field.isFirstResponder { field.becomeFirstResponder() }
    }
}
