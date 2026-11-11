import SwiftUI
import SwiftData
import PhotosUI
import AVFoundation
import VisionKit
import Vision
import NutritionCore
import NutritionModels

enum ScanMode: Int, Identifiable { case barcode, label; var id: Int { rawValue } }

/// Camera access shared between SwiftUI and the DataScanner view controller.
@MainActor final class ScannerController {
    weak var scanner: DataScannerViewController?
    func capture() async -> UIImage? { try? await scanner?.capturePhoto() }
}

private struct ScannerCamera: UIViewControllerRepresentable {
    let mode: ScanMode
    let controller: ScannerController
    let onBarcode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let types: Set<DataScannerViewController.RecognizedDataType> = mode == .barcode
            ? [.barcode(symbologies: [VNBarcodeSymbology.ean13, .ean8, .upce, .code128, .code39])] : [.text()]
        let vc = DataScannerViewController(recognizedDataTypes: types, qualityLevel: .accurate, recognizesMultipleItems: false,
                                           isHighFrameRateTrackingEnabled: false, isPinchToZoomEnabled: true, isGuidanceEnabled: false,
                                           isHighlightingEnabled: mode == .barcode)
        vc.delegate = context.coordinator
        controller.scanner = vc
        try? vc.startScanning()
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) { context.coordinator.onBarcode = onBarcode }
    func makeCoordinator() -> Coordinator { Coordinator(onBarcode: onBarcode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onBarcode: (String) -> Void
        private var last = ""
        init(onBarcode: @escaping (String) -> Void) { self.onBarcode = onBarcode }
        func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let b) in items { if let v = b.payloadStringValue, v != last { last = v; onBarcode(v); break } }
        }
    }
}

struct ScannerView: View {
    @State var mode: ScanMode
    let meal: Meal
    let day: Date

    enum Phase: Equatable { case scanning, looking(String), found(String), notFound(String), reading, labelFailed }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @State private var phase = Phase.scanning
    @State private var food: FoodCandidate?
    @State private var manualCode = ""
    @State private var photo: PhotosPickerItem?
    @State private var torch = false
    @State private var controller = ScannerController()
    @State private var detail: FoodDetailTarget?
    @State private var create: CustomFoodPrefill?
    @State private var showCreate = false
    @State private var saved = false

    init(mode: ScanMode, meal: Meal, day: Date) { _mode = State(initialValue: mode); self.meal = meal; self.day = day }

