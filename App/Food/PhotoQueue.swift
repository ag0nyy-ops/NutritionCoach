import SwiftUI
import SwiftData
import UserNotifications
import NutritionCore
import NutritionModels

/// Reads meal photos away from the screen that took them. A photo is saved, put in line, read and matched; then a notification
/// says it's ready to check. Leaving the screen doesn't stop it. Leaving the app gives it the short extra time iOS allows, and
/// anything iOS cuts off finishes the next time the app is open. Nothing is ever logged without a tap.
@MainActor @Observable final class PhotoQueue {
    static let shared = PhotoQueue()
    /// Key in a notification's `userInfo` naming the job it is about.
    nonisolated static let jobKey = "photoJob"

    private(set) var jobs: [PhotoJob] = []
    /// The stage a running job is on, for its progress screen.
    private(set) var steps: [UUID: PhotoStep] = [:]
    /// Matched rows of finished jobs. Not saved: they are rebuilt from the saved foods after a relaunch.
    private(set) var rows: [UUID: [DescribedRow]] = [:]
    /// Set by a tapped notification or inbox row; the root view turns it into the review sheet.
    var openRequest: UUID?
    /// The job whose photo screen is showing: no notification for it while the app is open.
    @ObservationIgnored var watching: UUID?

    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var running: UUID?
    @ObservationIgnored private var analysisJob: TimedJob<PhotoAnalysisResult>?
    @ObservationIgnored private var matchJob: TimedJob<SendBox<[DescribedRow]>>?
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var outOfTime = false

