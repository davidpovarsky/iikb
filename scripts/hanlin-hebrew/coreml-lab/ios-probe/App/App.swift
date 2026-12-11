import CoreML
import Foundation
import UIKit

@main
final class ProbeApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Probe", sessionRole: connectingSceneSession.role)
        config.delegateClass = ProbeScene.self
        return config
    }
}
final class ProbeScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(
        _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let controller = UIViewController()
        controller.view.backgroundColor = .systemBackground
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = "Niv Dicta Core ML validation"
        label.accessibilityIdentifier = "niv.probe.status"
        controller.view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -20),
        ])
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        if ProcessInfo.processInfo.arguments.contains("--keyboard-test") {
            let field = UITextView()
            field.translatesAutoresizingMaskIntoConstraints = false
            field.accessibilityIdentifier = "dicta.host.field"
            field.font = UIFont.systemFont(ofSize: 24)
            field.backgroundColor = .tertiarySystemBackground
            controller.view.addSubview(field)
            NSLayoutConstraint.activate([
                field.topAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.topAnchor, constant: 30),
                field.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 20),
                field.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -20),
                field.heightAnchor.constraint(equalToConstant: 150),
            ])
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let base = Bundle.main.resourceURL!
            let results = fm.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent(
                "ProbeResults", isDirectory: true)
            do {
                try fm.createDirectory(at: results, withIntermediateDirectories: true)
                let tokenizer = try DictaTokenizer(url: base.appendingPathComponent("ProbeData/tokenizer.json"))
                var report: [[String: Any]] = []
                for kind in ["mlm", "joint"] {
                    let folder = base.appendingPathComponent("ProbeData/" + kind)
                    for fmt in ["fp16", "int8", "int4"] {
                        let name = kind + "-" + fmt + "-cpu"
                        let stats = try autoreleasepool {
                            try NativeModelProbe.run(
                                kind: kind,
                                modelURL: folder.appendingPathComponent(fmt + ".mlmodelc"),
                                fixtureURL: folder.appendingPathComponent("fixtures.json"),
                                outputURL: results.appendingPathComponent(name + ".jsonl"), compute: "cpu",
                                tokenizer: tokenizer)
                        }
                        let data = try JSONSerialization.data(
                            withJSONObject: stats, options: [.prettyPrinted, .sortedKeys])
                        try data.write(to: results.appendingPathComponent(name + "-metrics.json"), options: .atomic)
                        report.append(["kind": kind, "format": fmt, "metrics": stats])
                        DispatchQueue.main.async { label.text = "Niv Dicta: completed " + name }
                    }
                }
                let data = try JSONSerialization.data(
                    withJSONObject: ["status": "PASS", "runs": report], options: [.prettyPrinted, .sortedKeys])
                try data.write(to: results.appendingPathComponent("complete.json"), options: .atomic)
                DispatchQueue.main.async { label.text = "PASS — six Core ML formats, 720 raw-text cases" }
            } catch {
                let data = try? JSONSerialization.data(withJSONObject: [
                    "status": "FAILED", "error": String(describing: error),
                ])
                try? data?.write(to: results.appendingPathComponent("complete.json"), options: .atomic)
                DispatchQueue.main.async { label.text = "FAIL: " + String(describing: error) }
            }
        }
    }
}
