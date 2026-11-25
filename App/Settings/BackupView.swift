import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import NutritionCore
import NutritionModels

/// Settings › Backup & Export. Your log is stored only on this iPhone (iCloud sync is off), so a saved backup is the only copy that
/// survives deleting the app. The JSON holds everything and can be imported again; the CSV is the food log for a spreadsheet.
struct BackupView: View {
    @Environment(\.modelContext) private var context
    @State private var files: BackupFiles?
    @State private var exportError = ""
    @State private var busy = false
    @State private var showImporter = false
    @State private var pending: NutritionBackup?
    @State private var importNote = ""

    var body: some View {
        Form {
            Section {
                Button { makeFiles() } label: { Label(files == nil ? "Make Backup" : "Make Backup Again", systemImage: "externaldrive.badge.plus") }
                    .disabled(busy)
                if let files {
                    ShareLink(item: files.json) { Label("Share Backup (JSON)", systemImage: "square.and.arrow.up") }
                    ShareLink(item: files.csv) { Label("Share Food Log (CSV)", systemImage: "tablecells") }
                    Text(files.summary).font(.footnote).foregroundStyle(.secondary)
                }
                if !exportError.isEmpty { Text(exportError).font(.footnote).foregroundStyle(.red) }
            } header: { Text("Export") } footer: {
                Text("Your log is stored only on this iPhone. Save the backup to Files or iCloud Drive so deleting the app doesn't lose it. The JSON backup holds everything and can be imported again. The CSV is your food log, one row per entry, for Numbers or Excel.")
            }
            Section {
                Button { showImporter = true } label: { Label("Import Backup", systemImage: "square.and.arrow.down") }.disabled(busy)
                if !importNote.isEmpty { Text(importNote).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Import") } footer: {
                Text("Adds what isn't on this iPhone yet from a JSON backup. Nothing already here is changed or deleted, so importing the same backup twice adds nothing.")
            }
        }
        .navigationTitle("Backup & Export")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { read($0) }
        .confirmationDialog("Import this backup?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { b in
            Button("Import") { merge(b) }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: { b in
            Text("\(Self.count(b.logEntries.count, "food entry", "food entries")) and \(Self.count(b.weights.count, "weigh-in", "weigh-ins")), saved \(b.exportedAt.formatted(date: .abbreviated, time: .shortened)). Anything already on this iPhone is skipped.")
        }
    }

    private func makeFiles() {
        busy = true; defer { busy = false }
        do { files = try BackupFiles.write(context: context); exportError = "" }
        catch { exportError = "Couldn't make the backup. \(error.localizedDescription)" }
    }

    private func read(_ result: Result<URL, any Error>) {
        importNote = ""
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            pending = try NutritionBackup.decode(Data(contentsOf: url))
        } catch { importNote = error.localizedDescription }
    }

    private func merge(_ b: NutritionBackup) {
        pending = nil
        busy = true; defer { busy = false }
        do {
            let r = try b.merge(into: context)
            importNote = r.added == 0 && r.settings == 0 ? "Nothing new: everything in this backup is already here." : "Added \(Self.summary(r))."
            WidgetSnapshotWriter.write(context: context)
            Task { await AppRefresh.weightsChanged(context) }
        } catch { importNote = "Import failed, nothing was added. \(error.localizedDescription)" }
    }

    private static func summary(_ r: BackupMergeResult) -> String {
        var parts: [String] = []
        if r.logEntries > 0 { parts.append(count(r.logEntries, "food entry", "food entries")) }
        if r.weights > 0 { parts.append(count(r.weights, "weigh-in", "weigh-ins")) }
        if r.foods > 0 { parts.append(count(r.foods, "food", "foods")) }
        if r.other > 0 { parts.append(count(r.other, "other record", "other records")) }
        if r.settings > 0 { parts.append(count(r.settings, "setting", "settings")) }
        if r.skipped > 0 { parts.append("skipped \(r.skipped.formatted()) already here") }
        return parts.formatted(.list(type: .and))
    }

    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n.formatted()) \(n == 1 ? one : many)" }
}

/// The newest backup pair, written to the temporary directory for the share sheet. Each new backup replaces the last one there.
struct BackupFiles: Equatable {
    let json: URL
    let csv: URL
    let summary: String

    @MainActor static func write(context: ModelContext) throws -> BackupFiles {
        let b = try NutritionBackup.make(from: context, appVersion: appVersion)
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: "Backup", directoryHint: .isDirectory)
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let stamp = b.exportedAt.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let json = dir.appending(path: "Nutrition-backup-\(stamp).json")
        let csv = dir.appending(path: "Nutrition-food-log-\(stamp).csv")
        try b.jsonData().write(to: json, options: .atomic)
        let names = Dictionary(uniqueKeysWithValues: Meal.allCases.map { ($0, MealNames.name($0)) })
        try Data(BackupCSV.foodLog(b) { names[$0] ?? $0.rawValue }.utf8).write(to: csv, options: .atomic)

        let summary = "\(BackupView.count(b.logEntries.count, "food entry", "food entries")), \(BackupView.count(b.weights.count, "weigh-in", "weigh-ins")) and \(BackupView.count(b.foods.count, "saved food", "saved foods"))."
        return BackupFiles(json: json, csv: csv, summary: summary)
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "", build = info?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? v : "\(v) (\(build))"
    }
}
