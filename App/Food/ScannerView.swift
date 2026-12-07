import SwiftUI
import SwiftData
import PhotosUI
import AVFoundation
import VisionKit
import Vision
import os
import NutritionCore
import NutritionModels
import HealthDesign

/// Which prompt the scanner opens with. Both tiles open the same live scanner: it reads barcodes and Nutrition Facts panels at the same time.
enum ScanMode: Int, Identifiable { case barcode, label; var id: Int { rawValue } }

/// One log line per scanner event (console in a debug run, unified log with category `scan` otherwise), so a stall can be traced on a real phone.
enum ScanLog {
    private static let logger = Logger(subsystem: "com.jay.NutritionCoach", category: "scan")
    static func line(_ s: String) {
        logger.notice("scan \(s, privacy: .public)")
        #if DEBUG
        print("[scan] \(s)")
        #endif
    }
}

// MARK: - What the camera currently sees

struct ScanItem { var text: String; var box: CGRect }

struct ScanSnapshot {
    var items: [ScanItem] = []
    var barcodes: [String] = []
    var viewSize: CGSize = .zero
    var smudge = ScanSignals.Smudge.unsupported
    var adjustingFocus = false
    var lensNearLimit = false
}

/// The camera side publishes a snapshot closure; the model polls it a few times a second (those polls are the "frames" the label has to agree across).
@MainActor final class ScanSource { var snapshot: () -> ScanSnapshot = { ScanSnapshot() } }

// MARK: - Model

@MainActor @Observable final class LiveScanModel {
    var panelFound = false
    var progress = 0.0
    var hint: ScanHint?
    /// Set when a label reading has been stable: shown on the editable confirm screen.
    var confirm: CustomFoodPrefill?
    var accepted = 0                      // bumps on every accepted reading (haptic)
    var hintCount = 0

    /// The barcode the label being scanned belongs to (a failed lookup), saved with the food so it works offline next time.
    var barcodeForLabel = ""
    /// Only these phases accept a label reading.
    var acceptsLabel = true

    private var stabilizer = LabelStabilizer()
    private var coach = ScanCoach()
    private var started = Date()
    private var lastCenter: CGPoint?
    private var lastSample = 0.0
    private var lastProgress = 0.0
    private var lastPanelAt = 0.0

    private var now: Double { Date().timeIntervalSince(started) }

    func start() { started = Date(); coach.reset(at: 0); stabilizer.reset(); progress = 0; lastCenter = nil }

    /// Back from the confirm screen without saving: read again from scratch.
    func resume() { stabilizer.reset(); progress = 0; confirm = nil; coach.reset(at: now) }

    func dismissHint() { coach.dismiss(at: now); hint = nil }

    func tick(_ snap: ScanSnapshot) {
        let lines = LabelRows.lines(snap.items.map { ($0.text, $0.box) })
        ingest(lines: lines, bounds: unionBox(snap.items), snap: snap)
    }

