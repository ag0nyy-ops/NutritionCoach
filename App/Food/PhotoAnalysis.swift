import SwiftUI
import os
import Vision
import NutritionCore
import NutritionModels
#if canImport(FoundationModels) && !targetEnvironment(simulator)
import FoundationModels
#endif

/// One log line per stage of photo logging (console in a debug run, unified log otherwise) with the time since the photo was picked,
/// so a stall shows up as the last stage that printed.
enum PhotoLog {
    private static let logger = Logger(subsystem: "com.jay.NutritionCoach", category: "photo")
    // written by the analysis off the main actor (also after a timeout abandons it) and read on the main actor: one lock for both
    private static let state = OSAllocatedUnfairLock(initialState: (t0: Date(), lastStage: ""))
    /// The last stage that started: what a timeout reports as "where it stalled".
    static var lastStage: String { state.withLock { $0.lastStage } }
    static func begin() { state.withLock { $0 = (Date(), "") } }
    static func line(_ stage: String) {
        let ms = state.withLock { s in s.lastStage = stage; return Int(Date().timeIntervalSince(s.t0) * 1000) }
        logger.notice("photo +\(ms)ms \(stage, privacy: .public)")
        #if DEBUG
        print("[photo] +\(ms)ms \(stage)")
        #endif
    }
}

/// What looking at a photo produced, and what did the looking.
struct PhotoAnalysisResult: Sendable {
    enum Engine: String { case onDevice = "Apple Intelligence on this iPhone", privateCloud = "Private Cloud Compute", vision = "Vision (no Apple Intelligence)" }
    var items: [AIPhotoItem] = []
    var engine = Engine.vision
    /// Vision fallback only: text read off the photo, for a label or a menu.
    var ocrLines: [String] = []
    var barcodes: [String] = []
    var note: String?
}

/// Where the on-device model stands, so the photo screen can say so instead of spinning.
enum PhotoModelState: Equatable {
    case ready, downloading, notEnabled, unsupported, unavailable

    var title: String {
        switch self {
        case .ready: "Ready"
        case .downloading: "Apple Intelligence is still downloading"
        case .notEnabled: "Apple Intelligence is turned off"
        case .unsupported: "Apple Intelligence isn't supported here"
        case .unavailable: "Apple Intelligence isn't available right now"
        }
    }
    var detail: String {
        switch self {
        case .ready: ""
        case .downloading: "Photo meals will work once its model finishes downloading. Until then this reads barcodes and printed labels in a photo."
        case .notEnabled: "Turn it on in Settings > Apple Intelligence & Siri to recognise meals. Until then this reads barcodes and printed labels in a photo."
        case .unsupported: "This device can't run it, so this reads barcodes and printed labels in a photo. Describe and Barcode work as usual."
        case .unavailable: "It can't be used at the moment. This reads barcodes and printed labels in a photo; Describe and Barcode work as usual."
        }
    }
    var symbol: String {
        switch self {
        case .ready: "checkmark.circle"
        case .downloading: "arrow.down.circle"
        case .notEnabled: "switch.2"
        case .unsupported: "iphone.slash"
        case .unavailable: "exclamationmark.circle"
        }
    }
}

enum PhotoStep: Int, CaseIterable {
    case reading, finding, matching
    var title: String { switch self { case .reading: "Reading photo"; case .finding: "Finding foods"; case .matching: "Matching database" } }
}

/// Runs `body`, and returns when it finishes, when `seconds` pass, or when `cancel()` is called, whichever is first. The work is cancelled,
/// and if it ignores cancellation (a model call that never answers) it is simply abandoned, so the screen is never stuck behind it.
final class TimedJob<T: Sendable>: @unchecked Sendable {
    enum Outcome { case value(T), timedOut, cancelled }
    private let lock = NSLock()
    private var cont: CheckedContinuation<Outcome, Never>?
    private var finished = false
    private var work: Task<Void, Never>?

    func run(seconds: Double, _ body: @escaping @Sendable () async -> T) async -> Outcome {
        await withCheckedContinuation { c in
            lock.lock(); cont = c; lock.unlock()
            let w = Task { let v = await body(); self.finish(.value(v)) }
            lock.lock(); work = w; lock.unlock()
            Task { try? await Task.sleep(for: .seconds(seconds)); self.finish(.timedOut) }
        }
    }
    func runOnMain(seconds: Double, _ body: @escaping @MainActor @Sendable () async -> T) async -> Outcome {
        await withCheckedContinuation { c in
            lock.lock(); cont = c; lock.unlock()
            let w = Task { @MainActor in let v = await body(); self.finish(.value(v)) }
            lock.lock(); work = w; lock.unlock()
            Task { try? await Task.sleep(for: .seconds(seconds)); self.finish(.timedOut) }
        }
    }
    func cancel() { finish(.cancelled) }
    private func finish(_ o: Outcome) {
        lock.lock()
        guard !finished, let c = cont else { lock.unlock(); return }
        finished = true; cont = nil; let w = work; lock.unlock()
        c.resume(returning: o); w?.cancel()
    }
}

