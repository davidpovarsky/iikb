import AVFAudio
import VoiceCore
import KeyboardStore
import Foundation
import Testing

@testable import FullKeyboard

struct LocalDictationTests {
    @Test func automaticTakesAWiredOrUSBMicrophoneNeverBluetooth() {
        let builtIn = (port: AVAudioSession.Port.builtInMic, name: "iPhone Microphone")
        let wired = (port: AVAudioSession.Port.headsetMic, name: "Headset Microphone")
        let usb = (port: AVAudioSession.Port.usbAudio, name: "USB Audio")
        let bluetooth = (port: AVAudioSession.Port.bluetoothHFP, name: "AirPods")
        let car = (port: AVAudioSession.Port.carAudio, name: "CarPlay")
        #expect(LocalDictation.automaticMicrophone(of: [builtIn, usb, wired]) == "Headset Microphone")
        #expect(LocalDictation.automaticMicrophone(of: [builtIn, usb]) == "USB Audio")
        #expect(LocalDictation.automaticMicrophone(of: [builtIn, bluetooth, car]) == nil)
    }

    @Test func parakeetIsNeverUsedForHebrewRegardlessOfPreference() {
        for model in SpeechModel.allCases {
            #expect(model.usesApple(for: "he_IL"))
            #expect(model.usesApple(for: "he-IL"))
        }
        #expect(!SpeechModel.v3.usesApple(for: "en_US"))
        #expect(!SpeechModel.ultra.usesApple(for: "en_GB"))
        #expect(SpeechModel.apple.usesApple(for: "en_US"))
    }

    @Test func recoveryLocaleIsStoredWithoutChangingTheWav() throws {
        let sound = URL.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        defer {
            try? FileManager.default.removeItem(at: sound)
            Recording.removeLocale(for: sound)
        }
        let samples = [Float](repeating: 0.02, count: 1600)
        try Recording.write(samples, to: sound)
        let before = try Data(contentsOf: sound)
        Recording.saveLocale("he_IL", for: sound)
        #expect(Recording.locale(of: sound) == "he_IL")
        #expect(try Data(contentsOf: sound) == before)
        Recording.removeLocale(for: sound)
        #expect(Recording.locale(of: sound) == nil)
    }
}
