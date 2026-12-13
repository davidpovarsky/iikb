import Foundation

@main struct WhisperTest {
    static func recording(_ name: String) throws -> [Float] {
        let data = try Data(contentsOf: URL(filePath: name))
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    static func main() async throws {
        let model = try Whisper(at: URL(filePath: "small.bin"))
        let jfk = try recording("jfk.pcm")
        let long = try recording("long.pcm")
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await model.write(jfk)
        }
        do {
            _ = try await cancelled.value
            fatalError("Transcribed after cancellation")
        } catch is CancellationError {}

        let silence = try await model.write(Array(repeating: 0, count: 16_000))
        precondition(silence.isEmpty, silence)
        let noise = try await model.write(recording("noise.pcm"))
        precondition(noise.isEmpty, noise)
        let speech = try await model.write(long).lowercased()
        precondition(
            speech.contains("great sadness") && speech.contains("columbia") && speech.contains("mccool"), speech)
        let french = try await model.write(recording("french.pcm")).lowercased()
        precondition(french.contains("dictée numéro"), french)
        let short = try await model.write(Array(jfk[22_400..<51_200])).lowercased()
        precondition(short.contains("fellow americans"), short)
        let quiet = try await model.write(jfk.map { $0 / 100 }).lowercased()
        precondition(quiet.contains("ask not what your country can do for you"), quiet)
        precondition(quiet.contains("what you can do for your country"), quiet)
        print("Whisper Small passed cancellation, silence, noise, 48 s across windows, French, short and quiet English")
    }
}