struct SendBox<T>: @unchecked Sendable { let value: T }

/// The model reads a ~1,024 px photo as well as a 12-megapixel one, in far less time and memory.
enum PhotoPrep {
    #if DEBUG
    static var maxEdge: Double { UserDefaults.standard.double(forKey: "photoEdge") > 0 ? UserDefaults.standard.double(forKey: "photoEdge") : 1024 }     // `-photoEdge 512` for timing experiments
    #else
    static let maxEdge = 1024.0
    #endif
    /// Redraws the photo so its long edge is `maxEdge` and its orientation is baked in (the result is always `.up`).
    static func downscaled(_ image: UIImage) -> CGImage? {
        let s = AIPhoto.scaledSize(width: image.size.width * image.scale, height: image.size.height * image.scale, maxEdge: maxEdge)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: s.width, height: s.height), format: fmt).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: s.width, height: s.height))
        }.cgImage
    }
}

enum PhotoAnalysis {
    static var modelState: PhotoModelState {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        switch SystemLanguageModel.default.availability {
        case .available: return .ready
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return .unsupported
            case .appleIntelligenceNotEnabled: return .notEnabled
            case .modelNotReady: return .downloading
            @unknown default: return .unavailable
            }
        @unknown default: return .unavailable
        }
        #else
        return .unsupported
        #endif
    }

    static var onDeviceAvailable: Bool {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// Private Cloud Compute needs the `com.apple.developer.private-cloud-compute` entitlement. Without it the framework does not throw:
    /// it crashes the app (`Fatal error: Missing entitlement`, seen on a real iPhone). iOS has no API to read your own entitlements, so this
    /// reads them from the embedded provisioning profile (development, ad-hoc and TestFlight builds have one; the simulator and the App Store
    /// do not, and then PCC stays off). The Settings row and every code path below depend on this.
    static let cloudEntitled: Bool = {
        let data = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision").flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
        return ProvisioningProfile.has("com.apple.developer.private-cloud-compute", in: data)
    }()

    #if canImport(FoundationModels) && !targetEnvironment(simulator)
    /// The ONLY place a Private Cloud Compute model is constructed, and it refuses without the entitlement.
    private static func cloudModel() -> PrivateCloudComputeLanguageModel? { cloudEntitled ? PrivateCloudComputeLanguageModel() : nil }
    #endif

    static var cloudAvailable: Bool {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        return cloudModel()?.isAvailable ?? false
        #else
        return false
        #endif
    }

    /// On-device model first (it can call OCR and barcode tools itself); optionally Private Cloud Compute for a hard photo;
    /// the existing Vision code (barcodes, label text) when neither is available or neither finds anything.
    static func analyze(_ image: CGImage, orientation: CGImagePropertyOrientation, allowCloud: Bool) async -> PhotoAnalysisResult {
        // Vision reads the barcodes and printed text first (about 0.2 s). They go to the model as plain text: letting the model call
        // OCR / barcode tools itself made it loop for minutes on a real iPhone (4 s without tools, no answer in 150 s with them).
        let barcodes = await BarcodeVision.codes(in: image, orientation: orientation)
        PhotoLog.line("vision: \(barcodes.count) barcodes")
        let lines = await LabelOCR.lines(in: image, orientation: orientation)
        PhotoLog.line("vision: \(lines.count) text lines")
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        PhotoLog.line("availability on-device=\(SystemLanguageModel.default.availability) cloudAllowed=\(allowCloud) cloudAvailable=\(cloudAvailable)")
        if onDeviceAvailable {
            do {
                PhotoLog.line("on-device model: start")
                let items = try await run(SystemLanguageModel.default, image, orientation, barcodes: barcodes, lines: lines)
                PhotoLog.line("on-device model: done, \(items.count) foods")
                if !items.isEmpty {
                    let allUnsure = items.allSatisfy { $0.confidence == .low }
                    if !(allUnsure && allowCloud && cloudAvailable) { return PhotoAnalysisResult(items: items, engine: .onDevice, ocrLines: lines, barcodes: barcodes) }
                }
            } catch { PhotoLog.line("on-device model: FAILED \(error)") }
        }
        if allowCloud, let cloud = cloudModel(), cloud.isAvailable {
            do {
                PhotoLog.line("private cloud: start")
                let items = try await run(cloud, image, orientation, barcodes: barcodes, lines: lines)
                PhotoLog.line("private cloud: done, \(items.count) foods")
                if !items.isEmpty { return PhotoAnalysisResult(items: items, engine: .privateCloud, ocrLines: lines, barcodes: barcodes, note: "This photo was analyzed with Private Cloud Compute.") }
            } catch { PhotoLog.line("private cloud: FAILED \(error)") }
        }
        #endif
        PhotoLog.line("vision fallback")
        var r = PhotoAnalysisResult(engine: .vision)
        r.barcodes = barcodes
        r.ocrLines = lines
        r.items = barcodes.map { AIPhotoItem(name: "Packaged food", barcode: $0, estimatedGrams: 0, confidence: .high) }
        if !onDeviceAvailable { r.note = "Apple Intelligence isn't available, so only barcodes and printed labels can be read from photos." }
        return r
    }

    #if canImport(FoundationModels) && !targetEnvironment(simulator)
    @Generable struct GeneratedFood {
        @Guide(description: "Plain name to look up in a food database, singular, without quantity. e.g. 'grilled chicken breast', 'jasmine rice'.")
        var name: String
        @Guide(description: "Brand name if it is visible on packaging, otherwise an empty string.")
        var brand: String
        @Guide(description: "Barcode digits from the list of barcodes read from the photo, if one belongs to this food, otherwise an empty string.")
        var barcode: String
        @Guide(description: "Estimated weight in grams of the portion that is actually in the photo.")
        var estimatedGrams: Double
        @Guide(description: "Exactly one of: high, medium, low. Use low when you are guessing what the food is.")
        var confidence: String
        @Guide(description: "Estimated calories of that whole portion, or 0 if you cannot tell.")
        var estimatedKcal: Double
        @Guide(description: "Estimated grams of protein in that portion, or 0.")
        var estimatedProtein: Double
        @Guide(description: "Estimated grams of carbohydrate in that portion, or 0.")
        var estimatedCarbs: Double
        @Guide(description: "Estimated grams of fat in that portion, or 0.")
        var estimatedFat: Double
    }
    @Generable struct GeneratedPhotoMeal { var foods: [GeneratedFood] }

    private static func run(_ model: some LanguageModel, _ image: CGImage, _ orientation: CGImagePropertyOrientation, barcodes: [String], lines: [String]) async throws -> [AIPhotoItem] {
        PhotoLog.line("session: creating (image \(image.width)x\(image.height), \(lines.count) text lines, \(barcodes.count) barcodes, no tools)")
        let session = LanguageModelSession(
            model: model,
            instructions: "You identify the foods and drinks in a photo of a plate, a menu, a fridge or packaged food. Any text and barcodes already read from the photo are listed in the request: use them. List each distinct food once with a realistic portion. Do not invent foods that are not visible.")
        var context = "List the foods and drinks in this photo with estimated portions."
        if !lines.isEmpty { context += "\nText read from the photo:\n" + lines.prefix(40).joined(separator: "\n").prefix(1200) }
        if !barcodes.isEmpty { context += "\nBarcodes read from the photo: " + barcodes.joined(separator: ", ") }
        PhotoLog.line("session: respond begin")
        let response = try await session.respond(generating: GeneratedPhotoMeal.self) {
            context
            Attachment(image, orientation: orientation).label("photo")
        }
        PhotoLog.line("session: respond done, \(response.content.foods.count) raw foods")
        var items = AIPhoto.clean(response.content.foods.map { f in
            let n = Nutrition(kcal: f.estimatedKcal, protein: f.estimatedProtein, carbs: f.estimatedCarbs, fat: f.estimatedFat)
            return AIPhotoItem(name: f.name, brand: f.brand, barcode: f.barcode, estimatedGrams: f.estimatedGrams,
                               confidence: AIConfidence(rawValue: f.confidence.lowercased()) ?? .low, estimatedNutrition: n.kcal > 0 ? n : nil)
        })
        // a barcode Vision read that the model didn't attach to any food still becomes a packaged-food item to look up
        for code in barcodes where !items.contains(where: { $0.barcode == code }) {
            items.append(AIPhotoItem(name: "Packaged food", barcode: code, estimatedGrams: 0, confidence: .high))
        }
        return items
    }
    #endif
}
