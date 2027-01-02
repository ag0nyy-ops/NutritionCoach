import SwiftUI
import SwiftData
import PeerSync
import NutritionCore
import NutritionModels

/// Weigh-ins: add one, see the list. The iPhone saves Mac weigh-ins to Apple Health when they sync.
struct MacWeightView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.date, order: .reverse) private var weights: [WeightEntry]
    @AppStorage(SettingsKey.weightUnit) private var unitRaw = WeightUnit.lb.rawValue
    @State private var value: Double?
    @State private var date = Date()

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .lb }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField("Weight", value: $value, format: .number).frame(width: 110)
                Text(unit.rawValue).foregroundStyle(.secondary)
                DatePicker("", selection: $date, in: ...Date()).labelsHidden()
                Button("Add") { add() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!valid)
                Spacer()
            }
            .padding()
            List {
                ForEach(weights) { w in
                    HStack {
                        Text(w.date.formatted(date: .abbreviated, time: .shortened))
                        if !w.sourceName.isEmpty { Text(w.sourceName).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text("\(Fmt.one(unit.fromKg(w.kg))) \(unit.rawValue)").monospacedDigit()
                    }
                    .contextMenu { Button("Delete", role: .destructive) { context.delete(w); try? context.save() } }
                }
            }
            .listStyle(.inset)
        }
        .navigationTitle("Weight")
    }

    /// The same range the iPhone accepts.
    private var valid: Bool { value.map { (20...400).contains(unit.toKg($0)) } ?? false }

    private func add() {
        guard let value else { return }
        context.insert(WeightEntry(date: date, kg: unit.toKg(value)))
        try? context.save()
        self.value = nil
        date = Date()
    }
}

/// Pairing and sync status.
struct MacSyncView: View {
    let sync: SyncCoordinator
    @State private var code = ""

    var body: some View {
        Form {
            Section {
                LabeledContent("Status", value: sync.status.text)
                if sync.isPaired, let name = sync.peerName { LabeledContent("iPhone", value: name) }
                if let last = sync.lastSync {
                    LabeledContent("Last sync", value: last.formatted(.relative(presentation: .named)))
                }
            } footer: {
                Text("Sync runs while Nutrition is open on your iPhone and both are on the same Wi-Fi. If both change the same entry before syncing, the iPhone's version is kept.")
            }

            if sync.isPaired {
                Section {
                    HStack {
                        Button("Sync Now") { sync.syncNow() }
                        Spacer()
                        Button("Forget iPhone", role: .destructive) { sync.unpair() }
                    }
                }
            }

            Section(sync.isPaired ? "Pair again" : "Pair with your iPhone") {
                Text("On your iPhone, open Nutrition > Settings > Mac > Pair a Mac, then type the 6-digit code here.")
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("123 456", text: $code)
                        .font(.title2.monospacedDigit())
                        .frame(width: 160)
                        .onSubmit(pair)
                    Button("Pair", action: pair).disabled(code.filter(\.isNumber).count != 6)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("iPhone Sync")
    }

    private func pair() {
        sync.pair(code: code)
        code = ""
    }
}
