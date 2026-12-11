import CoreML
import Darwin
import Foundation

enum ProbeError: Error {
    case invalid(String)
}

struct NativeModelProbe {
    static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? UInt64(info.phys_footprint) : 0
    }
    static func peakRSS() -> UInt64 {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return UInt64(max(0, usage.ru_maxrss))
    }
    static func ms(_ start: UInt64) -> Double { Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6 }
    static func tensor(_ values: [Int], shape: [Int]) throws -> MLMultiArray {
        let a = try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: .int32)
        guard values.count == a.count else { throw ProbeError.invalid("tensor shape") }
        let p = a.dataPointer.bindMemory(to: Int32.self, capacity: a.count)
        for (i, v) in values.enumerated() { p[i] = Int32(v) }
        return a
    }
    static func floats(_ a: MLMultiArray) throws -> [Float] {
        let shape = a.shape.map(\.intValue)
        let strides = a.strides.map(\.intValue)
        var offsets = [0]
        for (dim, stride) in zip(shape, strides) {
            offsets = offsets.flatMap { old in (0..<dim).map { old + $0 * stride } }
        }
        guard offsets.count == a.count, let maxOffset = offsets.max() else { throw ProbeError.invalid("output shape") }
        if a.dataType == .float32 {
            let p = a.dataPointer.bindMemory(to: Float.self, capacity: maxOffset + 1)
            return offsets.map { p[$0] }
        }
        if a.dataType == .float16 {
            let p = a.dataPointer.bindMemory(to: Float16.self, capacity: maxOffset + 1)
            return offsets.map { Float(p[$0]) }
        }
        if a.dataType == .double {
            let p = a.dataPointer.bindMemory(to: Double.self, capacity: maxOffset + 1)
            return offsets.map { Float(p[$0]) }
        }
        throw ProbeError.invalid("output dtype")
    }
    static func top10(_ values: [Float]) -> [Int] {
        var ranked: [Int] = []
        for i in values.indices {
            if ranked.count == 10 && values[i] <= values[ranked[9]] { continue }
            let pos =
                ranked.firstIndex { values[i] > values[$0] || (values[i] == values[$0] && i < $0) } ?? ranked.count
            ranked.insert(i, at: pos)
            if ranked.count > 10 { ranked.removeLast() }
        }
        return ranked
    }
    static func run(
        kind: String, modelURL: URL, fixtureURL: URL, outputURL: URL, compute: String, limit: Int? = nil,
        tokenizer: DictaTokenizer? = nil
    ) throws -> [String: Any] {
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: fixtureURL)) as! [[String: Any]]
        let config = MLModelConfiguration()
        config.computeUnits = compute == "cpu" ? .cpuOnly : .all
        let startFootprint = footprint()
        let start = DispatchTime.now().uptimeNanoseconds
        let model = try MLModel(contentsOf: modelURL, configuration: config)
        let loadMs = ms(start)
        let afterLoad = footprint()
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        let f = try FileHandle(forWritingTo: outputURL)
        defer { try? f.close() }
        var peak = max(startFootprint, afterLoad)
        var first = 0.0
        var latency: [Double] = []
        let rows = Array(fixture.prefix(limit ?? fixture.count))
        for (i, row) in rows.enumerated() {
            try autoreleasepool {
                let refIDs = (row["input_ids"] as! [[Int]])[0]
                let refMask = (row["attention_mask"] as! [[Int]])[0]
                var ids = refIDs
                var mask = refMask
                if let tokenizer {
                    let text = (row["context"] as! String) + (kind == "mlm" ? "[MASK]" : (row["target"] as! String))
                    let encoded = tokenizer.encode(text)
                    ids = encoded.ids
                    mask = encoded.attention
                    guard ids == refIDs, mask == refMask else { throw ProbeError.invalid("raw token parity case \(i)") }
                }
                var inputs: [String: Any] = [
                    "input_ids": try tensor(ids, shape: [1, 32]), "attention_mask": try tensor(mask, shape: [1, 32]),
                ]
                if kind == "mlm" {
                    let expected = row["extra"] as! [Int]
                    let actual = tokenizer.flatMap { ids.firstIndex(of: $0.mask) }.map { [$0] } ?? expected
                    guard actual == expected else { throw ProbeError.invalid("mask index parity") }
                    inputs["mask_index"] = try tensor(actual, shape: [1])
                } else {
                    let expected = (row["extra"] as! [[[Int]]]).flatMap { $0 }.flatMap { $0 }
                    let actual = tokenizer?.prefixOptions(ids) ?? expected
                    guard actual == expected else { throw ProbeError.invalid("prefix option parity") }
                    inputs["prefix_options"] = try tensor(actual, shape: [1, 32, 8])
                }
                let provider = try MLDictionaryFeatureProvider(dictionary: inputs)
                let t = DispatchTime.now().uptimeNanoseconds
                let prediction = try model.prediction(from: provider)
                let elapsed = ms(t)
                if i == 0 { first = elapsed } else { latency.append(elapsed) }
                peak = max(peak, footprint())
                var result: [String: Any] = ["index": i, "latency_ms": elapsed]
                if kind == "mlm" {
                    guard let a = prediction.featureValue(for: "logits")?.multiArrayValue else {
                        throw ProbeError.invalid("missing logits")
                    }
                    let logits = try floats(a)
                    guard logits.count == 128000, logits.allSatisfy(\.isFinite) else {
                        throw ProbeError.invalid(
                            "logits shape=\(a.shape), count=\(logits.count), finite=\(logits.filter(\.isFinite).count)")
                    }
                    let target = (row["target_ids"] as! [Int])[0]
                    result["top10"] = top10(logits)
                    result["target_rank"] = logits.reduce(1) { $0 + ($1 > logits[target] ? 1 : 0) }
                    result["target_score"] = logits[target]
                } else {
                    guard let a = prediction.featureValue(for: "morph_logits")?.multiArrayValue,
                        let b = prediction.featureValue(for: "prefix_logits")?.multiArrayValue
                    else { throw ProbeError.invalid("missing joint logits") }
                    let morph = try floats(a)
                    let prefix = try floats(b)
                    guard morph.count == 32 * 65, prefix.count == 32 * 8 * 2, morph.allSatisfy(\.isFinite),
                        prefix.allSatisfy(\.isFinite)
                    else {
                        throw ProbeError.invalid("joint shape \(a.shape) \(b.shape)")
                    }
                    result["morph"] = morph
                    result["prefix"] = prefix
                }
                let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
                try f.write(contentsOf: data)
                try f.write(contentsOf: Data([10]))
            }
            peak = max(peak, footprint())
        }
        let sorted = latency.sorted()
        func q(_ p: Double) -> Double {
            sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]
        }
        return [
            "kind": kind, "compute": compute, "cases": rows.count, "load_ms": loadMs, "first_ms": first,
            "p50_ms": q(0.5), "p95_ms": q(0.95), "p99_ms": q(0.99),
            "baseline_footprint_bytes": startFootprint, "loaded_footprint_bytes": afterLoad,
            "sampled_peak_footprint_bytes": peak, "peak_rss_bytes": peakRSS(),
            "end_footprint_bytes": footprint(),
        ]
    }
}
