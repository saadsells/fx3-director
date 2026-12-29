import AVFoundation
import CoreAudio

/// The director's spoken voice.
@MainActor final class Voice {
    private let synth = AVSpeechSynthesizer()
    /// The most natural English voice installed on this Mac.
    static let best: AVSpeechSynthesisVoice? = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice) }
        .max { ($0.quality.rawValue, $0.language == "en-GB" ? 1 : 0) < ($1.quality.rawValue, $1.language == "en-GB" ? 1 : 0) }
    static func utterance(_ t: String) -> AVSpeechUtterance { let u = AVSpeechUtterance(string: t); u.voice = best; u.rate = 0.5; return u }
    func speak(_ t: String) { synth.speak(Self.utterance(t)) }
    func stop() { synth.stopSpeaking(at: .immediate) }
    var isSpeaking: Bool { synth.isSpeaking }
    func finish() async throws {
        try await Task.sleep(for: .milliseconds(300))
        while synth.isSpeaking { try await Task.sleep(for: .milliseconds(150)) }
    }

    static var onHeadphones: Bool { let o = output.lowercased(); return ["airpods", "headphone", "beats", "buds", "wh-", "wf-"].contains { o.contains($0) } }

    /// True while a browser or calling app is using a microphone, so what they say is meant for someone else.
    static var inCall: Bool {
        guard #available(macOS 14.2, *) else { return false }
        func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain) }
        var a = address(kAudioHardwarePropertyProcessObjectList), n = UInt32(0)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n) == noErr, n > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / 4)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &ids) == noErr else { return false }
        let apps = ["safari", "webkit", "chrome", "firefox", "mozilla", "thebrowser", "edgemac", "brave", "whatsapp", "zoom.us", "teams", "facetime", "avconference"]
        return ids.contains { id in
            var on = UInt32(0), m = UInt32(4), r = address(kAudioProcessPropertyIsRunningInput)
            guard AudioObjectGetPropertyData(id, &r, 0, nil, &m, &on) == noErr, on == 1 else { return false }
            var name: Unmanaged<CFString>?; m = UInt32(MemoryLayout<Unmanaged<CFString>?>.size); r = address(kAudioProcessPropertyBundleID)
            guard AudioObjectGetPropertyData(id, &r, 0, nil, &m, &name) == noErr, let b = (name?.takeRetainedValue() as String?)?.lowercased() else { return false }
            return apps.contains { b.contains($0) }
        }
    }

    /// Where the Mac's sound goes, so "I can't hear it" has an obvious answer.
    static var output: String {
        var id = AudioDeviceID(0), n = UInt32(4)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &id) == noErr else { return "unknown" }
        var name: Unmanaged<CFString>?; n = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        a.mSelector = kAudioObjectPropertyName
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &name) == noErr, let s = name?.takeRetainedValue() else { return "unknown" }
        return s as String
    }
}
