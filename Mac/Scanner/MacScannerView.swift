import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Hold a barcode or a Nutrition Facts label up to the Mac's camera. A barcode looks the product up (your foods, the bundled index,
/// then Open Food Facts and USDA); a label is read over several frames until the numbers agree, then you check them and log.
struct MacScannerView: View {
    @Environment(\.modelContext) private var context
    @Environment(MacLogState.self) private var state
    @Query private var library: [FoodItem]
    @State private var camera = MacCamera()
    @State private var stabilizer = LabelStabilizer()
    @State private var phase = Phase.scanning
    @State private var lastCode: String?
    @State private var codeHits = 0
    @State private var labelProgress = 0.0
    @State private var sawPanel = false
    @State private var labelBarcode: String?
    @State private var found: FoodItem?
    @State private var label: LabelDraft?

    enum Phase: Equatable { case scanning, lookingUp(String), notFound(String) }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                switch camera.access {
                case .denied:
                    ContentUnavailableView("Camera is off for Nutrition", systemImage: "video.slash",
                                           description: Text("Turn it on in System Settings > Privacy & Security > Camera, then come back."))
                default:
                    CameraPreview(camera: camera)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)))
                    hint
                }
            }
            .padding()

            HStack(spacing: 14) {
                if camera.devices.count > 1 {
                    Picker("Camera", selection: Binding(get: { camera.deviceID ?? "" }, set: { camera.deviceID = $0 })) {
                        ForEach(camera.devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                    }
                    .frame(maxWidth: 260)
                }
                Toggle("Mirror", isOn: Binding(get: { camera.mirrored }, set: { camera.mirrored = $0 }))
                    .help("Off: text reads the right way round. On: moves like a mirror.")
                Spacer()
                if case .notFound(let code) = phase {
                    Text("No product for \(code).").foregroundStyle(.secondary)
                    Button("Scan the Label") { labelBarcode = code; resume() }
                }
            }
            .padding([.horizontal, .bottom])
        }
        .navigationTitle("Scan")
        .task { await camera.start(onReading: handle) }
        .onDisappear { camera.stop() }
        .sheet(item: $found, onDismiss: resume) { f in PortionSheet(food: f) }
        .sheet(item: $label, onDismiss: resume) { d in LabelConfirmSheet(draft: d) }
    }

    @ViewBuilder private var hint: some View {
        let text: String = switch phase {
        case .scanning:
            sawPanel ? "Reading the label… hold it still" : (labelBarcode != nil ? "Now hold the Nutrition Facts label up" : "Hold a barcode or a nutrition label up to the camera")
        case .lookingUp(let code): "Looking up \(code)…"
        case .notFound: "Not found. Try the label instead."
        }
        VStack(spacing: 8) {
            Text(text).font(.headline)
            if sawPanel, case .scanning = phase { ProgressView(value: labelProgress).frame(width: 220) }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .padding(18)
    }

    private func handle(_ r: MacCamera.Reading) {
        guard phase == .scanning, found == nil, label == nil else { return }
        if labelBarcode == nil, let code = r.barcodes.first {
            codeHits = code == lastCode ? codeHits + 1 : 1
            lastCode = code
            if codeHits >= 2 { lookUp(code) }                 // two frames in a row: not a misread
            return
        }
        guard NutritionPanel.isPanel(lines: r.lines) else { return }
        sawPanel = true
        switch stabilizer.add(LabelParser.parse(lines: r.lines)) {
        case .none: break
        case .progress(let p): labelProgress = p
        case .stable(let l, let mismatch):
            camera.pause(true)
            label = LabelDraft(label: l, energyMismatch: mismatch, barcode: labelBarcode)
        }
    }

    private func lookUp(_ code: String) {
        phase = .lookingUp(code)
        camera.pause(true)
        if let hit = library.first(where: { $0.barcode == code }) { found = hit; phase = .scanning; return }
        Task {
            if let c = await FoodSearchHub.shared.lookup(barcode: code, usdaKey: SharedStore.usdaKey) {
                found = FoodRepository.upsert(c, context: context)
                try? context.save()
                phase = .scanning
            } else {
                phase = .notFound(code)
            }
        }
    }

    private func resume() {
        phase = .scanning
        lastCode = nil; codeHits = 0
        stabilizer.reset(); labelProgress = 0; sawPanel = false
        if label == nil, found == nil { camera.pause(false) }
    }
}

struct LabelDraft: Identifiable {
    let id = UUID()
    var label: ParsedLabel
    var energyMismatch: Bool
    var barcode: String?
}

/// Check what the camera read, name the food, log it.
struct LabelConfirmSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(MacLogState.self) private var state
    let draft: LabelDraft
    @State private var name = ""
    @State private var per100 = false
    @State private var servingGrams: Double?
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var servings: Double = 1
    @State private var meal: Meal = FoodRepository.defaultMeal()

    init(draft: LabelDraft) {
        self.draft = draft
        let l = draft.label
        _per100 = State(initialValue: l.basis == .per100g)
        _servingGrams = State(initialValue: l.servingGrams)
        _kcal = State(initialValue: l.kcal); _protein = State(initialValue: l.protein)
        _carbs = State(initialValue: l.carbs); _fat = State(initialValue: l.fat)
    }

    private var entered: Nutrition {
        var n = draft.label.perServing
        n.kcal = kcal ?? 0; n.protein = protein ?? 0; n.carbs = carbs ?? 0; n.fat = fat ?? 0
        return n
    }
    private var serving: Double { per100 ? 100 : (servingGrams ?? 0) }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (kcal ?? 0) > 0 && serving > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Check the label").font(.title2.weight(.semibold))
            if draft.energyMismatch {
                Label("The calories don't add up from the macros. Check the numbers against the label.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            Form {
                TextField("Name", text: $name)
                Picker("Numbers are per", selection: $per100) { Text("Serving").tag(false); Text("100 g").tag(true) }
                    .pickerStyle(.segmented)
                if !per100 { TextField("Serving size (g)", value: $servingGrams, format: .number) }
                TextField("Calories", value: $kcal, format: .number)
                TextField("Protein (g)", value: $protein, format: .number)
                TextField("Carbs (g)", value: $carbs, format: .number)
                TextField("Fat (g)", value: $fat, format: .number)
                Divider()
                TextField(per100 ? "Amount (× 100 g)" : "Servings eaten", value: $servings, format: .number)
                Picker("Meal", selection: $meal) { ForEach(Meal.allCases, id: \.self) { Text(MealNames.name($0)).tag($0) } }
            }
            if !per100, servingGrams == nil {
                Text("Type the serving weight in grams (it's on the label next to the serving size).").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save and Log") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(!valid)
            }
        }
        .padding(22)
        .frame(width: 460)
        .onAppear { meal = state.meal }
    }

    private func save() {
        let sg = serving
        let per100g = per100 ? entered : entered.scaled(by: 100 / sg)
        let labelText = per100 ? "100 g" : (draft.label.servingText.map { $0.isEmpty ? "\(Fmt.int(sg)) g" : $0 } ?? "\(Fmt.int(sg)) g")
        let f = FoodItem(name: name.trimmingCharacters(in: .whitespaces), source: .custom, per100g: per100g, servingGrams: sg, servingLabel: labelText)
        f.barcode = draft.barcode
        context.insert(f)
        FoodRepository.log(food: f, grams: sg * servings, servings: servings, unit: .servings, amount: servings, meal: meal, day: state.day, context: context)
        state.meal = meal
        dismiss()
    }
}
