import Foundation
import ImageCaptureCore
import AppKit

enum Link: Equatable {
    case searching, connecting(String), ready(String), problem(String)
}
struct CameraError: LocalizedError {
    let text: String
    init(_ t: String) { text = t }
    var errorDescription: String? { text }
}

/// Newest picture, kept apart from Camera so 20 fps updates don't redraw the whole window.
@MainActor final class FrameStore: ObservableObject {
    @Published var image: CGImage?
    var stamp = Date.distantPast
    /// The colour look. `image` is what gets recorded in OBS; `live` stays the plain camera picture, for measuring.
    @Published var grade: Grade = .off { didSet { redo() } }
    /// Colour correction on top of the look.
    @Published var adjust = Adjust.none { didSet { redo() } }
    private func redo() { if let raw { image = grade.apply(raw, adjust) } }
    private var raw: CGImage?
    func push(_ i: CGImage) { raw = i; image = grade.apply(i, adjust); stamp = Date() }
    /// A frame older than two seconds isn't "live" and must not be judged.
    var live: CGImage? { Date().timeIntervalSince(stamp) < 2 ? raw : nil }
    var graded: CGImage? { live == nil ? nil : image }
}

@MainActor final class Camera: NSObject, ObservableObject {
    @Published var link: Link = .searching
    @Published var props: [UInt16: SonyProp] = [:]
    @Published var recordingSince: Date?
    @Published var demo = false
    /// False when HDMI supplies the picture, so USB is left for control only.
    var wantsLiveView = true
    let frames: FrameStore

    private let browser = ICDeviceBrowser()
    private var device: ICCameraDevice?
    private var tid: UInt32 = 100
    private var loop: Task<Void, Never>?

    init(frames: FrameStore) { self.frames = frames; super.init() }

    var isReady: Bool { if case .ready = link { return true }; return false }
    var recording: Bool { props[Code.recState]?.current == 1 }
    var battery: Int? { props[Code.battery].map { Int($0.current) }.flatMap { (0...100).contains($0) ? $0 : nil } }
    var minutesLeft: Int? { props[Code.mediaTime].map { Int($0.current / 60) }.flatMap { $0 > 0 && $0 < 100_000 ? $0 : nil } }

    func value(_ s: Setting) -> String { props[s.code].map { s.label($0.current) } ?? "--" }
    func options(_ s: Setting) -> [String] {
        guard let p = props[s.code], p.writable else { return [] }
        var seen = Set<String>()
        return p.options.filter { s != .iso || ($0 >> 24) & 0xF == 0 }.map(s.label).filter { $0 != "--" && seen.insert($0).inserted }
    }

    // MARK: Connection