    private var cameraOK: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if cameraOK { ScannerCamera(mode: mode, controller: controller, onBarcode: found).id(mode).ignoresSafeArea() }
            else { noCamera }
            if cameraOK { viewfinder }
            VStack(spacing: 0) {
                topBar
                Spacer()
                hint
                panel
            }
            .padding(.horizontal, 12)
        }
        .preferredColorScheme(.dark)
        .sheet(item: $detail) { FoodDetailView(target: $0) }
        .sheet(isPresented: $showCreate) { CustomFoodForm(prefill: create, meal: meal, day: day) }
        .onChange(of: photo) { _, item in if let item { Task { await readLabel(photoItem: item) } } }
        .onChange(of: torch) { _, on in setTorch(on) }
        .onChange(of: mode) { _, _ in phase = .scanning; food = nil }
        .onDisappear { setTorch(false) }
        #if DEBUG
        .task {   // `-scanBarcode 0643843714477`: run the lookup without a camera
            if let code = UserDefaults.standard.string(forKey: "scanBarcode") { try? await Task.sleep(for: .seconds(1)); found(code) }
        }
        #endif
        .sensoryFeedback(.success, trigger: saved)
    }

    // MARK: chrome

    private var topBar: some View {
        HStack {
            circleButton("xmark", "Close") { dismiss() }
            Spacer()
            Picker("Scan mode", selection: $mode) { Text("Barcode").tag(ScanMode.barcode); Text("Label").tag(ScanMode.label) }
                .pickerStyle(.segmented).frame(width: 190).glassEffect(.regular, in: Capsule())
            Spacer()
            circleButton(torch ? "flashlight.on.fill" : "flashlight.off.fill", "Flashlight") { torch.toggle() }
        }
        .padding(.top, 8)
    }

    private func circleButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel(label)
    }

    private var hint: some View {
        Text(mode == .barcode ? "Center the barcode in the frame" : "Fit the whole Nutrition Facts panel")
            .font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8)
            .glassEffect(.regular, in: Capsule()).padding(.bottom, 14)
            .opacity(phase == .scanning ? 1 : 0)
    }

    private var viewfinder: some View {
        RoundedRectangle(cornerRadius: 22)
            .strokeBorder(Color.green, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [36, 0]))
            .frame(width: mode == .barcode ? 260 : 300, height: mode == .barcode ? 190 : 380)
            .padding(.bottom, 90).opacity(0.9).allowsHitTesting(false)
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
            switch (mode, phase) {
            case (.barcode, .scanning): manualEntry
            case (.barcode, .looking(let code)):
                HStack(spacing: 10) { ProgressView(); Text("Looking up \(code)…").font(.subheadline) }
            case (.barcode, .found): foundCard
            case (.barcode, .notFound(let code)): notFoundCard(code)
            case (.label, .reading): HStack(spacing: 10) { ProgressView(); Text("Reading the label…").font(.headline) }
            default: labelPanel
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 34))
        .padding(.bottom, 12)
    }

    private var manualEntry: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Or type the barcode").font(.footnote).foregroundStyle(.secondary)
            HStack {
                TextField("Barcode digits", text: $manualCode).keyboardType(.numberPad)
                    .padding(.horizontal, 14).frame(minHeight: 44).background(Color(.tertiarySystemFill), in: Capsule())
                Button("Look Up") { found(manualCode) }.buttonStyle(.glassProminent).tint(.green).disabled(manualCode.count < 6)
            }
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
                        Text(NumFmt.int(f.perServing.kcal)).font(.system(.title, weight: .semibold))
                        Text("kcal").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    Button("Adjust") { detail = FoodDetailTarget(candidate: f, meal: meal, day: day, fromSearch: true) }
                        .buttonStyle(.glass).controlSize(.large).frame(maxWidth: .infinity)
                    Button { addFound(f) } label: { Text("Add to \(meal.name)").frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).tint(.actionGreen).controlSize(.large)
                }
            }
        }
    }

    private func notFoundCard(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Not found", systemImage: "questionmark.circle").font(.headline)
            Text("\(code) isn't in Open Food Facts or USDA. Create it once and it's saved for next time.").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Scan Again") { phase = .scanning; food = nil }.buttonStyle(.glass).controlSize(.large).frame(maxWidth: .infinity)
                Button { create = CustomFoodPrefill(barcode: code); showCreate = true } label: { Text("Create Food").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).tint(.actionGreen).controlSize(.large)
            }
        }
    }

    private var labelPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(phase == .labelFailed ? "Couldn't read a label" : "Reading the label…").font(.headline)
            Text(phase == .labelFailed
                 ? "Fit the whole Nutrition Facts panel in the frame, with good light, and try again."
                 : "Serving size, calories and macros are read on-device and saved as a custom food you can edit.")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                if cameraOK {
                    Button { Task { await captureLabel() } } label: { Text("Capture Label").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).tint(.white).controlSize(.large)
                }
                PhotosPicker(selection: $photo, matching: .images) { Text("Choose Photo").frame(maxWidth: cameraOK ? nil : .infinity) }
                    .buttonStyle(.glass).controlSize(.large)
            }
        }
    }

    // MARK: actions

    private func found(_ code: String) {
        guard phase == .scanning else { return }
        let code = code.trimmingCharacters(in: .whitespaces)
        phase = .looking(code)
        Task {
            let key = SharedStore.defaults.string(forKey: SettingsKey.usdaKey) ?? ""
            // Already in your library (cached from a previous scan)? Then it works with no signal too.
            let local = (try? context.fetch(FetchDescriptor<FoodItem>()))?.first { $0.barcode?.drop(while: { $0 == "0" }) == code.drop(while: { $0 == "0" }) }
            if let local { food = FoodRepository.candidate(local); phase = .found(code); return }
            if let c = await FoodSearchService.shared.lookup(barcode: code, usdaKey: key) {
                var cached = c; cached.barcode = c.barcode ?? code
                FoodRepository.upsert(cached, context: context)         // cache locally so it works next time
                try? context.save()
                food = cached; phase = .found(code)
            } else { phase = .notFound(code) }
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

    private func captureLabel() async {
        phase = .reading
        guard let image = await controller.capture() else { phase = .labelFailed; return }
        await readLabel(image: image)
    }

    private func readLabel(photoItem: PhotosPickerItem) async {
        phase = .reading
        if let data = try? await photoItem.loadTransferable(type: Data.self), let image = UIImage(data: data) { await readLabel(image: image) }
        else { phase = .labelFailed }
        photo = nil
    }

    private func readLabel(image: UIImage) async {
        guard let cg = image.cgImage else { phase = .labelFailed; return }
        let lines = await LabelOCR.lines(in: cg, orientation: CGImagePropertyOrientation(image.imageOrientation))
        let label = LabelParser.parse(lines: lines)
        guard label.isUsable else { phase = .labelFailed; return }
        var prefill = CustomFoodPrefill()
        prefill.servingGrams = label.servingGrams; prefill.servingText = label.servingText; prefill.perServing = label.perServing
        create = prefill; showCreate = true; phase = .scanning
    }

    private func setTorch(_ on: Bool) {
        guard let d = AVCaptureDevice.default(for: .video), d.hasTorch, (try? d.lockForConfiguration()) != nil else { return }
        d.torchMode = on ? .on : .off; d.unlockForConfiguration()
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