    /// One sample: text rows in, progress / stable reading / hint out. Also driven directly by the debug demos.
    func ingest(lines: [String], bounds: CGRect?, snap: ScanSnapshot) {
        let t = now
        let dt = max(0.05, t - lastSample); lastSample = t
        let panel = NutritionPanel.isPanel(lines: lines)
        if panel { lastPanelAt = t }
        if panelFound != panel { ScanLog.line("panel \(panel ? "found" : "lost") (\(NutritionPanel.score(lines: lines)) of 7 panel words)") }
        panelFound = panel
        var progressed = false

        if confirm == nil, panel {
            let parsed = LabelParser.parse(lines: lines)
            switch stabilizer.add(parsed) {
            case .none: break
            case .progress(let p):
                if p > progress + 0.04 { progressed = true; ScanLog.line("reading \(Int(p * 100))%") }
                progress = p
            case .stable(let label, let mismatch):
                progressed = true; progress = 1
                if acceptsLabel { accept(label, mismatch: mismatch) }
            }
        } else if !panel, t - lastPanelAt > 2.5, progress > 0 { stabilizer.reset(); progress = 0 }

        // signals for the coach
        let view = snap.viewSize
        var coverage = 0.0, motion = 0.0
        if let b = bounds, view.width > 0, view.height > 0 {
            coverage = Double((b.width * b.height) / (view.width * view.height))
            let c = CGPoint(x: b.midX, y: b.midY)
            if let l = lastCenter { motion = Double(hypot(c.x - l.x, c.y - l.y) / hypot(view.width, view.height) / dt) }
            lastCenter = c
        } else { lastCenter = nil }
        let before = hint
        coach.update(ScanSignals(time: t, itemCount: snap.items.count, panelScore: NutritionPanel.score(lines: lines), coverage: coverage, motion: motion,
                                 adjustingFocus: snap.adjustingFocus, lensNearLimit: snap.lensNearLimit, smudge: snap.smudge, progressed: progressed || confirm != nil))
        hint = coach.hint
        if hint != before { ScanLog.line("hint \(hint?.rawValue ?? "none") (items \(snap.items.count), coverage \(Int(coverage * 100))%, motion \(String(format: "%.2f", motion)), smudge \(snap.smudge), focus \(snap.adjustingFocus))"); if hint != nil { hintCount += 1 } }
    }

    private func accept(_ l: ParsedLabel, mismatch: Bool) {
        ScanLog.line("stable: \(Int(l.kcal ?? 0)) kcal, P \(l.protein ?? 0), C \(l.carbs ?? 0), F \(l.fat ?? 0), serving \(l.servingGrams.map { String($0) } ?? "?"), basis \(l.basis.rawValue), mismatch \(mismatch)")
        var p = CustomFoodPrefill()
        p.barcode = barcodeForLabel
        p.servingGrams = l.servingGrams; p.servingText = l.servingText; p.perServing = l.perServing
        p.per100g = l.basis == .per100g
        p.note = (l.basis == .per100g ? "The label lists values per 100 g. " : "")
            + (mismatch ? "Calories and macros don't quite add up. Check them against the label." : "Read from the label. Check the numbers before saving.")
        confirm = p; accepted += 1
    }

    private func unionBox(_ items: [ScanItem]) -> CGRect? {
        guard var r = items.first?.box else { return nil }
        for i in items.dropFirst() { r = r.union(i.box) }
        return r
    }
}

// MARK: - Camera

/// The capture device the scanner streams from. Not `AVCaptureDevice.default(for: .video)`: that's the plain wide
/// camera, while DataScannerViewController runs a virtual (triple or dual wide) device, and turning on the wide
/// camera's torch under a running scanner froze the feed. See `ScanCameraPick` for the order.
enum ScanCamera {
    static func device() -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        let discovered = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back).devices
        var byID: [String: AVCaptureDevice] = [:]
        func candidate(_ d: AVCaptureDevice?) -> ScanCameraPick.Candidate? {
            guard let d else { return nil }
            byID[d.uniqueID] = d
            return ScanCameraPick.Candidate(id: d.uniqueID, lens: lens(d.deviceType), isBack: d.position == .back, hasTorch: d.hasTorch)
        }
        let user = candidate(AVCaptureDevice.userPreferredCamera), system = candidate(AVCaptureDevice.systemPreferredCamera)
        let all = discovered.compactMap { candidate($0) }
        let pick = ScanCameraPick.pick(userPreferred: user, systemPreferred: system, discovered: all)
        return pick.flatMap { byID[$0.id] } ?? AVCaptureDevice.default(for: .video)
    }

    private static func lens(_ t: AVCaptureDevice.DeviceType) -> ScanCameraPick.Lens {
        switch t {
        case .builtInTripleCamera: return .triple
        case .builtInDualWideCamera: return .dualWide
        case .builtInDualCamera: return .dual
        case .builtInWideAngleCamera: return .wide
        default: return .other
        }
    }
}

