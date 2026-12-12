import AVFoundation
import AppKit
import CoreImage
import SwiftUI
import Vision
import NutritionCore

/// The Mac's camera, read a few times a second for barcodes and nutrition labels.
///
/// Mirroring: the preview is NOT mirrored by default, so a label's text reads the right way round on screen (a FaceTime camera preview
/// is normally a mirror, which turns label text backwards). The Mirror switch flips it back for people who find a mirror easier to
/// aim. Vision always reads the camera's own, unmirrored frames, so scanning works either way.
@MainActor @Observable
final class MacCamera {
    enum Access { case unknown, granted, denied }

    struct Reading: Sendable {
        var barcodes: [String]
        var lines: [String]
    }

    let session = AVCaptureSession()
    private(set) var access = Access.unknown
    private(set) var devices: [AVCaptureDevice] = []
    var deviceID: String? { didSet { if oldValue != deviceID { configure() } } }
    var mirrored = false { didSet { onMirrorChange?(mirrored) } }
    /// Set by the preview view so it can flip its layer.
    var onMirrorChange: ((Bool) -> Void)?

    private let reader = FrameReader()
    private let sessionQueue = DispatchQueue(label: "MacCamera.session")

    /// Each frame's barcodes and text lines, on the main actor.
    func start(onReading: @escaping @MainActor (Reading) -> Void) async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: access = .granted
        case .notDetermined: access = await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
        default: access = .denied
        }
        guard access == .granted else { return }
        reader.onReading = { r in Task { @MainActor in onReading(r) } }
        refreshDevices()
        if deviceID == nil { deviceID = devices.first?.uniqueID } else { configure() }
    }

    func stop() {
        let s = session
        sessionQueue.async { if s.isRunning { s.stopRunning() } }
    }

    func pause(_ paused: Bool) { reader.paused = paused }

    /// The built-in FaceTime camera first, then an external webcam or an iPhone used as a Continuity Camera.
    func refreshDevices() {
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                                     mediaType: .video, position: .unspecified).devices
        devices = found.sorted { rank($0) < rank($1) }
    }

    private func rank(_ d: AVCaptureDevice) -> Int {
        switch d.deviceType {
        case .builtInWideAngleCamera: 0
        case .continuityCamera: 1
        default: 2
        }
    }

    private func configure() {
        guard let id = deviceID, let device = devices.first(where: { $0.uniqueID == id }) else { return }
        let s = session, reader = reader
        sessionQueue.async {
            s.beginConfiguration()
            s.sessionPreset = .high
            for input in s.inputs { s.removeInput(input) }
            for output in s.outputs { s.removeOutput(output) }
            if let input = try? AVCaptureDeviceInput(device: device), s.canAddInput(input) { s.addInput(input) }
            let out = AVCaptureVideoDataOutput()
            out.alwaysDiscardsLateVideoFrames = true
            out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            out.setSampleBufferDelegate(reader, queue: reader.queue)
            if s.canAddOutput(out) { s.addOutput(out) }
            s.commitConfiguration()
            if !s.isRunning { s.startRunning() }
        }
    }
}

/// Runs Vision on frames, off the main thread, about four frames a second.
final class FrameReader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "MacCamera.frames")
    var onReading: (@Sendable (MacCamera.Reading) -> Void)?
    var paused = false
    private var last = Date.distantPast

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !paused, Date().timeIntervalSince(last) >= 0.25, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        last = Date()

        let barcodes = VNDetectBarcodesRequest()
        barcodes.symbologies = [.ean13, .ean8, .upce, .code128, .itf14]
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up).perform([barcodes, text])) != nil else { return }

        var seen = Set<String>()
        let codes = (barcodes.results ?? []).compactMap(\.payloadStringValue).filter { seen.insert($0).inserted }

        // Vision boxes are normalized with the origin at the bottom left; LabelRows wants top-left boxes. Pixel units keep its
        // same-row tolerance sensible.
        let w = Double(CVPixelBufferGetWidth(buffer)), h = Double(CVPixelBufferGetHeight(buffer))
        let items: [(text: String, box: CGRect)] = (text.results ?? []).compactMap { o in
            guard let s = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return (s, CGRect(x: b.minX * w, y: (1 - b.maxY) * h, width: b.width * w, height: b.height * h))
        }
        onReading?(MacCamera.Reading(barcodes: codes, lines: LabelRows.lines(items)))
    }
}

/// The live preview.
struct CameraPreview: NSViewRepresentable {
    let camera: MacCamera

    func makeNSView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.layer = AVCaptureVideoPreviewLayer(session: camera.session)
        v.wantsLayer = true
        v.previewLayer?.videoGravity = .resizeAspectFill
        v.setMirrored(camera.mirrored)
        camera.onMirrorChange = { [weak v] m in v?.setMirrored(m) }
        return v
    }

    func updateNSView(_ v: PreviewView, context: Context) { v.setMirrored(camera.mirrored) }

    final class PreviewView: NSView {
        var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
        private var mirrored = false
        private var observer: NSObjectProtocol?

        func setMirrored(_ m: Bool) {
            mirrored = m
            apply()
            // The layer's connection only exists once the session runs (and changes with the camera): apply again then.
            if observer == nil {
                observer = NotificationCenter.default.addObserver(forName: AVCaptureSession.didStartRunningNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.apply() }
                }
            }
        }

        private func apply() {
            guard let c = previewLayer?.connection, c.isVideoMirroringSupported else { return }
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = mirrored
        }

        override func layout() { super.layout(); apply() }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
