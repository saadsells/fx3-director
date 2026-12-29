import AVFoundation

/// What is different on every desk: the capture card, the microphone and where the light stands.
/// Read from ~/Library/Application Support/FX3 Director/rig.json when the app opens. Everything is optional. See docs/SETUP.md.
struct Rig: Decodable {
    /// Part of the capture card's name, e.g. "Cam Link". Empty: the first external video device that isn't a virtual camera or a phone.
    var captureCard = ""
    /// Part of the microphone's name, e.g. "NT-USB". Empty: the Mac's own choice.
    var microphone = ""
    /// Where the light is and what is on it, in plain words. The director reads this.
    var light = ""

    private enum Key: String, CodingKey { case captureCard, microphone, light }
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        captureCard = try c.decodeIfPresent(String.self, forKey: .captureCard) ?? ""
        microphone = try c.decodeIfPresent(String.self, forKey: .microphone) ?? ""
        light = try c.decodeIfPresent(String.self, forKey: .light) ?? ""
    }

    static let mine: Rig = {
        let f = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FX3 Director/rig.json")
        guard let d = try? Data(contentsOf: f) else { return Rig() }
        do { return try JSONDecoder().decode(Rig.self, from: d) } catch { print("rig.json couldn't be read, so it was ignored: \(error)"); return Rig() }
    }()

    var lightText: String {
        light.isEmpty
            ? "You have not been told where the light stands or what is on it. Read its direction and softness from the picture, and ask the person once if you need to know."
            : "Where the light is now: \(light) Even where a set describes another position, ask at most once for it to be moved; otherwise work with brightness and colour. If the pictures show it was moved, go by the pictures."
    }

    func fitsMicrophone(_ name: String) -> Bool { !microphone.isEmpty && name.localizedCaseInsensitiveContains(microphone) }
    func fitsCard(_ name: String) -> Bool {
        if !captureCard.isEmpty { return name.localizedCaseInsensitiveContains(captureCard) }
        return !["virtual", "iphone", "ipad", "desk view"].contains { name.localizedCaseInsensitiveContains($0) }
    }
    /// The HDMI capture card, if one is plugged in.
    var card: AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices.first { fitsCard($0.localizedName) }
    }
}
