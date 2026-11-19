import SwiftUI
import SwiftData
import PhotosUI
import NutritionCore
import NutritionModels

/// Where the failure screen sends you instead: the same food, by words, or typed in.
enum PhotoFallback { case describe, manual }

/// Take or choose a photo of a plate, menu or package. Apple Intelligence (on this iPhone) names the foods and estimates portions;
/// the numbers then come from your library / Open Food Facts / USDA, and land on the same editable review screen as Describe.
/// The model can be slow or stuck, so every stage has a visible step, the whole thing has a hard time limit and a Cancel button,
/// and a failure always leaves Describe and manual entry one tap away.
struct PhotoMealView: View {
    let meal: Meal
    let day: Date
    var onFallback: (PhotoFallback) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.embeddedInStack) private var embedded
    @Query(sort: \FoodItem.name) private var library: [FoodItem]
    @AppStorage(SettingsKey.photoCloud, store: SharedStore.defaults) private var photoCloud = false
    @State private var picked: PhotosPickerItem?
    @State private var showCamera = false
    @State private var phase = Phase.idle
    @State private var step = PhotoStep.reading
    @State private var slow = false
    @State private var rows: [DescribedRow]?
    @State private var note: String?
    @State private var lastImage: UIImage?
    @State private var analysisJob: TimedJob<PhotoAnalysisResult>?
    @State private var matchJob: TimedJob<SendBox<[DescribedRow]>>?

    /// Analysis and matching each get this long.
    #if DEBUG
    static var analysisLimit: Double { UserDefaults.standard.double(forKey: "photoLimit") > 0 ? UserDefaults.standard.double(forKey: "photoLimit") : 30 }      // `-photoLimit 120` for timing experiments
    #else
    static let analysisLimit = 30.0
    #endif
    static let matchLimit = 20.0

    enum Phase: Equatable {
        case idle, working
        case failed(title: String, detail: String)
    }

    var body: some View {
        if let rows {
            DescribeView(meal: meal, day: day, preloaded: rows, note: note)
        } else {
            StackIfNeeded {
                VStack(spacing: 18) {
                    Spacer(minLength: 0)
                    switch phase {
                    case .idle: idleContent
                    case .working: workingContent
                    case .failed(let title, let detail): failedContent(title, detail)
                    }
                    Spacer(minLength: 0)
                }
                .padding(24)
                .background(Color.page)
                .navigationTitle("Photo").navigationBarTitleDisplayMode(.inline)
                .toolbar { if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { stop(); dismiss() }.tint(.primary) } } }
                .onChange(of: picked) { _, item in
                    guard let item else { return }
                    phase = .working; step = .reading
                    Task {
                        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                            picked = nil; phase = .failed(title: "That photo couldn't be opened", detail: "Pick a different one, or log it another way."); return
                        }
                        picked = nil
                        await process(image)
                    }
                }
                .fullScreenCover(isPresented: $showCamera) {
                    CameraPicker { image in showCamera = false; if let image { Task { await process(image) } } }.ignoresSafeArea()
                }
                .task(id: step) {
                    slow = false
                    guard phase == .working else { return }
                    try? await Task.sleep(for: .seconds(12)); if !Task.isCancelled { slow = true }
                }
                .onDisappear { stop() }
                #if DEBUG
                .task {
                    if DebugLaunch.flag("photoDemo") {
                        let edge = UserDefaults.standard.integer(forKey: "photoDemoEdge")
                        await process(edge > 0 ? DebugPhoto.bigImage("737628064502", longEdge: edge) : DebugPhoto.barcodeImage("737628064502"))
                    }
                }
                #endif
            }
        }
    }

    // MARK: screens

    private var idleContent: some View {
        VStack(spacing: 18) {
            Image(systemName: "camera.viewfinder").font(.largeTitle).imageScale(.large).foregroundStyle(.pink)
            Text("Log from a photo").font(.title2.weight(.bold))
            let state = PhotoAnalysis.modelState
            if state == .ready {
                Text("Photograph a meal, a menu, a fridge shelf or a package. You'll review and edit everything before it's logged.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                Label { VStack(alignment: .leading, spacing: 4) {
                    Text(state.title).font(.subheadline.weight(.semibold))
                    Text(state.detail).font(.footnote).foregroundStyle(.secondary)
                } } icon: { Image(systemName: state.symbol).foregroundStyle(.orange) }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            VStack(spacing: 10) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("Take Photo", systemImage: "camera.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(.actionGreen).controlSize(.large)
                }
                PhotosPicker(selection: $picked, matching: .images) { Label("Choose Photo", systemImage: "photo").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).controlSize(.large)
                if state != .ready { fallbackButtons }
            }
            .padding(.top, 8)
        }
    }

    private var workingContent: some View {
        VStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(PhotoStep.allCases, id: \.self) { s in
                    HStack(spacing: 12) {
                        Group {
                            if s.rawValue < step.rawValue { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                            else if s == step { ProgressView() }
                            else { Image(systemName: "circle").foregroundStyle(.tertiary) }
                        }
                        .frame(width: 28, height: 28)
                        Text(s.title).font(.headline).foregroundStyle(s.rawValue > step.rawValue ? .tertiary : .primary)
                    }
                }
            }
            .animation(.smooth, value: step)
            if slow {
                Text("This is taking longer than usual. It stops by itself after \(Int(step == .matching ? Self.matchLimit : Self.analysisLimit)) seconds.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button("Cancel", role: .cancel) { stop(); phase = .failed(title: "Cancelled", detail: "Nothing was logged.") }
                .buttonStyle(.bordered).controlSize(.large)
        }
    }

    private func failedContent(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle).imageScale(.large).foregroundStyle(.orange)
            Text(title).font(.title3.weight(.bold)).multilineTextAlignment(.center)
            Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(spacing: 10) {
                if lastImage != nil {
                    Button { if let i = lastImage { Task { await process(i) } } } label: { Label("Try Again", systemImage: "arrow.clockwise").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(.actionGreen).controlSize(.large)
                } else {
                    Button { phase = .idle } label: { Label("Choose Another Photo", systemImage: "photo").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(.actionGreen).controlSize(.large)
                }
                fallbackButtons
            }
            .padding(.top, 6)
        }
    }

    private var fallbackButtons: some View {
        Group {
            Button { stop(); onFallback(.describe) } label: { Label("Describe It Instead", systemImage: "text.bubble").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large)
            Button { stop(); onFallback(.manual) } label: { Label("Log Manually", systemImage: "square.and.pencil").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large)
        }
    }

    // MARK: work

    private func stop() { analysisJob?.cancel(); matchJob?.cancel() }

    private func fail(_ title: String, _ detail: String) { phase = .failed(title: title, detail: detail) }

    private func process(_ image: UIImage) async {
        lastImage = image
        PhotoLog.begin()
        PhotoLog.line("picked image \(Int(image.size.width))x\(Int(image.size.height)) scale \(image.scale)")
        phase = .working; step = .reading
        PhotoLog.line("step: reading photo (downscale to \(Int(PhotoPrep.maxEdge)) px)")
        let box = SendBox(value: image)
        guard let cg = await Task.detached(priority: .userInitiated, operation: { PhotoPrep.downscaled(box.value) }).value else {
            fail("That photo couldn't be read", "Try another one, or log it another way."); return
        }
        PhotoLog.line("downscaled to \(cg.width)x\(cg.height)")

        step = .finding
        PhotoLog.line("step: finding foods (limit \(Int(Self.analysisLimit)) s, state \(PhotoAnalysis.modelState))")
        #if DEBUG
        let cloudSetting = photoCloud || DebugLaunch.flag("photoCloudOn")          // `-photoCloudOn YES`: the setting forced on, to prove it can't crash without the entitlement
        #else
        let cloudSetting = photoCloud
        #endif
        let allowCloud = cloudSetting && PhotoAnalysis.cloudEntitled
        let job = TimedJob<PhotoAnalysisResult>(); analysisJob = job
        let outcome = await job.run(seconds: Self.analysisLimit) { await PhotoAnalysis.analyze(cg, orientation: .up, allowCloud: allowCloud) }
        analysisJob = nil
        let result: PhotoAnalysisResult
        switch outcome {
        case .value(let r): result = r
        case .timedOut:
            PhotoLog.line("TIMEOUT after \(Int(Self.analysisLimit)) s while finding foods (last stage before: \(PhotoLog.lastStage))")
            fail("That took too long", "Reading the photo didn't finish in \(Int(Self.analysisLimit)) seconds, so it was stopped. Nothing was logged."); return
        case .cancelled: return
        }
        PhotoLog.line("analysis done via \(result.engine.rawValue), \(result.items.count) items")

        step = .matching
        PhotoLog.line("step: matching database (limit \(Int(Self.matchLimit)) s)")
        let matcher = MealMatcher(library: library)
        let items = result.items, lines = result.ocrLines
        let mj = TimedJob<SendBox<[DescribedRow]>>(); matchJob = mj
        let matched = await mj.runOnMain(seconds: Self.matchLimit) {
            var out: [DescribedRow] = []
            for item in items { out.append(await matcher.row(for: item)); PhotoLog.line("matched \(item.name)") }
            // Vision fallback with printed text but no barcode: treat readable lines as a description.
            if out.isEmpty, !lines.isEmpty {
                let parsed = await DescribeParsing.parse(lines.prefix(12).joined(separator: ", "))
                for item in parsed.items { out.append(await matcher.row(for: item)) }
            }
            return SendBox(value: out)
        }
        matchJob = nil
        let out: [DescribedRow]
        switch matched {
        case .value(let b): out = b.value
        case .timedOut:
            PhotoLog.line("TIMEOUT after \(Int(Self.matchLimit)) s while matching the database (last stage: \(PhotoLog.lastStage))")
            fail("The food databases didn't answer", "The photo was read, but matching it took too long. Check your connection, or describe it instead."); return
        case .cancelled: return
        }
        PhotoLog.line("finished with \(out.count) rows")
        guard !out.isEmpty else {
            fail("Nothing recognisable in that photo", result.note ?? "Try a closer shot, or use Barcode, Label or Describe."); return
        }
        note = ["Read by \(result.engine.rawValue).", result.note].compactMap { $0 }.joined(separator: " ")
        rows = out
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController(); p.sourceType = .camera; p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFinish) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(_ f: @escaping (UIImage?) -> Void) { onFinish = f }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) { onFinish(info[.originalImage] as? UIImage) }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}

