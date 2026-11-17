import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

private enum AddSheet: Identifiable {
    case quick, describe, newFood, newRecipe, photo, places
    var id: Int { switch self { case .quick: 0; case .describe: 1; case .newFood: 2; case .newRecipe: 3; case .photo: 4; case .places: 5 } }
}

/// The Search tab: find a food (library + Open Food Facts + USDA), or scan / describe / quick-add one.
struct AddFoodView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \FoodItem.name) private var library: [FoodItem]
    @State private var model = FoodSearchModel()
    @State private var tab = 0
    @State private var added: [String: UUID] = [:]          // dedupe key -> the log entry the + button created
    @State private var detail: FoodDetailTarget?
    @State private var sheet: AddSheet?
    @State private var scanner: ScanMode?
    @FocusState private var searchFocused: Bool

    private let tabs = ["Recent", "Favorites", "My Foods", "Recipes"]

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    resultsSection
                } else {
                    Section {
                        Picker("Add to", selection: Binding(get: { router.addMeal }, set: { router.addMeal = $0 })) {
                            ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                    Section {
                        Picker("Show", selection: $tab) { ForEach(tabs.indices, id: \.self) { Text(tabs[$0]).tag($0) } }
                            .pickerStyle(.segmented)
                            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                    listSection(tabItems, empty: emptyText)
                }
            }
            .safeAreaInset(edge: .bottom) { if !searching { addWithBar } }
            .listSectionSpacing(.compact)
            .contentMargins(.top, 0, for: .scrollContent)
            .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Foods, brands, recipes")
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .navigationTitle("Add Food").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { router.showAddFood = false }.tint(.primary) }
                ToolbarItem(placement: .topBarTrailing) {
                    if router.addedCount > 0 {
                        Button("Done") { router.addedCount = 0; added = [:]; router.showAddFood = false }.buttonStyle(.glassProminent).tint(.actionGreen)
                    } else {
                        Menu {
                            Button("New Food", systemImage: "fork.knife") { sheet = .newFood }
                            Button("New Recipe", systemImage: "list.bullet.rectangle") { sheet = .newRecipe }
                        } label: { Label("Create", systemImage: "plus") }.tint(.primary)
                    }
                }
            }
            .sensoryFeedback(.success, trigger: router.addedCount)
            .task(id: model.query) { await model.fetch(library: localCandidates) }
            .sheet(item: $detail) { FoodDetailView(target: $0) }
            .sheet(item: $sheet) { which in
                switch which {
                case .quick: QuickAddSheet(meal: router.addMeal, day: router.logDay, countsAsAdded: true).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
                case .describe: DescribeView(meal: router.addMeal, day: router.logDay)
                case .newFood: CustomFoodForm(prefill: nil, meal: router.addMeal, day: router.logDay)
                case .newRecipe: RecipeEditor()
                case .photo: PhotoMealView(meal: router.addMeal, day: router.logDay) { sheet = $0 == .describe ? .describe : .quick }
                case .places: RestaurantsView(meal: router.addMeal, day: router.logDay) { next in
                    // the place isn't listed: hand over to the describe / photo flow once this sheet has closed
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { sheet = next == .describe ? .describe : .photo }
                }
                }
            }
            .fullScreenCover(item: $scanner) { ScannerView(mode: $0, meal: router.addMeal, day: router.logDay) }
            .onDisappear { added = [:]; router.addedCount = 0 }
            #if DEBUG
            .task {
                if let q = DebugLaunch.searchQuery { model.query = q }
                try? await Task.sleep(for: .seconds(1.2))
                switch DebugLaunch.sheet {
                case "describe": sheet = .describe
                case "quick": sheet = .quick
                case "recipe": sheet = .newRecipe
                case "photo": sheet = .photo
                case "newFood": sheet = .newFood
                case "places": sheet = .places
                case "barcode": scanner = .barcode
                case "label": scanner = .label
                case "detail":
                    if let f = library.first(where: { $0.canSwitchPrep }) {
                        detail = FoodDetailTarget(candidate: FoodRepository.candidate(f), meal: router.addMeal, day: router.logDay, fromSearch: true,
                                                  lastPortion: Portion(.ounces, 8), lastPrep: .raw)
                    }
                case "detailServing":       // a food with a household serving and alternates, opened with a typed amount
                    var c = FoodCandidate(name: "Egg, whole, raw", externalID: "demo-egg", source: .usda, per100g: Nutrition(kcal: 143, protein: 12.6, carbs: 0.7, fat: 9.5),
                                          servingGrams: 50, servingLabel: "1 egg (50 g)")
                    c.servings = [Serving(quantity: 1, unit: "cup", grams: 245)]
                    detail = FoodDetailTarget(candidate: c, meal: router.addMeal, day: router.logDay, fromSearch: true,
                                              applied: QuantityQuery.parse("2 eggs").flatMap { ServingResolver.apply($0, to: c.resolvedServing) })
                default: break
                }
            }
            #endif
        }
        .tint(.actionGreen)
        .presentationDetents([.large])
    }

    /// Every way of adding food, as one row of identical labelled tiles pinned under the Recents (one tap away, always visible).
    private var addWithBar: some View {
        let tiles = Group {
            addWith("Barcode", "barcode.viewfinder", spoken: "Scan Barcode") { scanner = .barcode }
            addWith("Label", "text.viewfinder", spoken: "Scan Label") { scanner = .label }
            addWith("Places", "fork.knife", spoken: "Restaurants and Places") { sheet = .places }
            addWith("Photo", "camera", spoken: "Log from a Photo") { sheet = .photo }
            addWith("Describe", "sparkles", spoken: "Describe a Meal") { sheet = .describe }
            addWith("Calories", "bolt", spoken: "Quick Add Calories") { sheet = .quick }
        }
        return Group {
            if typeSize >= .xLarge { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { tiles }.padding(.horizontal, 16) } }
            else { HStack(spacing: 8) { tiles }.padding(.horizontal, 16) }
        }
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 26))          // a floating card like the rest of the app, opaque so rows don't ghost through it
        .padding(.horizontal, 10).padding(.bottom, 2)
    }

    private func addWith(_ title: String, _ symbol: String, spoken: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3).symbolRenderingMode(.monochrome).foregroundStyle(.primary).frame(height: 26)
                Text(title).font(.caption2).foregroundStyle(.primary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .frame(width: typeSize >= .xLarge ? 84 : nil)
        }
        .buttonStyle(.plain).background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))        // plain, so the label gets the whole tile width
        .accessibilityLabel(spoken)
    }

    private var searching: Bool { !model.query.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: lists

    private var libraryByID: [UUID: FoodItem] { Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) }) }
    private var localCandidates: [FoodCandidate] { library.map(FoodRepository.candidate) }

    private var tabItems: [FoodCandidate] {
        switch tab {
        case 0: library.filter { $0.useCount > 0 }.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }.prefix(40).map(FoodRepository.candidate)
        case 1: library.filter(\.isFavorite).map(FoodRepository.candidate)
        case 2: library.filter { $0.source == .custom }.map(FoodRepository.candidate)
        default: library.filter { $0.source == .recipe }.map(FoodRepository.candidate)
        }
    }

    private var emptyText: String {
        switch tab {
        case 0: "Foods you log show up here for one-tap logging."
        case 1: "Tap the star on a food to keep it here."
        case 2: "Foods you create or scan from a label live here."
        default: "Recipes you build show up here. Tap + to make one."
        }
    }

    @ViewBuilder private var resultsSection: some View {
        let items = model.foods
        if model.offline {
            Section { Label(FoodRowText.friendly(model.errors), systemImage: "wifi.slash").foregroundStyle(.secondary); Button("Try Again") { Task { await model.fetch(library: localCandidates) } } }
        }
        if let c = model.barcodeHit { Section("Barcode") { row(c) } }
        if items.isEmpty, model.barcodeHit == nil {
            Section {
                if model.loading { HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) } }
                else {
                    ContentUnavailableView.search(text: model.query).listRowBackground(Color.clear)
                    Button("Create “\(model.query)”", systemImage: "plus") { sheet = .newFood }
                }
            }
        } else {
            ForEach(model.groups, id: \.group) { g in
                Section(g.group.rawValue) { ForEach(g.foods) { row($0) } }
            }
            if model.loading { Section { HStack { ProgressView(); Text("Searching online…").foregroundStyle(.secondary) } } }
        }
    }

    @ViewBuilder private func listSection(_ items: [FoodCandidate], empty: String) -> some View {
        if items.isEmpty {
            Section {
                ContentUnavailableView(tabs[tab], systemImage: ["clock", "star", "fork.knife", "list.bullet.rectangle"][tab], description: Text(empty))
                    .listRowBackground(Color.clear)
            }
        } else {
            Section { ForEach(items) { row($0) } }
        }
    }

    private func row(_ c: FoodCandidate) -> some View {
        let lib = c.localID.flatMap { libraryByID[$0] }
        let last = lib.flatMap { $0.lastAmount > 0 ? Portion($0.lastUnit, $0.lastAmount) : nil }
        let isAdded = added[c.dedupeKey] != nil
        let applied = model.applied(c)
        return HStack(spacing: 12) {
            Button { open(c, lib) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).lineLimit(1)
                        Text(FoodRowText.subtitle(c, portion: last, applied: applied)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Text(FoodRowText.kcal(c, portion: last, applied: applied)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { toggleAdd(c, lib) } label: {
                Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle.fill").font(.title).symbolRenderingMode(.palette).foregroundStyle(.white, .green)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
                    .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: isAdded)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isAdded ? "Remove \(c.name)" : "Add \(c.name)")
            .accessibilityAddTraits(isAdded ? .isSelected : [])
        }
    }

    // MARK: actions

    private func open(_ c: FoodCandidate, _ lib: FoodItem?) {
        let last = lib.flatMap { $0.lastAmount > 0 ? Portion($0.lastUnit, $0.lastAmount) : nil }
        detail = FoodDetailTarget(candidate: c, meal: router.addMeal, day: router.logDay, fromSearch: true,
                                  lastPortion: last, lastPrep: lib.flatMap { $0.lastAmount > 0 && $0.lastPrep != .none ? $0.lastPrep : FoodRepository.defaultPrep($0) },
                                  applied: model.applied(c), onAdded: { added[c.dedupeKey] = $0.id })
    }

    /// One tap: log your last amount (or one serving) to the chosen meal; tap again to undo.
    private func toggleAdd(_ c: FoodCandidate, _ lib: FoodItem?) {
        if let id = added[c.dedupeKey] {
            if let e = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.id == id })))?.first {
                if let f = e.food { f.useCount = max(0, f.useCount - 1) }
                FoodRepository.removeFromHealth(e)
                context.delete(e); try? context.save()
            }
            added[c.dedupeKey] = nil; router.addedCount = max(0, router.addedCount - 1)
            return
        }
        let item = FoodRepository.upsert(c, context: context)
        let e = model.applied(c).map { FoodRepository.log(item, quantity: $0, meal: router.addMeal, day: router.logDay, context: context) }
            ?? FoodRepository.logAgain(item, meal: router.addMeal, day: router.logDay, context: context)
        added[c.dedupeKey] = e.id; router.addedCount += 1
    }
}
