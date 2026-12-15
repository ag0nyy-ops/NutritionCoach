import SwiftUI
import SwiftData
import Vision
import VisionKit
import NutritionCore
import NutritionModels
import HealthDesign

/// "Edit" under a chain burger's calories: change what is in it (add or remove pieces, same − number + editor as the builder),
/// or scan the receipt and apply its modifier lines ("NO PICKLE", "+ BACON").
struct BurgerEditView: View {
    let menu: ChainBuilderMenu
    let itemName: String
    let fallback: Nutrition
    let meal: Meal
    let day: Date

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var edit: BurgerEdit?
    @State private var scanning = false
    @State private var reading = false
    @State private var scanNote: String?
    @State private var saved = false

    var body: some View {
        NavigationStack {
            if let e = edit {
                List {
                    Section {
                        VStack(spacing: 6) {
                            Text(e.itemName).font(.headline).multilineTextAlignment(.center)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text("\(Int(e.total.kcal.rounded()))").font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                                Text("kcal").font(.title3).foregroundStyle(.secondary)
                            }
                            let d = Int((e.total.kcal - e.base.kcal).rounded())
                            if d != 0 { Text("\(d > 0 ? "+" : "−")\(abs(d)) from the published \(Int(e.base.kcal.rounded()))").font(.footnote).foregroundStyle(.secondary) }
                            Text("P \(Int(e.total.protein.rounded())) · C \(Int(e.total.carbs.rounded())) · F \(Int(e.total.fat.rounded())) g").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    Section {
                        Button { scanning = true } label: { Label(reading ? "Reading receipt…" : "Scan receipt", systemImage: "doc.viewfinder") }
                            .disabled(reading || !VNDocumentCameraViewController.isSupported)
                    } footer: {
                        Text(scanNote ?? (VNDocumentCameraViewController.isSupported ? "Reads lines like “NO PICKLE” and “+ BACON” and applies them." : "Receipt scanning needs the camera."))
                    }
                    let inBurger = e.pool.filter { e.defaults[$0.id] != nil || e.amount(of: $0) > 0 }
                    Section(e.hasIngredientList ? "In this burger" : "Added") {
                        if inBurger.isEmpty { Text("Nothing added yet").foregroundStyle(.secondary) }
                        ForEach(inBurger) { c in
                            BurgerAmountRow(component: c, amount: e.amount(of: c), defaultAmount: e.defaults[c.id] ?? 0,
                                            step: { edit?.step(c, by: $0) }, set: { edit?.set(c, to: $0) })
                        }
                    }
                    Section {
                        Menu {
                            ForEach(e.pool.filter { !inBurger.contains($0) }) { c in
                                Button("\(c.name) (+\(Int(c.nutrition.kcal.rounded())) kcal)") { edit?.step(c, by: 1) }
                            }
                        } label: { Label("Add a piece", systemImage: "plus.circle") }
                    } footer: {
                        if !e.hasIngredientList { Text("This item's ingredient list isn't in the chain data yet, so pieces can be added but the ones already in it can't be taken out.") }
                    }
                }
                .navigationTitle("Edit").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Log \(Int(e.total.kcal.rounded())) kcal") { log(e) } }
                }
            } else {
                ContentUnavailableView("Can't edit this item", systemImage: "fork.knife", description: Text("The chain data doesn't have it."))
            }
        }
        .onAppear { if edit == nil { edit = BurgerEdit(menu: menu, itemName: itemName, fallback: fallback) } }
        .fullScreenCover(isPresented: $scanning) { DocumentScanner { images in scanning = false; read(images) } onCancel: { scanning = false }.ignoresSafeArea() }
        .sensoryFeedback(.success, trigger: saved)
    }

    private func log(_ e: BurgerEdit) {
        FoodRepository.quickAdd(e.total, meal: meal, day: day, context: context)
        saved.toggle(); dismiss()
    }

    /// Text recognition on the scanned pages, then the same mod lines the parser knows.
    private func read(_ images: [CGImage]) {
        guard !images.isEmpty else { return }
        reading = true
        Task {
            var lines: [String] = []
            for img in images {
                let req = VNRecognizeTextRequest(); req.recognitionLevel = .accurate; req.usesLanguageCorrection = false
                try? VNImageRequestHandler(cgImage: img).perform([req])
                lines += (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            }
            await MainActor.run {
                reading = false
                guard var e = edit else { return }
                let r = e.apply(receiptLines: lines)
                edit = e
                scanNote = r.applied.isEmpty && r.unmatched.isEmpty ? "No modifier lines found on that receipt."
                    : (r.applied.isEmpty ? "" : "Applied: " + r.applied.joined(separator: ", ") + ". ") + (r.unmatched.isEmpty ? "" : "Not in this item: " + r.unmatched.joined(separator: ", ") + ".")
            }
        }
    }
}

private struct BurgerAmountRow: View {
    let component: BuilderComponent
    let amount: Double
    let defaultAmount: Double
    let step: (Int) -> Void
    let set: (Double) -> Void
    @State private var editing = false
    @State private var text = ""
    @FocusState private var focused: Bool
    private func fmt(_ a: Double) -> String { a.formatted(.number.precision(.fractionLength(0...2))) }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(component.name).lineLimit(2).strikethrough(amount == 0 && defaultAmount > 0)
                Text(amount == defaultAmount ? "\(Int(component.nutrition.kcal.rounded())) kcal each" : amount == 0 ? "removed" : "was \(fmt(defaultAmount))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button { step(-1) } label: { Image(systemName: "minus.circle.fill").font(.title2) }.buttonStyle(.borderless).accessibilityLabel("Less \(component.name)")
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color(.tertiarySystemFill))
                if editing {
                    TextField("", text: $text).focused($focused).keyboardType(.decimalPad).multilineTextAlignment(.center).monospacedDigit()
                        .onSubmit { commit() }
                        .onKeyPress(.escape) { editing = false; return .handled }
                        .onChange(of: focused) { _, f in if !f { editing = false } }
                } else {
                    Text(fmt(amount)).monospacedDigit().onTapGesture { text = fmt(amount); editing = true; focused = true }
                }
            }
            .frame(width: 56, height: 34)
            Button { step(1) } label: { Image(systemName: "plus.circle.fill").font(.title2) }.buttonStyle(.borderless).accessibilityLabel("More \(component.name)")
        }
    }
    private func commit() { if let v = BuilderState.parseAmount(text) { set(v) }; editing = false }
}

/// The system document camera, returning each scanned page as an image.
private struct DocumentScanner: UIViewControllerRepresentable {
    let onScan: ([CGImage]) -> Void
    let onCancel: () -> Void
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let v = VNDocumentCameraViewController(); v.delegate = context.coordinator; return v
    }
    func updateUIViewController(_ v: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onScan, onCancel) }
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: ([CGImage]) -> Void, onCancel: () -> Void
        init(_ s: @escaping ([CGImage]) -> Void, _ c: @escaping () -> Void) { onScan = s; onCancel = c }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onScan((0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).cgImage })
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { onCancel() }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { onCancel() }
    }
}