#if DEBUG
import CoreImage.CIFilterBuiltins
/// Simulator screenshot hook (`-photoDemo`): a generated Code 128 barcode image run through the Vision fallback path.
enum DebugPhoto {
    /// `-photoDemoEdge 4032`: the same barcode drawn on a camera-sized canvas with some colour in it, to time the model on a real-sized photo.
    static func bigImage(_ code: String, longEdge: Int) -> UIImage {
        let small = barcodeImage(code)
        let size = CGSize(width: CGFloat(longEdge), height: CGFloat(longEdge) * 3 / 4)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { c in
            UIColor(red: 0.93, green: 0.88, blue: 0.80, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: size))
            for i in 0..<40 {
                UIColor(hue: CGFloat(i) / 40, saturation: 0.5, brightness: 0.85, alpha: 1).setFill()
                c.cgContext.fillEllipse(in: CGRect(x: size.width * CGFloat((i * 37) % 100) / 100, y: size.height * CGFloat((i * 53) % 100) / 100, width: size.width / 9, height: size.width / 9))
            }
            small.draw(in: CGRect(x: size.width * 0.2, y: size.height * 0.3, width: size.width * 0.6, height: size.width * 0.6 * small.size.height / small.size.width))
        }
    }

    static func barcodeImage(_ code: String) -> UIImage {
        let f = CIFilter.code128BarcodeGenerator(); f.message = Data(code.utf8); f.quietSpace = 20
        let ci = f.outputImage!.transformed(by: .init(scaleX: 4, y: 4))
        let cg = CIContext().createCGImage(ci, from: ci.extent)!
        return UIImage(cgImage: cg)
    }
}
#endif
