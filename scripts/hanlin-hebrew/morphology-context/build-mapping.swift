import Foundation

/// Local research driver. Source rows and the original lookup implementation are unchanged.
@main
enum BuildVerbMapping {
    struct VerbClass: Codable, Hashable {
        let lemmaID: Int64
        let prefix: String
        let function: String
        let binyan: String
        let tense: String
    }

    static func main() throws {
        guard CommandLine.arguments.count == 4 else {
            throw NSError(
                domain: "VerbMapping", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Expected database, vocabulary and NEW output directory"])
        }
        let database = URL(fileURLWithPath: CommandLine.arguments[1])
        let vocabulary = URL(fileURLWithPath: CommandLine.arguments[2])
        let output = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw NSError(
                domain: "VerbMapping", code: 2, userInfo: [NSLocalizedDescriptionKey: "Output already exists"])
        }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        let words = try String(contentsOf: vocabulary, encoding: .utf8).split(separator: "\n")
        guard words.count <= 650_000 else {
            throw NSError(
                domain: "VerbMapping", code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Vocabulary exceeds the fixed research budget"])
        }
        let index = try DictaMorphologyIndex(url: database)
        let mappingURL = output.appendingPathComponent("mapping.jsonl")
        FileManager.default.createFile(atPath: mappingURL.path, contents: nil)
        let mapping = try FileHandle(forWritingTo: mappingURL)
        defer { try? mapping.close() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let began = Date()
        var counts: [String: Int] = [:]
        var classes = Set<VerbClass>()
        var analysesSeen = 0
        let finite: Set<String> = ["PAST", "PRESENT", "FUTURE"]
        for (position, source) in words.enumerated() {
            let word = String(source)
            let selected: VerbClass? = try autoreleasepool {
                guard !word.isEmpty, word.count <= 48 else {
                    counts["bounded_input_abstention", default: 0] += 1
                    return nil
                }
                let all = try index.options(word, genre: "Modern")
                analysesSeen += all.count
                guard let best = all.first else {
                    counts["no_analysis", default: 0] += 1
                    return nil
                }
                let top = all.filter { $0.rank == best.rank }
                guard
                    top.allSatisfy({
                        $0.morphology["pos"] == "VERB" && finite.contains($0.morphology["tense"] ?? "")
                    })
                else {
                    counts["not_unambiguously_finite_verb", default: 0] += 1
                    return nil
                }
                guard
                    top.allSatisfy({
                        $0.lemmaID >= 0 && $0.morphology["binyan"] != nil
                            && $0.morphology["suffix_function"] == nil
                            && $0.flags["artificial"] != true && $0.flags["inversive_vav"] != true
                            && $0.flags["aramaic"] != true
                    })
                else {
                    counts["unsupported_reading", default: 0] += 1
                    return nil
                }
                let choices = Set(
                    top.map { analysis in
                        VerbClass(
                            lemmaID: analysis.lemmaID, prefix: analysis.prefix,
                            function: analysis.function?.sorted { $0.key < $1.key }.map {
                                "\($0.key)=\($0.value ? 1 : 0)"
                            }.joined(separator: ",") ?? "-",
                            binyan: analysis.morphology["binyan"]!,
                            tense: analysis.morphology["tense"]!)
                    })
                guard choices.count == 1 else {
                    counts["ambiguous_verb_class", default: 0] += 1
                    return nil
                }
                return choices.first
            }
            if let selected {
                struct Row: Encodable {
                    let word: String
                    let verbClass: VerbClass
                }
                var data = try encoder.encode(Row(word: word, verbClass: selected))
                data.append(0x0A)
                try mapping.write(contentsOf: data)
                counts["mapped", default: 0] += 1
                classes.insert(selected)
            }
            if (position + 1) % 25_000 == 0 {
                print("PROGRESS", position + 1, "of", words.count, "mapped", counts["mapped", default: 0])
                fflush(stdout)
            }
        }
        let receipt: [String: Any] = [
            "scope": "All modern lexicon and train vocabulary only; no evaluation inputs",
            "vocabulary": words.count, "analyses": analysesSeen,
            "counts": counts, "classes": classes.count,
            "seconds": Date().timeIntervalSince(began),
            "recipe":
                "All highest-ranked Modern analyses must agree on finite VERB lemmaID, prefix/function, binyan and tense. Person/gender/number omitted; suffix object, artificial, inversive and Aramaic readings abstain.",
        ]
        let data = try JSONSerialization.data(withJSONObject: receipt, options: [.sortedKeys, .prettyPrinted])
        try data.write(to: output.appendingPathComponent("receipt.json"), options: .atomic)
        print(String(decoding: data, as: UTF8.self))
    }
}
