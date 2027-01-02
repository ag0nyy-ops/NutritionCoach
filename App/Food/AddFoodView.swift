import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// Everything Add Food opens is pushed inside its one sheet (a back button, no sheets on sheets, nothing timed).
private enum AddRoute: Hashable {
    case detail(FoodDetailTarget), quick, describe, newFood, newRecipe, photo, places, menuItem(place: String)
}

/// The Search tab: find a food (library + Open Food Facts + USDA), or scan / describe / quick-add one.
struct AddFoodView: View {
    @ScaledMetric(relativeTo: .title3) private var tileIconHeight: CGFloat = 26          // the tile icons and tiles grow with the text instead of overlapping their labels
    @ScaledMetric(relativeTo: .caption2) private var tileWidth: CGFloat = 84
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \FoodItem.name) private var library: [FoodItem]
    @State private var model = FoodSearchModel()
    @State private var tab = 0
    @State private var added: [String: UUID] = [:]          // dedupe key -> the log entry the + button created
    @State private var path = NavigationPath()          // untyped: Places pushes its own chain and category pages onto the same stack
    @State private var scanner: ScanMode?
    @State private var comparing = false
    @FocusState private var searchFocused: Bool

    private let tabs = ["Recent", "Favorites", "My Foods", "Recipes"]

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if searching {
                    resultsSection
                } else {
                    Section {
                        Picker("Add to", selection: Binding(get: { router.addMeal }, set: { router.addMeal = $0 })) {
                            ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        .pickerStyle(.menu)
                        Button("Compare Two Products", systemImage: "arrow.left.arrow.right") { comparing = true }.tint(.primary)
                    }
                    PhotoInboxSection()
                    if typeSize.isAccessibilitySize {
                        // the tile bar cannot hold six labels at this size ("Bar…", "La…"): the same six ways in are plain rows
                        Section("Add With") {
                            ForEach(addWithItems, id: \.spoken) { item in
                                Button(action: item.action) { Label(item.spoken, systemImage: item.symbol) }.tint(.primary)
                            }
                        }
                    }
                    Section {
                        Picker("Show", selection: $tab) { ForEach(tabs.indices, id: \.self) { Text(tabs[$0]).tag($0) } }
                            .pickerStyle(.segmented)
                            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                    listSection(tabItems, empty: emptyText)
                }
            }
            .safeAreaInset(edge: .bottom) { if !searching, !typeSize.isAccessibilitySize { addWithBar } }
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
                            Button("New Food", systemImage: "fork.knife") { path.append(AddRoute.newFood) }
                            Button("New Recipe", systemImage: "list.bullet.rectangle") { path.append(AddRoute.newRecipe) }
                        } label: { Label("Create", systemImage: "plus") }.tint(.primary)
                    }
                }
            }
            .sensoryFeedback(.success, trigger: router.addedCount)
            .task(id: model.query) { await model.fetch(library: localCandidates) }
            .navigationDestination(for: AddRoute.self) { destination($0).pushedInStack() }
            .fullScreenCover(item: $scanner) { ScannerView(mode: $0, meal: router.addMeal, day: router.logDay) }
            .fullScreenCover(isPresented: $comparing) { CompareScanView(meal: router.addMeal, day: router.logDay) }
            #if DEBUG
            .task {
                if let q = DebugLaunch.searchQuery { model.query = q }
                try? await Task.sleep(for: .seconds(1.2))
                switch DebugLaunch.sheet {
                case "describe": path = NavigationPath([AddRoute.describe])
                case "quick": path = NavigationPath([AddRoute.quick])
                case "recipe": path = NavigationPath([AddRoute.newRecipe])
                case "photo": path = NavigationPath([AddRoute.photo])
                case "newFood": path = NavigationPath([AddRoute.newFood])
                case "places": path = NavigationPath([AddRoute.places])
                case "barcode": scanner = .barcode
                case "label": scanner = .label
                case "detail":
                    if let f = library.first(where: { $0.canSwitchPrep }) {
                        path = NavigationPath([AddRoute.detail(FoodDetailTarget(candidate: FoodRepository.candidate(f), meal: router.addMeal, day: router.logDay, fromSearch: true,
                                                         lastPortion: Portion(.ounces, 8), lastPrep: .raw))])
                    }
                case "detailServing":       // a food with a household serving and alternates, opened with a typed amount
                    var c = FoodCandidate(name: "Egg, whole, raw", externalID: "demo-egg", source: .usda, per100g: Nutrition(kcal: 143, protein: 12.6, carbs: 0.7, fat: 9.5),
                                          servingGrams: 50, servingLabel: "1 egg (50 g)")
                    c.servings = [Serving(quantity: 1, unit: "cup", grams: 245)]
                    path = NavigationPath([AddRoute.detail(FoodDetailTarget(candidate: c, meal: router.addMeal, day: router.logDay, fromSearch: true,
                                                     applied: QuantityQuery.parse("2 eggs").flatMap { ServingResolver.apply($0, to: c.resolvedServing) }))])
                default: break
                }
            }
            #endif
        }
        .healthAccent(.nutrition)
        .onDisappear { added = [:]; router.addedCount = 0 }            // on the sheet itself: the root list also "disappears" whenever a page is pushed
    }

    @ViewBuilder private func destination(_ route: AddRoute) -> some View {
        switch route {
        case .detail(let target): FoodDetailView(target: target)
        case .quick: QuickAddSheet(meal: router.addMeal, day: router.logDay, countsAsAdded: true)
        case .describe: DescribeView(meal: router.addMeal, day: router.logDay)
        case .newFood: CustomFoodForm(prefill: nil, meal: router.addMeal, day: router.logDay)
        case .newRecipe: RecipeEditor()
        case .photo: PhotoMealView(meal: router.addMeal, day: router.logDay) { path = NavigationPath([$0 == .describe ? AddRoute.describe : AddRoute.quick]) }
        case .places:
            RestaurantsView(meal: router.addMeal, day: router.logDay,
                            onFallback: { next in path = NavigationPath([next == .describe ? AddRoute.describe : AddRoute.photo]) },
                            onOpen: { path.append(AddRoute.detail($0)) }, onNewItem: { path.append(AddRoute.menuItem(place: $0)) })
        case .menuItem(let place): CustomFoodForm(prefill: CustomFoodPrefill(brand: place, restaurantItem: true), meal: router.addMeal, day: router.logDay)
        }
    }

    /// Every way of adding food, as one row of identical labelled tiles pinned under the Recents (one tap away, always visible).
    private var addWithItems: [(title: String, symbol: String, spoken: String, action: () -> Void)] {
        let all: [(title: String, symbol: String, spoken: String, action: () -> Void)] =
        [("Barcode", "barcode.viewfinder", "Scan Barcode", { scanner = .barcode }),
         ("Label", "text.viewfinder", "Scan Label", { scanner = .label }),
         ("Places", "fork.knife", "Restaurants and Places", { path.append(AddRoute.places) }),
         ("Photo", "camera", "Log from a Photo", { path.append(AddRoute.photo) }),
         ("Describe", "sparkles", "Describe a Meal", { path.append(AddRoute.describe) }),
         ("Calories", "bolt", "Quick Add Calories", { path.append(AddRoute.quick) })]
        return PhotoAnalysis.supported ? all : all.filter { $0.title != "Photo" }          // no Photo tile without Apple Intelligence
    }

    private var addWithBar: some View {
        let tiles = ForEach(addWithItems, id: \.spoken) { addWith($0.title, $0.symbol, spoken: $0.spoken, action: $0.action) }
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
                Image(systemName: symbol).font(.title3).symbolRenderingMode(.monochrome).foregroundStyle(.primary).frame(height: tileIconHeight)
                Text(title).font(.caption2).foregroundStyle(.primary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .frame(width: typeSize >= .xLarge ? min(tileWidth, 150) : nil)
        }
        .buttonStyle(.plain).background(Color(.tertiarySystemFill), in: .rect(cornerRadius: Theme.Radius.control))        // plain, so the label gets the whole tile width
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
                    Button("Create “\(model.query)”", systemImage: "plus") { path.append(AddRoute.newFood) }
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
                // at accessibility sizes the calories go under the name instead of squeezing it into a column of a few letters
                let names = VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).oneLineUnlessLargeText()
                    Text(FoodRowText.subtitle(c, portion: last, applied: applied)).font(.footnote).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                let kcal = Text(FoodRowText.kcal(c, portion: last, applied: applied)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                Group {
                    if typeSize.isAccessibilitySize { VStack(alignment: .leading, spacing: 4) { names; kcal } }
                    else { HStack(alignment: .firstTextBaseline, spacing: 8) { names; Spacer(minLength: 4); kcal.lineLimit(1) } }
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
        path.append(AddRoute.detail(FoodDetailTarget(candidate: c, meal: router.addMeal, day: router.logDay, fromSearch: true,
                                             lastPortion: last, lastPrep: lib.flatMap { $0.lastAmount > 0 && $0.lastPrep != .none ? $0.lastPrep : FoodRepository.defaultPrep($0) },
                                             applied: model.applied(c), onAdded: { added[c.dedupeKey] = $0.id })))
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
