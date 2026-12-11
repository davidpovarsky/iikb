import Foundation

@main struct TokenizerCheck {
    static func main() throws {
        let a = CommandLine.arguments
        let tok = try DictaTokenizer(url: URL(fileURLWithPath: a[1]))
        let fixtures =
            try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: a[2]))) as! [[String: Any]]
        let result = try tok.verify(kind: a[3], fixtures: fixtures)
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    }
}