private struct LiveCamera: UIViewControllerRepresentable {
    let source: ScanSource
    let model: LiveScanModel
    let device: AVCaptureDevice?
    let torch: Bool
    let onBarcode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [VNBarcodeSymbology.ean13, .ean8, .upce, .code128, .code39]), .text()],
            qualityLevel: .accurate, recognizesMultipleItems: true, isHighFrameRateTrackingEnabled: false, isPinchToZoomEnabled: true,
            isGuidanceEnabled: false, isHighlightingEnabled: false)
        vc.delegate = context.coordinator
        context.coordinator.attach(vc)
        try? vc.startScanning()
        ScanLog.line("camera started")
        context.coordinator.setTorch(torch)
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        context.coordinator.onBarcode = onBarcode; context.coordinator.progress = model.progress; context.coordinator.panel = model.panelFound
        context.coordinator.setTorch(torch)
    }
    func makeCoordinator() -> Coordinator { Coordinator(source: source, device: device, onBarcode: onBarcode) }
    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        coordinator.close()
        vc.stopScanning()
    }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let source: ScanSource
        var onBarcode: (String) -> Void
        var progress = 0.0 { didSet { redrawHighlight() } }
        var panel = false { didSet { redrawHighlight() } }
        private var items: [UUID: RecognizedItem] = [:]
        private weak var vc: DataScannerViewController?
        private var device: AVCaptureDevice?
        private var observers: [NSKeyValueObservation] = []
        // read in the nonisolated deinit; only ever written on the main actor in attach()
        nonisolated(unsafe) private var sessionTokens: [any NSObjectProtocol] = []
        private var torch = TorchSync()
        private var lastRestart = Date.distantPast
        private var closed = false
        private var smudge = ScanSignals.Smudge.unsupported
        private var adjusting = false
        private let highlight = CAShapeLayer()
        private let ring = CAShapeLayer()
        private var lastBarcode = ""

        init(source: ScanSource, device: AVCaptureDevice?, onBarcode: @escaping (String) -> Void) { self.source = source; self.device = device; self.onBarcode = onBarcode }

        func attach(_ vc: DataScannerViewController) {
            self.vc = vc
            source.snapshot = { [weak self] in self?.snapshot() ?? ScanSnapshot() }
            highlight.fillColor = UIColor.systemGreen.withAlphaComponent(0.08).cgColor
            highlight.lineWidth = 3; highlight.lineJoin = .round
            ring.fillColor = UIColor.clear.cgColor; ring.strokeColor = UIColor.white.cgColor; ring.lineWidth = 2; ring.opacity = 0
            vc.overlayContainerView.layer.addSublayer(highlight)
            vc.overlayContainerView.layer.addSublayer(ring)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            vc.view.addGestureRecognizer(tap)
            // the same capture device the scanner uses: Apple's lens-smudge signal (iOS 26+), focus state, torch and tap to focus
            if let d = device {
                ScanLog.line("scanner camera \(d.deviceType.rawValue) torch=\(d.hasTorch)")
                observers.append(d.observe(\.isAdjustingFocus, options: [.new]) { [weak self] d, _ in let v = d.isAdjustingFocus; Task { @MainActor in self?.adjusting = v } })
                Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(1)); self?.enableSmudgeDetection() }
            }
            watchSession()
        }

        // MARK: torch

        /// Called on every view update with the screen's torch state. Touches the device only when it disagrees.
        func setTorch(_ on: Bool) {
            let changed = torch.wanted != on
            torch.wanted = on
            syncTorch()
            if changed { checkFeedAfterTorch() }
        }

        /// The screen is going away: torch off, and no more restarts.
        func close() { setTorch(false); closed = true }

        private func syncTorch() {
            guard let d = device, d.hasTorch,
                  let on = torch.change(deviceIsOn: d.torchMode == .on, available: d.isTorchAvailable),
                  (try? d.lockForConfiguration()) != nil else { return }
            if on, d.isTorchModeSupported(.on) { try? d.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel) }
            else if !on { d.torchMode = .off }
            d.unlockForConfiguration()
            ScanLog.line("torch \(on ? "on" : "off")")
        }

        /// If the scanner stopped anyway after a torch change, start it again (and put the torch back the way the screen wants it).
        private func checkFeedAfterTorch() {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, let vc = self.vc, !vc.isScanning else { return }
                ScanLog.line("scanner stopped after a torch change, restarting")
                self.restartScanning()
            }
        }

        private func restartScanning() {
            guard !closed, let vc, Date().timeIntervalSince(lastRestart) > 2 else { return }       // never a restart loop
            lastRestart = Date()
            vc.stopScanning()
            do { try vc.startScanning() } catch { ScanLog.line("scanner restart failed: \(error.localizedDescription)"); return }
            Task { @MainActor [weak self] in try? await Task.sleep(for: .milliseconds(400)); self?.syncTorch() }
        }

        /// The scanner's capture session runs in-process, so its interruption and error notifications reach us:
        /// log them, and bring the feed (and the torch) back when the session comes back or fails.
        private func watchSession() {
            let names = [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.interruptionEndedNotification, AVCaptureSession.runtimeErrorNotification]
            for name in names {
                sessionTokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                    let event = n.name, reason = (n.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int) ?? -1
                    MainActor.assumeIsolated { self?.sessionEvent(event, reason: reason) }
                })
            }
        }

        private func sessionEvent(_ name: Notification.Name, reason: Int) {
            ScanLog.line("capture session \(name.rawValue) reason=\(reason)")
            if name == AVCaptureSession.runtimeErrorNotification { restartScanning() }
            else if name == AVCaptureSession.interruptionEndedNotification {
                if let vc, !vc.isScanning { restartScanning() } else { syncTorch() }
            }
        }

        private func enableSmudgeDetection() {
            guard let d = device else { return }
            let supported = d.activeFormat.isCameraLensSmudgeDetectionSupported
            ScanLog.line("lens smudge detection supported=\(supported) enabled=\(d.isCameraLensSmudgeDetectionEnabled)")
            guard supported else { smudge = .unsupported; return }
            if !d.isCameraLensSmudgeDetectionEnabled, (try? d.lockForConfiguration()) != nil {
                d.setCameraLensSmudgeDetectionEnabled(true, detectionInterval: CMTime(seconds: 1, preferredTimescale: 1))
                d.unlockForConfiguration()
            }
            ScanLog.line("lens smudge after enabling: enabled=\(d.isCameraLensSmudgeDetectionEnabled) status=\(d.cameraLensSmudgeDetectionStatus.rawValue) (0 off, 1 clean, 2 smudged, 3 unsettled)")
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3))
                if let d = self?.device { ScanLog.line("lens smudge 3 s later: enabled=\(d.isCameraLensSmudgeDetectionEnabled) status=\(d.cameraLensSmudgeDetectionStatus.rawValue)"); self?.readSmudge(d.cameraLensSmudgeDetectionStatus.rawValue) }
            }
            readSmudge(d.cameraLensSmudgeDetectionStatus.rawValue)
            observers.append(d.observe(\.cameraLensSmudgeDetectionStatus, options: [.new]) { [weak self] d, _ in let raw = d.cameraLensSmudgeDetectionStatus.rawValue; Task { @MainActor in self?.readSmudge(raw) } })
        }

        /// 0 disabled, 1 no smudge detected, 2 smudged, 3 not settled yet (excessive movement or the scene).
        private func readSmudge(_ raw: Int) {
            let s: ScanSignals.Smudge = raw == 2 ? .smudged : (raw == 1 ? .clean : (raw == 3 ? .unknown : .unsupported))
            if s != smudge { ScanLog.line("lens smudge status \(s)") }
            smudge = s
        }

        // MARK: delegate

        func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) { for i in added { items[i.id] = i } }
        func dataScanner(_ s: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) { for i in updated { items[i.id] = i } }
        func dataScanner(_ s: DataScannerViewController, didRemove removed: [RecognizedItem], allItems: [RecognizedItem]) { for i in removed { items[i.id] = nil } }

        private func snapshot() -> ScanSnapshot {
            var snap = ScanSnapshot()
            snap.viewSize = vc?.view.bounds.size ?? .zero
            for item in items.values {
                switch item {
                case .text(let t): snap.items.append(ScanItem(text: t.transcript, box: Self.rect(t.bounds)))
                case .barcode(let b): if let v = b.payloadStringValue { snap.barcodes.append(v) }
                @unknown default: break
                }
            }
            snap.smudge = smudge; snap.adjustingFocus = adjusting
            snap.lensNearLimit = (device?.lensPosition ?? 0) > 0.92
            if let b = snap.barcodes.first, b != lastBarcode { lastBarcode = b; onBarcode(b) }
            updateHighlight(snap)
            return snap
        }

        private static func rect(_ b: RecognizedItem.Bounds) -> CGRect {
            let xs = [b.topLeft.x, b.topRight.x, b.bottomLeft.x, b.bottomRight.x], ys = [b.topLeft.y, b.topRight.y, b.bottomLeft.y, b.bottomRight.y]
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }

        // MARK: highlight

        private var panelRect: CGRect?
        private func updateHighlight(_ snap: ScanSnapshot) {
            guard panel, var r = snap.items.first?.box else { panelRect = nil; redrawHighlight(); return }
            for i in snap.items.dropFirst() { r = r.union(i.box) }
            panelRect = r.insetBy(dx: -10, dy: -10)
            redrawHighlight()
        }
        private func redrawHighlight() {
            CATransaction.begin(); CATransaction.setAnimationDuration(0.25)
            if let r = panelRect, panel {
                highlight.path = UIBezierPath(roundedRect: r, cornerRadius: 14).cgPath
                highlight.strokeColor = (progress >= 0.99 ? UIColor.systemGreen : UIColor.white.withAlphaComponent(0.4 + 0.6 * progress)).cgColor
                highlight.opacity = 1
            } else { highlight.opacity = 0 }
            CATransaction.commit()
        }

        // MARK: tap to focus

        @objc private func tapped(_ g: UITapGestureRecognizer) {
            guard let v = vc?.view, let d = device else { return }
            let p = g.location(in: v), size = v.bounds.size
            let point = CGPoint(x: p.y / size.height, y: 1 - p.x / size.width)        // portrait, back camera: sensor axes are rotated
            guard (try? d.lockForConfiguration()) != nil else { return }
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = point; d.focusMode = .autoFocus }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = point; d.exposureMode = .continuousAutoExposure }
            d.unlockForConfiguration()
            ScanLog.line("tap to focus at \(String(format: "%.2f,%.2f", point.x, point.y))")
            ring.path = UIBezierPath(ovalIn: CGRect(x: p.x - 34, y: p.y - 34, width: 68, height: 68)).cgPath
            let a = CAKeyframeAnimation(keyPath: "opacity"); a.values = [0, 1, 1, 0]; a.keyTimes = [0, 0.1, 0.7, 1]; a.duration = 0.9
            ring.add(a, forKey: "ring")
            let s = CABasicAnimation(keyPath: "transform.scale"); s.fromValue = 1.4; s.toValue = 1; s.duration = 0.25
            ring.add(s, forKey: "scale")
            // hand focus back to continuous after a moment so it keeps adapting as you move
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard let d = self?.device, (try? d.lockForConfiguration()) != nil else { return }
                if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
                d.unlockForConfiguration()
            }
        }

        deinit {
            observers.forEach { $0.invalidate() }
            sessionTokens.forEach { NotificationCenter.default.removeObserver($0) }
        }
    }
}

