import AVFoundation
import CoreML
import FluidAudio
import UIKit
import VoiceCore

/// `scripts/voiceprobe` times a registered model on `Documents/probe.wav`. Parakeets also report each part's load.
public nonisolated enum VoiceProbe {
    public static var asked: Bool { UserDefaults.standard.string(forKey: "iikbVoiceProbe") != nil }

    @MainActor public static func runIfAsked(then end: @escaping @MainActor () -> Void) {
        guard let name = UserDefaults.standard.string(forKey: "iikbVoiceProbe") else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        try? keepRunning()
        Task.detached {
            do { try await run(name) } catch { say("failed: \(error)") }
            say("done")
            await end()
        }
    }

    private static let engine = AVAudioEngine()

    /// Plays silence, so iOS doesn't suspend iikb when the probe launched it behind another app or a locked screen.
    @MainActor private static func keepRunning() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        try AVAudioSession.sharedInstance().setActive(true)
        let player = AVAudioPlayerNode()
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100)!
        silence.frameLength = 44_100
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        player.scheduleBuffer(silence, at: nil, options: .loops)
        player.play()
    }

    private static let log = URL.documentsDirectory.appendingPathComponent("probe.log")

    private static func say(_ line: String) {
        let line =
            "[probe \(Date.now.formatted(date: .omitted, time: .standard))] \(line) · thermal \(ProcessInfo.processInfo.thermalState.rawValue)\n"
        print(line, terminator: "")
        guard let file = try? FileHandle(forWritingTo: log) else {  // file: probe log
            try? Data(line.utf8).write(to: log)  // file: probe log
            return
        }
        file.seekToEndOfFile()
        file.write(Data(line.utf8))
        try? file.close()
    }

    private static func run(_ name: String) async throws {
        let clip = URL.documentsDirectory.appendingPathComponent("probe.wav")
        let samples = try AudioConverter().resampleAudioFile(clip)
        if name == "clean" { return removeUnified() }
        if name == "unified" || name == "unified-fp16" { return try await probeUnified(name, samples) }
        guard let model = await VoiceModel.models.first(where: { $0.id == name }) else {
            return say("failed: unknown voice model")
        }
        guard let version = model.version else {
            let began = Date.now
            let write: SpeechModel.Write
            switch model.app {
            case .ready(let writer): write = writer
            case .load(_, let load): write = try await load { _ in }
            }
            say("\(model.id) ready in \(seconds(since: began))")
            for _ in 0..<3 {
                let start = Date.now
                let text = try await write(samples)
                say("wrote \(text.count) characters in \(seconds(since: start))")
            }
            return
        }
        let units: MLComputeUnits =
            switch UserDefaults.standard.string(forKey: "iikbVoiceProbeUnits") {
            case "cpu": .cpuOnly
            case "gpu": .cpuAndGPU
            default: .cpuAndNeuralEngine
            }
        say("\(name), encoder on \(units.rawValue)")
        var began = Date.now
        let folder = try await AsrModels.download(to: version.folder, version: version)
        say("files there after \(seconds(since: began))")
        let parts = [
            (ModelNames.ASR.preprocessorFile, MLComputeUnits.cpuOnly),
            (ModelNames.ASR.decoderFile, .cpuAndNeuralEngine), (ModelNames.ASR.jointV3File, .cpuAndNeuralEngine),
            (ModelNames.ASR.encoderFile, units),
        ]
        for (file, unit) in parts {
            let config = MLModelConfiguration()
            config.computeUnits = unit
            began = .now
            _ = try await MLModel.load(contentsOf: folder.appendingPathComponent(file), configuration: config)
            say("\(file) loaded in \(seconds(since: began))")
        }
        began = .now
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        let models = try AsrModels.loadLocal(
            from: folder, version: version, configuration: config, encoderComputeUnits: units)
        let manager = AsrManager(config: .dictation)
        try await manager.loadModels(models)
        say("all loaded again in \(seconds(since: began))")
        try await write(samples, with: manager, name: name)
    }

    /// `unified` or `unified-fp16`: Parakeet Unified, the English Parakeet Anomaly's iikb uses, which iikb doesn't offer
    /// because on the iPhone Duo it never ran on the Neural Engine (AGENTS.md), loaded twice: the first time
    /// downloading and compiling it, the second from what the first left. Its download, a gigabyte or two, goes after.
    private static func probeUnified(_ name: String, _ samples: [Float]) async throws {
        defer { removeUnified() }
        let precision: UnifiedEncoderPrecision = name.hasSuffix("fp16") ? .fp16 : .int8
        say("\(name), \(precision.rawValue) encoder")
        var parakeet: UnifiedAsrManager?
        for pass in ["first", "second"] {
            let began = Date.now
            await parakeet?.cleanup()
            let loaded = UnifiedAsrManager(encoderPrecision: precision)
            try await loaded.loadModels()
            parakeet = loaded
            say("\(pass) load in \(seconds(since: began))")
        }
        try await write(samples, with: Unified(manager: parakeet!), name: name)
    }

    /// `clean`: what a Unified probe downloaded.
    private static func removeUnified() {
        let models = URL.applicationSupportDirectory.appending(path: "FluidAudio/Models")
        try? FileManager.default.removeItem(at: models.appending(path: Repo.parakeetUnified.folderName))
        say("removed Parakeet Unified's download")
    }

    private static func write(_ samples: [Float], with parakeet: any Parakeet, name: String) async throws {
        let dictation = await Transcriber(parakeet)
        for _ in 0..<3 {
            var began = Date.now
            let text = try await parakeet.hear(samples).text
            say("wrote \(Double(samples.count) / 16_000)s as is in \(seconds(since: began)): \(text)")
            began = .now
            let written = try await dictation.write(samples)
            say("wrote it as dictation does in \(seconds(since: began)): \(written)")
        }
    }

    private static func seconds(since date: Date) -> String {
        Date.now.timeIntervalSince(date).formatted(.number.precision(.fractionLength(2))) + "s"
    }
}

/// Parakeet Unified heard as the app hears a Parakeet.
private struct Unified: Parakeet {
    let manager: UnifiedAsrManager

    func hear(_ samples: [Float]) async throws -> ASRResult {
        try await manager.transcribeDetailed(samples)
    }
}
