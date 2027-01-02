import SwiftUI
import SwiftData
import VisionKit
import AVFoundation
import NutritionCore
import NutritionModels
import HealthDesign

/// Scan one product, then another, and see them side by side. Built on the same live scanner as food logging.
struct CompareScanView: View {
    let meal: Meal
    let day: Date

    private struct Scanned: Identifiable {
        let id = UUID()
        let food: FoodCandidate
        let rated: RatedFood
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var camera = ScanCamera.device()
    @State private var model = LiveScanModel()
    @State private var source = ScanSource()
    @State private var torch = false
    @State private var scanned: [Scanned] = []
    @State private var looking = false
    @State private var note = ""
    @State private var manualCode = ""
    @State private var detail: FoodDetailTarget?

    private var cameraOK: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if cameraOK { LiveCamera(source: source, model: model, device: camera, torch: torch, onBarcode: found).accessibilityIgnoresInvertColors() }
                    else {
                        HStack {
                            TextField("Type a barcode", text: $manualCode).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                            Button("Look Up") { found(manualCode); manualCode = "" }.disabled(manualCode.count < 6)
                        }.padding()
                    }
                }
                .frame(height: cameraOK ? 200 : nil)
                List {
                    Section {
                        if looking { HStack { ProgressView(); Text("Looking it up…") } }
                        else if scanned.count < 2 { Label(scanned.isEmpty ? "Scan the first barcode" : "Now scan the second one", systemImage: "barcode.viewfinder") }
                        else { Text(verdict).font(.headline) }
                        if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
                    }
                    if !scanned.isEmpty {
                        Section { HStack(alignment: .top, spacing: 12) { ForEach(scanned) { column($0) } } }
                    }
                }
            }
            .navigationTitle("Compare").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) }
                ToolbarItemGroup(placement: .primaryAction) {
                    if camera?.hasTorch == true { Button("Flashlight", systemImage: torch ? "flashlight.on.fill" : "flashlight.off.fill") { torch.toggle() } }
                    if !scanned.isEmpty { Button("Start Over") { scanned = []; note = "" } }
                }
            }
            .sheet(item: $detail) { FoodDetailView(target: $0).tallSheet() }
            .sensoryFeedback(.success, trigger: scanned.count)
            .onDisappear { torch = false }
            .task {
                while !Task.isCancelled {                       // the scanner reports a barcode when it is polled
                    try? await Task.sleep(for: .milliseconds(300))
                    _ = source.snapshot()
                }
            }
        }
    }

    private var verdict: String {
        let a = scanned[0].rated.score, b = scanned[1].rated.score
        if a.avoidReason != nil, b.avoidReason != nil { return "Both are on your avoid list." }
        guard let x = a.value, let y = b.value else { return "One has no ingredient list, so they can't be ranked." }
        if abs(x - y) < 3 { return "About the same." }
        let first = x > y
        let (best, other) = first ? (a, b) : (b, a)
        let name = scanned[first ? 0 : 1].food.name
        let why = best.mainDifference(from: other).map { " Main difference: \($0.lowercased())." } ?? ""
        return "\(name) scores higher, by \(abs(x - y)).\(why)"
    }

    private func column(_ item: Scanned) -> some View {
        let s = item.rated.score, f = item.food, n = f.per100g
        return VStack(alignment: .leading, spacing: 8) {
            Text(f.name).font(.subheadline.weight(.semibold)).lineLimit(3)
            if !f.brand.isEmpty { Text(f.brand).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Text(s.value.map(String.init) ?? "–").font(Theme.Typography.metricLarge).monospacedDigit().foregroundStyle(s.tint)
            Text(s.word).font(.footnote.weight(.semibold))
            Divider()
            Text("per 100 g").font(.caption2).foregroundStyle(.secondary)
            ForEach([("kcal", NumFmt.int(n.kcal)), ("protein", NumFmt.g(n.protein)), ("sugar", NumFmt.g(n.sugar)), ("sodium", "\(NumFmt.int(n.sodiumMg)) mg")], id: \.0) { row in
                LabeledContent(row.0, value: row.1).font(.footnote)
            }
            if let first = item.rated.summary?.worth.first { Text(first.title).font(.caption).foregroundStyle(.secondary) }
            Button("Open") { detail = FoodDetailTarget(candidate: f, meal: meal, day: day, fromSearch: true) }.buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func found(_ code: String) {
        guard !looking, !code.isEmpty, !scanned.contains(where: { $0.food.barcode == code }) else { return }
        looking = true; note = ""
        Task {
            defer { looking = false }
            guard let food = await FoodSearchHub.shared.lookup(barcode: code, usdaKey: SharedStore.usdaKey) else {
                note = "\(code) isn't in the food databases, or you're offline."; return
            }
            guard !scanned.contains(where: { $0.food.id == food.id }) else { return }
            let label = await RatedFood.label(for: food)
            let item = Scanned(food: food, rated: RatedFood.rate(food, label: label))
            if scanned.count >= 2 { scanned = [scanned[1], item] } else { scanned.append(item) }
        }
    }
}
