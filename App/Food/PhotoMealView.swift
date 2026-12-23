import SwiftUI
import SwiftData
import PhotosUI
import NutritionCore
import NutritionModels
import HealthDesign

/// Where the failure screen sends you instead: the same food, by words, or typed in.
enum PhotoFallback { case describe, manual }

/// Take or choose a photo of a plate, menu or package. Apple Intelligence (on this iPhone) names the foods and estimates portions;
/// the numbers then come from your library / Open Food Facts / USDA, and land on the same editable review screen as Describe.
/// The model can be slow or stuck, so every stage has a visible step, the whole thing has a hard time limit and a Cancel button,
/// and a failure always leaves Describe and manual entry one tap away. The work itself runs in `PhotoQueue`, so leaving is fine.
struct PhotoMealView: View {
    let meal: Meal
    let day: Date
    var onFallback: (PhotoFallback) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.embeddedInStack) private var embedded
    @Environment(AppRouter.self) private var router
    @State private var picked: PhotosPickerItem?
    @State private var showCamera = false
    @State private var phase = Phase.idle
    @State private var slow = false
    @State private var lastImage: UIImage?
    @State private var jobID: UUID?
    @State private var baseline = 0

    private var queue: PhotoQueue { .shared }
    private var job: PhotoJob? { jobID.flatMap { queue.job($0) } }
    private var step: PhotoStep { jobID.flatMap { queue.steps[$0] } ?? .reading }
    /// What to draw: the queued job's state once there is one.
    private var shown: Phase {
        guard let job else { return phase }
        if job.state == .failed { return .failed(title: job.failureTitle ?? "Couldn't read that photo", detail: job.failureDetail ?? "") }
        return .working
    }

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
        ZStack {
        if let job, job.state == .ready, let rows = queue.rows[job.id] {
            DescribeView(meal: meal, day: day, preloaded: rows, note: job.note)
        } else {
            StackIfNeeded {
                VStack(spacing: 18) {
                    Spacer(minLength: 0)
                    switch shown {
                    case .idle: idleContent
                    case .working: workingContent
                    case .failed(let title, let detail): failedContent(title, detail)
                    }
                    Spacer(minLength: 0)
                }
                .padding(24)
                .background(Color.page)
                .navigationTitle("Photo").navigationBarTitleDisplayMode(.inline)
                .toolbar { if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) } } }
                .onChange(of: picked) { _, item in
                    guard let item else { return }
                    phase = .working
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
                    guard shown == .working else { return }
                    try? await Task.sleep(for: .seconds(12)); if !Task.isCancelled { slow = true }
                }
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
        .onAppear { queue.watching = jobID; baseline = router.addedCount }
        .onChange(of: jobID) { _, id in queue.watching = id }
        .onDisappear {
            queue.watching = nil
            // added from the review: the photo is dealt with. Otherwise it stays in the Photos list.
            if let jobID, router.addedCount > baseline { queue.remove(jobID) }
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
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            }
            VStack(spacing: 10) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("Take Photo", systemImage: "camera.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.healthPrimary)
                }
                PhotosPicker(selection: $picked, matching: .images) { Label("Choose Photo", systemImage: "photo").frame(maxWidth: .infinity) }
                    .buttonStyle(.healthSecondary)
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
            Text("You can leave this screen or the app. A notification says when it's ready to check.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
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
                        .buttonStyle(.healthPrimary)
                } else {
                    Button { phase = .idle } label: { Label("Choose Another Photo", systemImage: "photo").frame(maxWidth: .infinity) }
                        .buttonStyle(.healthPrimary)
                }
                fallbackButtons
            }
            .padding(.top, 6)
        }
    }

    private var fallbackButtons: some View {
        Group {
            Button { stop(); onFallback(.describe) } label: { Label("Describe It Instead", systemImage: "text.bubble").frame(maxWidth: .infinity) }
                .buttonStyle(.healthSecondary)
            Button { stop(); onFallback(.manual) } label: { Label("Log Manually", systemImage: "square.and.pencil").frame(maxWidth: .infinity) }
                .buttonStyle(.healthSecondary)
        }
    }

    // MARK: work

    /// Drops this screen's photo: a cancel, another photo, or logging it another way.
    private func stop() { if let id = jobID { queue.remove(id); jobID = nil } }

    /// Hands the photo to the queue, which keeps reading it even if this screen or the app is left.
    private func process(_ image: UIImage) async {
        lastImage = image
        stop()
        phase = .working
        PhotoLog.line("picked image \(Int(image.size.width))x\(Int(image.size.height)) scale \(image.scale)")
        if let id = await queue.add(image, meal: meal, day: day) {
            if phase == .working { jobID = id } else { queue.remove(id) }          // cancelled while the photo was being saved
        } else { phase = .failed(title: "That photo couldn't be read", detail: "Try another one, or log it another way.") }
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
