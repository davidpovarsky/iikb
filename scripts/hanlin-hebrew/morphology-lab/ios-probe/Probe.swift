import Darwin
import Foundation
import SwiftUI

@main struct MorphologyProbeApp: App {
    var body: some Scene {
        WindowGroup {
            Text("Niv · Dicta morphology validation").task { await run() }
        }
    }
    func run() async {
        await Task.detached(priority: .userInitiated) {
            let base = Bundle.main.bundleURL.appendingPathComponent("ProbeData")
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            func footprint() -> UInt64 {
                var i = task_vm_info_data_t()
                var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
                let rc = withUnsafeMutablePointer(to: &i) {
                    $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
                        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n)
                    }
                }
                return rc == KERN_SUCCESS ? UInt64(i.phys_footprint) : 0
            }
            let baseline = footprint()
            var peak = baseline
            do {
                let idx = try DictaMorphologyIndex(url: base.appendingPathComponent("dicta-full.sqlite"))
                let inputs = try JSONDecoder().decode(
                    [[String]].self, from: Data(contentsOf: base.appendingPathComponent("queries.json")))
                let path = dir.appendingPathComponent("native-results.jsonl")
                FileManager.default.createFile(atPath: path.path, contents: nil)
                let f = try FileHandle(forWritingTo: path)
                defer { try? f.close() }
                var elapsed: [Double] = []
                var count = 0
                let enc = JSONEncoder()
                enc.outputFormatting = [.sortedKeys]
                for row in inputs {
                    try autoreleasepool {
                        let t = DispatchTime.now().uptimeNanoseconds
                        let a = try idx.options(row[0], genre: row[1])
                        elapsed.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
                        count += a.count
                        try f.write(contentsOf: enc.encode(a))
                        try f.write(contentsOf: Data([10]))
                        peak = max(peak, footprint())
                    }
                }
                let s = elapsed.sorted()
                let stats: [String: Any] = [
                    "status": "PASS", "cases": inputs.count, "readings": count,
                    "p95_ms": s[min(s.count - 1, Int(Double(s.count) * 0.95))], "baseline_footprint_bytes": baseline,
                    "sampled_peak_footprint_bytes": peak,
                ]
                try JSONSerialization.data(withJSONObject: stats, options: [.prettyPrinted, .sortedKeys]).write(
                    to: dir.appendingPathComponent("complete.json"), options: .atomic)
            } catch {
                let stats = ["status": "FAIL", "error": String(describing: error)]
                try? JSONSerialization.data(withJSONObject: stats).write(
                    to: dir.appendingPathComponent("complete.json"), options: .atomic)
            }
        }.value
    }
}
