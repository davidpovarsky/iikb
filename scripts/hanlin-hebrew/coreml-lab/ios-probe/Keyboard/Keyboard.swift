import CoreML
import UIKit

final class ProbeKeyboard: UIInputViewController {
    private let result = UILabel()
    private let run = UIButton(type: .system)
    private var busy = false

    override func viewDidLoad() {
        super.viewDidLoad()
        let globe = UIButton(type: .system)
        globe.setTitle("Next keyboard", for: .normal)
        globe.accessibilityIdentifier = "dicta.probe.globe"
        globe.addTarget(self, action: #selector(advanceToNextInputMode), for: .touchUpInside)
        let insert = UIButton(type: .system)
        insert.setTitle("Sample Hebrew", for: .normal)
        insert.accessibilityIdentifier = "dicta.probe.sample"
        insert.addTarget(self, action: #selector(insertSample), for: .touchUpInside)
        run.setTitle("Run Dicta INT8", for: .normal)
        run.accessibilityIdentifier = "dicta.probe.run"
        run.addTarget(self, action: #selector(runProbe), for: .touchUpInside)
        result.numberOfLines = 0
        result.textAlignment = .center
        result.accessibilityIdentifier = "dicta.probe.result"
        result.text = "READY"
        let stack = UIStackView(arrangedSubviews: [globe, insert, run, result])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .secondarySystemBackground
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -6),
        ])
        view.heightAnchor.constraint(equalToConstant: 220).isActive = true
    }
    @objc private func insertSample() { textDocumentProxy.insertText("הילדה הייתה ") }
    @objc private func runProbe() {
        guard !busy else { return }
        guard let context = textDocumentProxy.documentContextBeforeInput, !context.isEmpty else {
            result.text = "NO CONTEXT"
            return
        }
        busy = true
        run.isEnabled = false
        result.text = "RUNNING"
        let contextCopy = String(context.suffix(500))
        DispatchQueue.global(qos: .userInitiated).async {
            let baseline = NativeModelProbe.footprint()
            do {
                let root = Bundle.main.resourceURL!.appendingPathComponent("KeyboardData")
                let tok = try DictaTokenizer(url: root.appendingPathComponent("tokenizer.json"))
                let cfg = MLModelConfiguration()
                cfg.computeUnits = .cpuOnly
                var peak = NativeModelProbe.footprint()
                var top: String = ""
                var tag: String = ""
                var mlmMs = 0.0
                var jointMs = 0.0
                try autoreleasepool {
                    let model = try MLModel(
                        contentsOf: root.appendingPathComponent("mlm/int8.mlmodelc"), configuration: cfg)
                    let e = tok.encode(contextCopy + "[MASK]")
                    guard let index = e.ids.firstIndex(of: tok.mask) else { throw ProbeError.invalid("mask") }
                    let input = try MLDictionaryFeatureProvider(dictionary: [
                        "input_ids": NativeModelProbe.tensor(e.ids, shape: [1, 32]),
                        "attention_mask": NativeModelProbe.tensor(e.attention, shape: [1, 32]),
                        "mask_index": NativeModelProbe.tensor([index], shape: [1]),
                    ])
                    let t = DispatchTime.now().uptimeNanoseconds
                    let y = try model.prediction(from: input)
                    mlmMs = NativeModelProbe.ms(t)
                    let logits = try NativeModelProbe.floats(y.featureValue(for: "logits")!.multiArrayValue!)
                    guard logits.count == 128000, logits.allSatisfy(\.isFinite) else {
                        throw ProbeError.invalid("mlm logits")
                    }
                    top = NativeModelProbe.top10(logits).compactMap { tok.idToToken[$0] }.prefix(3).joined(
                        separator: " / ")
                    peak = max(peak, NativeModelProbe.footprint())
                }
                try autoreleasepool {
                    let model = try MLModel(
                        contentsOf: root.appendingPathComponent("joint/int8.mlmodelc"), configuration: cfg)
                    let e = tok.encode(contextCopy)
                    let input = try MLDictionaryFeatureProvider(dictionary: [
                        "input_ids": NativeModelProbe.tensor(e.ids, shape: [1, 32]),
                        "attention_mask": NativeModelProbe.tensor(e.attention, shape: [1, 32]),
                        "prefix_options": NativeModelProbe.tensor(tok.prefixOptions(e.ids), shape: [1, 32, 8]),
                    ])
                    let t = DispatchTime.now().uptimeNanoseconds
                    let y = try model.prediction(from: input)
                    jointMs = NativeModelProbe.ms(t)
                    let logits = try NativeModelProbe.floats(y.featureValue(for: "morph_logits")!.multiArrayValue!)
                    let prefix = try NativeModelProbe.floats(y.featureValue(for: "prefix_logits")!.multiArrayValue!)
                    guard logits.count == 32 * 65, prefix.count == 32 * 8 * 2, logits.allSatisfy(\.isFinite),
                        prefix.allSatisfy(\.isFinite)
                    else { throw ProbeError.invalid("joint logits") }
                    let last = max(1, e.attention.reduce(0, +) - 2)
                    let names = [
                        "DET", "NOUN", "VERB", "CCONJ", "ADP", "PRON", "PUNCT", "ADJ", "ADV", "SCONJ", "NUM", "PROPN",
                        "AUX", "X", "INTJ", "SYM",
                    ]
                    let start = last * 65 + 6
                    let pos = (0..<16).max { logits[start + $0] < logits[start + $1] }!
                    tag = names[pos]
                    peak = max(peak, NativeModelProbe.footprint())
                }
                let msg =
                    "PASS \(top) POS \(tag)\nMLM \(String(format:"%.1f",mlmMs))ms Joint \(String(format:"%.1f",jointMs))ms\nFootprint \(baseline/1_000_000)→\(peak/1_000_000) MB"
                DispatchQueue.main.async {
                    self.result.text = msg
                    self.busy = false
                    self.run.isEnabled = true
                }
            } catch {
                DispatchQueue.main.async {
                    self.result.text = "FAIL: " + String(describing: error)
                    self.busy = false
                    self.run.isEnabled = true
                }
            }
        }
    }
}