    private init() {
        let saved = (try? Data(contentsOf: Self.listURL)).flatMap { try? JSONDecoder().decode([PhotoJob].self, from: $0) } ?? []
        jobs = PhotoQueueRules.recovered(saved)
        // pictures whose job is gone
        let keep = Set(jobs.map { "\($0.id.uuidString).jpg" })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path(percentEncoded: false))) ?? [] where name.hasSuffix(".jpg") && !keep.contains(name) {
            try? FileManager.default.removeItem(at: Self.folder.appending(path: name))
        }
        if jobs != saved { save() }
    }

    func job(_ id: UUID) -> PhotoJob? { jobs.first { $0.id == id } }

    // MARK: the line

    /// Saves the photo and puts it in line. Nil when the picture can't be read.
    func add(_ image: UIImage, meal: Meal, day: Date) async -> UUID? {
        let box = SendBox(value: image)
        let data = await Task.detached(priority: .userInitiated) {
            PhotoPrep.downscaled(box.value).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.85) }
        }.value
        guard let data else { return nil }
        let job = PhotoJob(meal: meal.rawValue, day: day)
        do { try data.write(to: Self.imageURL(job.id), options: .atomic) } catch { return nil }
        jobs.append(job)
        save()
        askToNotify()
        pump()
        return job.id
    }

    /// Called when the app comes to the front: finishes whatever iOS cut off.
    func resume(_ context: ModelContext) {
        self.context = context
        outOfTime = false
        if worker != nil { beginBackgroundTime() }          // a worker that outlived an expired background task needs a new one
        pump()
    }

    func open(_ id: UUID) { openRequest = id }

    func retry(_ id: UUID) {
        update(id) { $0.state = .queued; $0.attempts = 0; $0.failureTitle = nil; $0.failureDetail = nil }
        rows[id] = nil
        pump()
    }

    func remove(_ id: UUID) {
        if running == id { analysisJob?.cancel(); matchJob?.cancel() }
        jobs.removeAll { $0.id == id }
        rows[id] = nil
        steps[id] = nil
        try? FileManager.default.removeItem(at: Self.imageURL(id))
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [Self.notificationID(id)])
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID(id)])
        save()
    }

    /// Rebuilds the rows of a finished job after a relaunch.
    func loadRows(_ id: UUID, _ context: ModelContext) async {
        self.context = context                       // a notification tap can land here before the app reports itself active
        guard rows[id] == nil, let job = job(id), job.state == .ready else { return }
        let matching = TimedJob<SendBox<[DescribedRow]>>()
        guard case .value(let box) = await match(job.items, lines: job.textLines, in: matching), !box.value.isEmpty else {
            update(id) {
                $0.state = .failed
                $0.failureTitle = "The food databases didn't answer"
                $0.failureDetail = "Check your connection and try again."
            }
            return
        }
        rows[id] = box.value
    }

    private var inForeground: Bool { UIApplication.shared.applicationState != .background }

    private func pump() {
        guard worker == nil, context != nil, PhotoQueueRules.next(in: jobs, inForeground: inForeground) != nil else { return }
        outOfTime = false
        beginBackgroundTime()
        worker = Task {
            while !outOfTime, let job = PhotoQueueRules.next(in: jobs, inForeground: inForeground) { await run(job.id) }
            worker = nil
            endBackgroundTime()
        }
    }

    private func run(_ id: UUID) async {
        running = id
        defer { running = nil; steps[id] = nil; analysisJob = nil; matchJob = nil }
        update(id) { $0.state = .working; $0.attempts += 1 }
        steps[id] = .reading
        PhotoLog.begin()
        guard let data = try? Data(contentsOf: Self.imageURL(id)), let image = UIImage(data: data)?.cgImage else {
            fail(id, "That photo couldn't be read", "Try another one, or log it another way."); return
        }

        steps[id] = .finding
        PhotoLog.line("step: finding foods (limit \(Int(PhotoMealView.analysisLimit)) s, state \(PhotoAnalysis.modelState))")
        var cloudSetting = SharedStore.defaults.bool(forKey: SettingsKey.photoCloud)
        #if DEBUG
        if DebugLaunch.flag("photoCloudOn") { cloudSetting = true }          // `-photoCloudOn YES`: the setting forced on, to prove it can't crash without the entitlement
        #endif
        let allowCloud = cloudSetting && PhotoAnalysis.cloudEntitled
        let analysis = TimedJob<PhotoAnalysisResult>(); analysisJob = analysis
        let result: PhotoAnalysisResult
        switch await analysis.run(seconds: PhotoMealView.analysisLimit, { await PhotoAnalysis.analyze(image, orientation: .up, allowCloud: allowCloud) }) {
        case .value(let r): result = r
        case .timedOut:
            PhotoLog.line("TIMEOUT while finding foods (last stage: \(PhotoLog.lastStage))")
            fail(id, "That took too long", "Reading the photo didn't finish in \(Int(PhotoMealView.analysisLimit)) seconds, so it was stopped. Nothing was logged."); return
        case .cancelled: return
        }
        guard job(id)?.state == .working else { return }          // removed or parked while the model was busy
        // the model refused in the background: don't settle for the barcode-only fallback, finish with the app open
        if result.modelFailed && !inForeground { hold(id); return }
        PhotoLog.line("analysis done via \(result.engine.rawValue), \(result.items.count) items")

        steps[id] = .matching
        let matching = TimedJob<SendBox<[DescribedRow]>>(); matchJob = matching
        let found: [DescribedRow]
        switch await match(result.items, lines: result.ocrLines, in: matching) {
        case .value(let box): found = box.value
        case .timedOut:
            PhotoLog.line("TIMEOUT while matching the database (last stage: \(PhotoLog.lastStage))")
            fail(id, "The food databases didn't answer", "The photo was read, but matching it took too long. Check your connection, or describe it instead."); return
        case .cancelled: return
        }
        guard job(id)?.state == .working else { return }
        PhotoLog.line("finished with \(found.count) rows")
        guard !found.isEmpty else {
            fail(id, "Nothing recognisable in that photo", result.note ?? "Try a closer shot, or use Barcode, Label or Describe."); return
        }
        rows[id] = found
        let counted = found.filter { $0.include && $0.hasNumbers }
        let summary = PhotoQueueRules.summary(foods: found.count, kcal: counted.reduce(0) { $0 + $1.nutrition.kcal },
                                              unmatched: found.filter { !$0.hasNumbers }.count)
        update(id) {
            $0.state = .ready
            $0.items = result.items
            $0.textLines = result.ocrLines
            $0.note = ["Read by \(result.engine.rawValue).", result.note].compactMap { $0 }.joined(separator: " ")
            $0.summary = summary
        }
        notify(id, title: "Your photo is ready to check", body: "\(summary). Tap to check it and add it.")
    }

    /// Database matching for what was seen, within the screen's time limit. Numbers come only from the database.
    private func match(_ items: [AIPhotoItem], lines: [String], in job: TimedJob<SendBox<[DescribedRow]>>) async -> TimedJob<SendBox<[DescribedRow]>>.Outcome {
        let library = (try? context?.fetch(FetchDescriptor<FoodItem>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let matcher = MealMatcher(library: library)
        return await job.runOnMain(seconds: PhotoMealView.matchLimit) {
            var out: [DescribedRow] = []
            for item in items { out.append(await matcher.row(for: item)); PhotoLog.line("matched \(item.name)") }
            // Vision fallback with printed text but no barcode: treat readable lines as a description.
            if out.isEmpty, !lines.isEmpty {
                let parsed = await DescribeParsing.parse(lines.prefix(12).joined(separator: ", "))
                for item in parsed.items { out.append(await matcher.row(for: item)) }
            }
            return SendBox(value: out)
        }
    }

    // MARK: background time

    private func beginBackgroundTime() {
        guard background == .invalid else { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "photo-log") { [weak self] in
            MainActor.assumeIsolated { self?.runOutOfTime() }
        }
    }

    private func endBackgroundTime() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    /// iOS is about to suspend the app: park the running job for next time.
    private func runOutOfTime() {
        outOfTime = true
        if let id = running, !inForeground {
            hold(id)
            analysisJob?.cancel(); matchJob?.cancel()
        }
        endBackgroundTime()
    }

    private func hold(_ id: UUID) {
        update(id) { $0.state = .waiting; $0.attempts = max(0, $0.attempts - 1) }
        notify(id, title: "Open Nutrition to finish your photo", body: "iOS paused it in the background.")
    }

    // MARK: notifications

    private func askToNotify() {
        #if DEBUG
        if DebugLaunch.flag("photoDemo") { return }                     // a permission alert would sit on top of the UI tests
        #endif
        Task { _ = await Reminders.requestPermission() }
    }

    private nonisolated static func notificationID(_ id: UUID) -> String { "photo-\(id.uuidString)" }

    private func notify(_ id: UUID, title: String, body: String) {
        guard !(watching == id && UIApplication.shared.applicationState == .active) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = [Self.jobKey: id.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.notificationID(id), content: content, trigger: nil), withCompletionHandler: nil)
    }

    // MARK: storage

    private func fail(_ id: UUID, _ title: String, _ detail: String) {
        update(id) { $0.state = .failed; $0.failureTitle = title; $0.failureDetail = detail }
        notify(id, title: title, body: detail)
    }

    private func update(_ id: UUID, _ change: (inout PhotoJob) -> Void) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[i])
        save()
    }

    private func save() {
        try? JSONEncoder().encode(jobs).write(to: Self.listURL, options: .atomic)
    }

    private nonisolated static var folder: URL {
        let url = URL.applicationSupportDirectory.appending(path: "PhotoQueue", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private nonisolated static var listURL: URL { folder.appending(path: "jobs.json") }
    private nonisolated static func imageURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).jpg") }
}

extension PhotoJob {
    var mealValue: Meal { Meal(rawValue: meal) ?? .snacks }
}
