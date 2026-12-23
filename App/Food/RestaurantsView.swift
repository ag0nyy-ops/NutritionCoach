import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// "Places": log a restaurant item that has no barcode. Chain, then menu category, then item (sizes together), from the bundled menus.
/// Anything not listed: add your own item (saved to My Foods), or describe / photograph the meal and match it to the food database.
struct RestaurantsView: View {
    enum Fallback { case describe, photo }
    let meal: Meal
    let day: Date
    let onFallback: (Fallback) -> Void
    /// Open a food's detail page / the new-menu-item form: pushed by the Add Food stack this page lives in, so one path holds every page.
    let onOpen: (FoodDetailTarget) -> Void
    let onNewItem: (String) -> Void

    private enum Route: Hashable { case place(String), category(place: String, category: String) }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.embeddedInStack) private var embedded
    @Query(sort: \FoodItem.name) private var library: [FoodItem]
    @State private var index: LocalFoodIndex?
    @State private var chains: [String] = []
    @State private var query = ""
    @State private var loaded = false

    /// Places you added items for yourself (custom foods with a restaurant name).
    private var myPlaces: [String] { Array(Set(library.filter { $0.source == .custom && !$0.brand.isEmpty && FoodRepository.candidate($0).isWeightless }.map(\.brand))).sorted() }
    private func matches(_ name: String) -> Bool { query.trimmingCharacters(in: .whitespaces).isEmpty || FoodText.normalize(name).contains(FoodText.normalize(query)) }

    var body: some View {
        StackIfNeeded {
            List {
                let mine = myPlaces.filter(matches), listed = chains.filter(matches)
                if !mine.isEmpty { Section("My Places") { ForEach(mine, id: \.self) { p in NavigationLink(p, value: Route.place(p)) } } }
                if !listed.isEmpty {
                    Section("Chains") { ForEach(listed, id: \.self) { p in NavigationLink(p, value: Route.place(p)) } }
                } else if loaded, mine.isEmpty {
                    Section { ContentUnavailableView.search(text: query).listRowBackground(Color.clear) }
                } else if !loaded {
                    Section { HStack { ProgressView(); Text("Loading menus…").foregroundStyle(.secondary) } }
                }
                Section {
                    Button("Add a Custom Item", systemImage: "plus") { onNewItem(query.trimmingCharacters(in: .whitespaces)) }
                    Button("Describe the Meal", systemImage: "sparkles") { onFallback(.describe) }          // the one sheet's stack swaps this page for that one
                    if PhotoAnalysis.supported { Button("Log from a Photo", systemImage: "camera") { onFallback(.photo) } }
                } header: { Text("Place Not Listed") } footer: {
                    Text("A description or photo is read on this iPhone and matched to the food database. A custom item is saved to My Foods.")
                }
                Section { } footer: {
                    Text("Chain menus: MenuStat, NYC Department of Health and Mental Hygiene, 2018 menu year. Menus change; check the restaurant's current numbers when it matters. Lab-analyzed items: USDA FoodData Central.")
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Restaurant")
            .autocorrectionDisabled()
            .navigationTitle("Places").navigationBarTitleDisplayMode(.inline)
            .toolbar { if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) } } }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .place(let p): placeScreen(p)
                case .category(let p, let c): categoryScreen(p, c)
                }
            }
            .task {
                let engine = await FoodSearchHub.shared.engine
                index = engine.index; chains = (engine.index?.chains ?? []).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }; loaded = true
            }
        }
        .healthAccent(.nutrition)
    }

    // MARK: a place: its menu categories and your own items there

    private func placeScreen(_ place: String) -> some View {
        let categories = index?.menuCategories(chain: place) ?? []
        let mine = library.filter { $0.source == .custom && $0.brand.caseInsensitiveCompare(place) == .orderedSame }.map(FoodRepository.candidate)
        return List {
            if let menu = ChainMenuStore.menu(for: place) {
                Section { NavigationLink("Build your own", destination: { ChainBuilderView(menu: menu, meal: meal, day: day) }) } footer: {
                    Text("Pick the pieces; the total follows. Amounts start at regular.")
                }
            }
            if !mine.isEmpty { Section("My Items") { ForEach(mine) { c in itemRow(c, title: c.name) } } }
            if !categories.isEmpty {
                Section("Menu") {
                    ForEach(categories, id: \.name) { c in
                        NavigationLink(value: Route.category(place: place, category: c.name)) { LabeledContent(c.name, value: "\(c.count)") }
                    }
                }
            }
            Section { Button("Add a Custom Item", systemImage: "plus") { onNewItem(place) } } footer: {
                Text("For an item that isn't listed, or whose numbers have changed.")
            }
        }
        .navigationTitle(place).navigationBarTitleDisplayMode(.inline)
    }

    // MARK: a category: items, with the sizes of one item together

    private func categoryScreen(_ place: String, _ category: String) -> some View {
        let items = index?.menuItems(chain: place, category: category) ?? []
        return List {
            ForEach(items) { item in
                if item.sizes.count == 1, let c = index?.food(key: item.sizes[0].key) {
                    itemRow(c, title: item.name)
                } else {
                    DisclosureGroup(item.name) {
                        ForEach(item.sizes) { size in
                            if let c = index?.food(key: size.key) { itemRow(c, title: size.label.isEmpty ? "Regular" : size.label) }
                        }
                    }
                }
            }
        }
        .navigationTitle(category).navigationBarTitleDisplayMode(.inline)
    }

    private func itemRow(_ c: FoodCandidate, title: String) -> some View {
        Button {
            onOpen(FoodDetailTarget(candidate: c, meal: meal, day: day, fromSearch: true))
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text("\(c.servingLabel) · \(NumFmt.macros(c.perServing))").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text("\(NumFmt.grouped(c.perServing.kcal)) kcal").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
    }
}
