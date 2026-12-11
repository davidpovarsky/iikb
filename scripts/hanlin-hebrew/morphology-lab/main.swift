import Foundation

let args = CommandLine.arguments
let index = try DictaMorphologyIndex(url: URL(fileURLWithPath: args[1]))
let inputs = try JSONDecoder().decode([[String]].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
var values: [[DictaMorphologyIndex.Analysis]] = []
var elapsed: [Double] = []
for row in inputs {
    let t = DispatchTime.now().uptimeNanoseconds
    let r = try index.options(row[0], genre: row[1])
    elapsed.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
    values.append(r)
}
let enc = JSONEncoder()
enc.outputFormatting = [.sortedKeys]
try enc.encode(values).write(to: URL(fileURLWithPath: args[3]))
let sorted = elapsed.sorted()
print(
    "queries", inputs.count, "readings", values.reduce(0) { $0 + $1.count }, "p50ms", sorted[sorted.count / 2], "p95ms",
    sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))])
