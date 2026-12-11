import Foundation

do {
    let args = CommandLine.arguments
    guard args.count == 7 else { throw ProbeError.invalid("usage: probe kind modelc fixtures results metrics cpu|all") }
    let result = try NativeModelProbe.run(
        kind: args[1], modelURL: URL(fileURLWithPath: args[2]), fixtureURL: URL(fileURLWithPath: args[3]),
        outputURL: URL(fileURLWithPath: args[4]), compute: args[6])
    let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: URL(fileURLWithPath: args[5]))
    print(String(decoding: data, as: UTF8.self))
} catch {
    fputs("PROBE FAILED: \(error)\n", stderr)
    exit(1)
}