// MARK: - Screen

struct ScannerView: View {
    @State var mode: ScanMode
    let meal: Meal
    let day: Date

    enum Phase: Equatable { case scanning, looking(String), found(String), needsLabel(String) }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @State private var phase = Phase.scanning
    @State private var food: FoodCandidate?
    @State private var manualCode = ""
    @State private var photo: PhotosPickerItem?
    @State private var torch = false
    @State private var camera = ScanCamera.device()
    @State private var model = LiveScanModel()
    @State private var source = ScanSource()
    @State private var detail: FoodDetailTarget?
    @State private var showConfirm = false
    @State private var saved = false

    init(mode: ScanMode, meal: Meal, day: Date) { _mode = State(initialValue: mode); self.meal = meal; self.day = day }

    private var cameraOK: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }
    private var torchAvailable: Bool { camera?.hasTorch ?? false }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if cameraOK { LiveCamera(source: source, model: model, device: camera, torch: torch, onBarcode: found).ignoresSafeArea().accessibilityIgnoresInvertColors() } else { noCamera }
            if cameraOK { viewfinder }
            VStack(spacing: 10) {
                topBar
                if let h = model.hint { hintBanner(h) }
                Spacer()
                panel
            }
            .padding(.horizontal, 12)
            .animation(.smooth, value: model.hint)
        }
        .preferredColorScheme(.dark)
        .sheet(item: $detail) { FoodDetailView(target: $0).tallSheet() }
        .sheet(isPresented: $showConfirm, onDismiss: { if saved { dismiss() } else { model.resume(); if case .needsLabel = phase {} else { phase = .scanning } } }) {
            if let c = model.confirm { CustomFoodForm(prefill: c, meal: meal, day: day, onSaved: { saved = true }).tallSheet() }
        }
        .onChange(of: model.confirm != nil) { _, on in showConfirm = on }
        .onChange(of: photo) { _, item in if let item { Task { await readLabelPhoto(item) } } }
        .onChange(of: phase) { _, p in model.acceptsLabel = p == .scanning || { if case .needsLabel = p { return true } else { return false } }() }
        .onDisappear { torch = false }
        .task { await run() }
        .sensoryFeedback(.success, trigger: model.accepted)
        .sensoryFeedback(.success, trigger: saved)
    }

    /// Polls the camera a few times a second: those samples are the frames the label reading has to agree across.
    private func run() async {
        model.start()
        #if DEBUG
        if let code = UserDefaults.standard.string(forKey: "scanBarcode") { try? await Task.sleep(for: .seconds(1)); found(code) }
        if UserDefaults.standard.bool(forKey: "scanTorch") { try? await Task.sleep(for: .seconds(2)); torch = true }          // `-scanTorch YES`: torch on without a tap, for a phone test
        if let demo = UserDefaults.standard.string(forKey: "scanDemoLabel") { Task { await ScanDemo.run(demo, model: model) } }
        #endif
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
            #if DEBUG
            if UserDefaults.standard.string(forKey: "scanDemoLabel") != nil { continue }
            #endif
            model.tick(source.snapshot())
        }
    }

    // MARK: chrome

    private var topBar: some View {
        HStack {
            circleButton("xmark", "Close") { dismiss() }
            Spacer()
            if torchAvailable { circleButton(torch ? "flashlight.on.fill" : "flashlight.off.fill", torch ? "Turn flashlight off" : "Turn flashlight on") { torch.toggle() } }
        }
        .padding(.top, 8)
    }

    private func circleButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel(label)
    }

    private func hintBanner(_ h: ScanHint) -> some View {
        HStack(spacing: 10) {
            Image(systemName: h.symbol).font(.body.weight(.semibold)).foregroundStyle(.secondary)
            Text(h.text).font(.subheadline.weight(.medium))
            Spacer(minLength: 4)
            Button { model.dismissHint() } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Dismiss hint")
        }
        .padding(.leading, 16).padding(.trailing, 2)
        .glassEffect(.regular, in: Capsule())
        .transition(.opacity.combined(with: .move(edge: .top)))
        .accessibilityElement(children: .contain)
        .onAppear { UIAccessibility.post(notification: .announcement, argument: h.text) }
    }

    private var viewfinder: some View {
        RoundedRectangle(cornerRadius: 22)
            .strokeBorder(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(width: 300, height: 380).padding(.bottom, 90).allowsHitTesting(false)
            .opacity(model.panelFound ? 0 : 1).animation(.smooth, value: model.panelFound)
    }

    private var noCamera: some View {
        VStack(spacing: 8) {
            Image(systemName: "camera.metering.unknown").font(.largeTitle).imageScale(.large).foregroundStyle(.secondary)
            Text("Camera scanning isn't available here").font(.headline)
            Text("On your iPhone this is a live scanner. You can still type a barcode or choose a label photo below.").font(.subheadline)
                .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 40)
        }
    }

    // MARK: bottom panel

    @ViewBuilder private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch phase {
            case .scanning: scanningCard
            case .looking(let code): HStack(spacing: 10) { ProgressView(); Text("Looking up \(code)…").font(.subheadline) }
            case .found: foundCard
            case .needsLabel(let code): needsLabelCard(code)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 34))
        .padding(.bottom, 12)
    }

    private var scanningCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.panelFound {
                Label("Reading the label", systemImage: "text.viewfinder").font(.headline)
                ProgressView(value: model.progress).tint(.actionGreen)
                Text("Hold steady. It's accepted once several frames agree.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(mode == .barcode ? "Point at a barcode or the Nutrition Facts" : "Point at the Nutrition Facts panel").font(.headline)
                Text("Barcodes and labels are read live, nothing to capture.").font(.footnote).foregroundStyle(.secondary)
                manualEntry
                if !cameraOK { PhotosPicker(selection: $photo, matching: .images) { Text("Choose Label Photo").frame(maxWidth: .infinity) }.buttonStyle(.bordered).controlSize(.large) }
            }
        }
    }

    private var manualEntry: some View {
        HStack {
            TextField("Or type the barcode", text: $manualCode).keyboardType(.numberPad)
                .padding(.horizontal, 14).frame(minHeight: 44).background(Color(.tertiarySystemFill), in: Capsule())
            Button("Look Up") { found(manualCode) }.buttonStyle(.borderedProminent).tint(.actionGreen).disabled(manualCode.count < 6)
        }
    }

    private var foundCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let f = food {
                Label("Found · \(f.source.label)", systemImage: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                HStack(alignment: .bottom, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.title3.weight(.bold)).lineLimit(2)
                        Text([f.brand, f.servingLabel, NumFmt.macros(f.perServing)].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(NumFmt.int(f.perServing.kcal)).font(.system(.title, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text("kcal").font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                HStack(spacing: 10) {
                    Button("Adjust") { detail = FoodDetailTarget(candidate: f, meal: meal, day: day, fromSearch: true) }
                        .buttonStyle(.healthSecondary)
                    Button { addFound(f) } label: { Text("Add to \(meal.name)").frame(maxWidth: .infinity) }
                        .buttonStyle(.healthPrimary)
                }
            }
        }
    }

    private func needsLabelCard(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Scan the label", systemImage: "text.viewfinder").font(.headline)
            Text("\(code) couldn't be looked up (not in the food databases, or you're offline). Hold the Nutrition Facts panel in view and it's saved under this barcode, so it works offline next time.")
                .font(.subheadline).foregroundStyle(.secondary)
            if model.panelFound { ProgressView(value: model.progress).tint(.actionGreen) }
            Button("Scan Another Barcode") { phase = .scanning; model.barcodeForLabel = "" }.buttonStyle(.bordered).controlSize(.large).frame(maxWidth: .infinity)
        }
    }

    // MARK: actions

    private func found(_ code: String) {
        guard phase == .scanning else { return }
        let code = code.trimmingCharacters(in: .whitespaces)
        ScanLog.line("barcode \(code)")
        phase = .looking(code)
        Task {
            let key = SharedStore.usdaKey
            // Already in your library (a food saved from an earlier scan)? Then it works with no signal too.
            let local = (try? context.fetch(FetchDescriptor<FoodItem>()))?.first { $0.barcode?.drop(while: { $0 == "0" }) == code.drop(while: { $0 == "0" }) }
            if let local { ScanLog.line("barcode found in library"); food = FoodRepository.candidate(local); phase = .found(code); return }
            #if DEBUG
            let offline = UserDefaults.standard.bool(forKey: "scanOffline")
            #else
            let offline = false
            #endif
            if let c = await FoodSearchHub.shared.lookup(barcode: code, usdaKey: key, online: !offline) {
                var cached = c; cached.barcode = c.barcode ?? code
                FoodRepository.upsert(cached, context: context)         // cache locally so it works next time
                try? context.save()
                ScanLog.line("barcode found online: \(c.name)")
                food = cached; phase = .found(code)
            } else {
                ScanLog.line("barcode lookup failed: asking for the label")
                model.barcodeForLabel = code
                phase = .needsLabel(code)
            }
        }
    }

    private func addFound(_ c: FoodCandidate) {
        let item = FoodRepository.upsert(c, context: context)
        let p = FoodRepository.defaultPortion(item)
        FoodRepository.log(food: item, grams: p.grams(servingGrams: item.servingGrams), servings: p.unit == .servings ? p.amount : nil, unit: p.unit, amount: p.amount,
                           meal: meal, day: day, context: context)
        router.addedCount += 1
        saved.toggle(); dismiss()
    }

    /// Simulator / no-camera only: read a label from a photo through the same parser and confirm screen.
    private func readLabelPhoto(_ item: PhotosPickerItem) async {
        defer { photo = nil }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data), let cg = image.cgImage else { return }
        let lines = await LabelOCR.lines(in: cg, orientation: CGImagePropertyOrientation(image.imageOrientation))
        let label = LabelParser.parse(lines: lines)
        guard label.isUsable else { return }
        var p = CustomFoodPrefill()
        p.barcode = model.barcodeForLabel; p.servingGrams = label.servingGrams; p.servingText = label.servingText; p.perServing = label.perServing
        p.per100g = label.basis == .per100g
        p.note = "Read from the photo. Check the numbers before saving."
        model.confirm = p
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up; case .down: self = .down; case .left: self = .left; case .right: self = .right
        case .upMirrored: self = .upMirrored; case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored; case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

#if DEBUG
/// `-scanDemoLabel us|eu`: feeds recorded Nutrition Facts rows (with a misread digit in a few frames) through the same stabiliser, panel
/// detector and confirm screen, with no camera. The simulator and a phone with nothing to point at can both exercise the whole flow.
enum ScanDemo {
    static let us = ["Nutrition Facts", "8 servings per container", "Serving size 2/3 cup (55g)", "Amount per serving", "Calories 230", "Total Fat 8g 10%",
                     "Saturated Fat 1g 5%", "Sodium 160mg 7%", "Total Carbohydrate 37g 13%", "Dietary Fiber 4g 14%", "Total Sugars 12g", "Protein 3g"]
    static let eu = ["Nutrition information", "Typical values per 100 g per serving (30 g)", "Energy 1046 kJ / 250 kcal 314 kJ / 75 kcal", "Fat 8.5 g 2.6 g",
                     "Carbohydrate 36 g 10.8 g", "Protein 7.5 g 2.3 g", "Salt 0.9 g 0.3 g"]

    @MainActor static func run(_ kind: String, model: LiveScanModel) async {
        let base = kind == "eu" ? eu : us
        try? await Task.sleep(for: .seconds(1))
        let snap = ScanSnapshot(items: [], barcodes: [], viewSize: CGSize(width: 400, height: 800))
        for i in 0..<14 {
            var lines = base
            if i == 2 { lines = base.map { $0.replacingOccurrences(of: "Calories 230", with: "Calories 280") } }         // one misread frame
            if i == 5 { lines = base.map { $0.replacingOccurrences(of: "Total Fat 8g", with: "Total Fat 6g") } }
            model.ingest(lines: lines, bounds: CGRect(x: 60, y: 160, width: 280, height: 420), snap: snap)
            try? await Task.sleep(for: .milliseconds(350))
        }
    }
}
#endif