    func start() {
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)!
        browser.start()
        // Picks the link back up by itself after a hiccup, so nobody has to press Reconnect.
        Task { [weak self] in
            while let self {
                try? await Task.sleep(for: .seconds(6))
                if case .problem = self.link, self.device != nil, !self.demo { self.reconnect() }
            }
        }
    }

    func reconnect() {
        loop?.cancel(); device?.requestCloseSession(); device = nil; props = [:]; link = .searching
        browser.stop(); browser.start()
    }

    /// Lets go of the camera cleanly.
    func shutdown() { loop?.cancel(); device?.requestCloseSession(); browser.stop() }

    private func adopt(_ d: ICCameraDevice) {
        guard device == nil, !demo else { return }
        device = d
        d.delegate = self
        link = .connecting(d.name ?? "Camera")
        d.requestOpenSession()
    }

    private func handshake() async {
        guard let d = device else { return }
        let name = d.name ?? "Sony camera"
        do {
            _ = try await send(Op.sdioConnect, [1, 0, 0])
            _ = try await send(Op.sdioConnect, [2, 0, 0])
            for attempt in 1... {
                if let info = try? await send(Op.getExtDeviceInfo, [0x12C, 1]), info.count > 2 { break }
                if attempt == 10 { throw CameraError("no device info") }
                try await Task.sleep(for: .milliseconds(200))
            }
            _ = try await send(Op.sdioConnect, [3, 0, 0])
            for attempt in 1... {
                await refresh()
                if props[Setting.iso.code] != nil { break }
                if attempt == 10 { throw CameraError("no settings reported") }
                try await Task.sleep(for: .milliseconds(300))
            }
            // Give the computer control priority, where the body has that switch.
            if let p = props[Code.priority], p.writable, p.options.contains(1), p.current != 1 {
                _ = try? await send(Op.setProp, [UInt32(Code.priority)], out: p.encode(1))
            }
            link = .ready(name)
            run()
        } catch {
            link = .problem("Found \(name), but it isn't accepting control. Set its USB mode to Remote Shooting (PC Remote), then press Reconnect.")
        }
    }

    private func run() {
        loop?.cancel()
        loop = Task { [weak self] in
            var lastProps = Date.distantPast, failures = 0
            while !Task.isCancelled {
                guard let self, self.device != nil else { return }
                if Date().timeIntervalSince(lastProps) > 0.4 {
                    let ok = await self.refresh()
                    lastProps = Date()
                    failures = ok ? 0 : failures + 1
                    if failures > 8 { self.link = .problem("The camera stopped answering. Check the cable, then press Reconnect."); return }
                }
                if self.wantsLiveView, let data = try? await self.send(Op.getObject, [Code.liveViewHandle]),
                   let jpg = PTP.jpeg(in: data), let img = await decodeJPEG(jpg) {
                    self.frames.push(img)
                    try? await Task.sleep(for: .milliseconds(10))
                } else {
                    try? await Task.sleep(for: .milliseconds(60))
                }
            }
        }
    }

    @discardableResult private func refresh() async -> Bool {
        guard let data = try? await send(Op.getAllProps, []) else { return false }
        let p = PTP.parseProps(data)
        guard !p.isEmpty else { return false }
        setProps(p)
        return true
    }
    private func setProps(_ p: [UInt16: SonyProp]) {
        props = p
        if recording { if recordingSince == nil { recordingSince = Date() } } else { recordingSince = nil }
    }

    private func send(_ op: UInt16, _ params: [UInt32], out: Data? = nil) async throws -> Data {
        guard let device else { throw CameraError("The camera is not connected.") }
        tid &+= 1
        let cmd = PTP.command(op, params, tid: tid)
        return try await withCheckedThrowingContinuation { c in
            let once = Once()
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                if once.claim() { c.resume(throwing: CameraError("The camera didn't answer in time.")) }
            }
            device.requestSendPTPCommand(cmd, outData: out) { data, response, error in
                guard once.claim() else { return }
                if let error { return c.resume(throwing: error) }
                let r = [UInt8](response)
                let code = r.count >= 8 ? UInt16(r[6]) | UInt16(r[7]) << 8 : 0
                guard code == 0x2001 else { return c.resume(throwing: CameraError(String(format: "The camera refused (code 0x%04X).", code))) }
                c.resume(returning: data)
            }
        }
    }

    // MARK: Control

    /// Changes one setting and waits for the camera to report it back. Returns the value it really took.
    func set(_ s: Setting, to wanted: String) async throws -> String {
        if recording { throw CameraError("Settings are locked while recording.") }
        if s == .kelvin, value(.wb) != "Kelvin" { _ = try await set(.wb, to: "Kelvin") }
        if s == .kelvin { // The kelvin control unlocks a moment after white balance switches.
            for _ in 0..<10 where props[s.code]?.writable != true { try await Task.sleep(for: .milliseconds(150)) }
        }
        guard let p = props[s.code] else { throw CameraError("\(s.title) isn't available on this camera.") }
        guard let v = p.match(wanted, for: s) else { throw CameraError("\(s.title) can't be \(wanted) right now.") }
        if v == p.current { return s.label(v) }
        guard p.writable else { throw CameraError("\(s.title) is locked by the camera's current mode or lens.") }
        if demo {
            props[s.code]?.current = v
            if s == .wb { props[Setting.kelvin.code]?.writable = s.label(v) == "Kelvin" }
            return s.label(v)
        }
        _ = try await send(Op.setProp, [UInt32(s.code)], out: p.encode(v))
        for _ in 0..<14 {
            try await Task.sleep(for: .milliseconds(150))
            if props[s.code]?.current == v { return s.label(v) }
        }
        throw CameraError("\(s.title) stayed at \(value(s)); the camera didn't accept \(s.label(v)).")
    }

    // Start and stop run detached from the caller, so cancelling a take can't abandon a half-pressed button.
    func startRecording() async throws { try await Task { try await self.beginRecording() }.value }
    func stopRecording() async throws { try await Task { try await self.endRecording() }.value }

    private func beginRecording() async throws {
        if recording { return }
        guard isReady else { throw CameraError("Connect the FX3 by USB first.") }
        if demo { props[Code.recState]?.current = 1; recordingSince = Date(); return }
        try await button(2)
        if await waitFor(recording: true) { return }
        try await button(1)
        if await waitFor(recording: true) { return }
        throw CameraError("The camera didn't start recording. Check the card and that it's in movie mode.")
    }

    private func endRecording() async throws {
        if !recording { return }
        if demo { props[Code.recState]?.current = 0; recordingSince = nil; return }
        // Some bodies stop on release, others need a second full press.
        try await button(1)
        if await waitFor(recording: false) { return }
        try await button(2)
        try await Task.sleep(for: .milliseconds(200))
        try await button(1)
        if await waitFor(recording: false) { return }
        throw CameraError("The camera is still recording. Press REC on the camera to stop it.")
    }
    private func button(_ v: UInt16) async throws {
        _ = try await send(Op.control, [UInt32(Code.movieButton)], out: withUnsafeBytes(of: v.littleEndian) { Data($0) })
    }
    private func waitFor(recording want: Bool) async -> Bool {
        for _ in 0..<15 {
            if recording == want { return true }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return recording == want
    }

    // MARK: Demo

    func startDemo() {
        loop?.cancel(); device?.requestCloseSession(); device = nil
        demo = true; recordingSince = nil
        props = Demo.props()
        link = .ready("Demo camera")
        loop = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                guard let self, self.demo else { return }
                if self.wantsLiveView, let i = Demo.frame(self, tick: n) { self.frames.push(i) }
                n += 1
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
    func stopDemo() { loop?.cancel(); demo = false; recordingSince = nil; frames.image = nil; reconnect() }
}

final class Once: @unchecked Sendable {
    private let l = NSLock(); private var done = false
    func claim() -> Bool { l.lock(); defer { l.unlock() }; if done { return false }; done = true; return true }
}

func decodeJPEG(_ d: Data) async -> CGImage? {
    await Task.detached {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }.value
}

extension Camera: @preconcurrency ICDeviceBrowserDelegate, @preconcurrency ICCameraDeviceDelegate {
    func deviceBrowser(_ b: ICDeviceBrowser, didAdd d: ICDevice, moreComing: Bool) {
        guard let c = d as? ICCameraDevice else { return }
        // Sony's USB vendor number, so a plugged-in iPhone or SD card is never touched.
        if c.usbVendorID == 0x054C { adopt(c) }
    }
    func deviceBrowser(_ b: ICDeviceBrowser, didRemove d: ICDevice, moreGoing: Bool) { gone(d) }
    func didRemove(_ d: ICDevice) { gone(d) }
    private func gone(_ d: ICDevice) {
        guard d === device else { return }
        let was = recording
        loop?.cancel(); device = nil; props = [:]; recordingSince = nil
        link = was ? .problem("The cable came out mid-take. The camera may still be recording, so check it.") : .searching
    }
    func device(_ d: ICDevice, didOpenSessionWithError e: Error?) {
        if let e { link = .problem("Couldn't open the camera: \(e.localizedDescription)") } else { Task { await handshake() } }
    }
    func device(_ d: ICDevice, didCloseSessionWithError e: Error?) {}
    func deviceDidBecomeReady(withCompleteContentCatalog d: ICCameraDevice) {}
    func cameraDevice(_ c: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ c: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ c: ICCameraDevice, didReceiveThumbnail t: CGImage?, for i: ICCameraItem, error: Error?) {}
    func cameraDevice(_ c: ICCameraDevice, didReceiveMetadata m: [AnyHashable: Any]?, for i: ICCameraItem, error: Error?) {}
    func cameraDevice(_ c: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDeviceDidChangeCapability(_ c: ICCameraDevice) {}
    func cameraDevice(_ c: ICCameraDevice, didReceivePTPEvent e: Data) {}
    func cameraDeviceDidRemoveAccessRestriction(_ d: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ d: ICDevice) {}
}
