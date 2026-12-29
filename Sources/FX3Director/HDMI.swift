@preconcurrency import AVFoundation
import CoreImage

/// Picture from an HDMI capture card. View only: settings and record still go over USB.
@MainActor final class HDMI: NSObject, ObservableObject {
    @Published var devices: [AVCaptureDevice] = []
    @Published var activeID: String?
    @Published var error: String?
    let frames: FrameStore
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "hdmi")
    private let sink = Sink()

    init(frames: FrameStore) {
        self.frames = frames
        super.init()
        sink.deliver = { [weak self] img in
            DispatchQueue.main.async { MainActor.assumeIsolated { if self?.activeID != nil { self?.frames.push(Grade.off.apply(img, hdmi: true)) } } }
        }
        rescan()
    }
    func rescan() {
        devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
    }
    func use(_ d: AVCaptureDevice) async {
        error = nil
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            error = "Allow FX3 Director under System Settings > Privacy & Security > Camera."; return
        }
        do {
            let input = try AVCaptureDeviceInput(device: d)
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput); session.outputs.forEach(session.removeOutput)
            let out = AVCaptureVideoDataOutput()
            out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            out.alwaysDiscardsLateVideoFrames = true
            out.setSampleBufferDelegate(sink, queue: queue)
            guard session.canAddInput(input), session.canAddOutput(out) else { session.commitConfiguration(); throw CameraError("That capture device can't be used.") }
            session.addInput(input); session.addOutput(out)
            session.commitConfiguration()
            activeID = d.uniqueID
            let s = session
            queue.async { s.startRunning() }
        } catch { self.error = error.localizedDescription }
    }
    func stop() { activeID = nil; let s = session; queue.async { s.stopRunning() } }

    private final class Sink: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
        var deliver: ((CGImage) -> Void)?
        private let ctx = CIContext(); private var last = Date.distantPast
        func captureOutput(_ o: AVCaptureOutput, didOutput sb: CMSampleBuffer, from c: AVCaptureConnection) {
            guard Date().timeIntervalSince(last) > 0.03, let pb = CMSampleBufferGetImageBuffer(sb) else { return }
            last = Date()
            var i = CIImage(cvPixelBuffer: pb)
            let k = min(1, 1280 / i.extent.width)
            i = i.transformed(by: .init(scaleX: k, y: k))
            if let cg = ctx.createCGImage(i, from: i.extent) { deliver?(cg) }
        }
    }
}
