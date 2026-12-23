import SwiftUI
import UserNotifications
import NutritionCore
import NutritionModels
import HealthDesign

/// Catches taps on photo notifications, including the tap that launches the app.
final class PhotoAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Photo results show as a banner with the app open; other notifications stay quiet then, as before.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(notification.request.content.userInfo[PhotoQueue.jobKey] == nil ? [] : [.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        if let raw = response.notification.request.content.userInfo[PhotoQueue.jobKey] as? String, let id = UUID(uuidString: raw) {
            Task { @MainActor in PhotoQueue.shared.open(id) }
        }
        completionHandler()
    }
}

/// The photos that are being read or waiting to be checked, as a list section. Empty when there are none.
struct PhotoInboxSection: View {
    private var queue: PhotoQueue { .shared }

    var body: some View {
        if !queue.jobs.isEmpty {
            Section("Photos") {
                ForEach(queue.jobs) { job in
                    Button {
                        if job.state == .ready || job.state == .failed { queue.open(job.id) }
                    } label: { row(job) }
                        .tint(.primary)
                        .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { queue.remove(job.id) } }
                }
            }
        }
    }

    private func row(_ job: PhotoJob) -> some View {
        HStack(spacing: 12) {
            Group {
                switch job.state {
                case .queued, .working, .waiting: ProgressView()
                case .ready: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(job.mealValue.name) photo" + (Calendar.current.isDateInToday(job.day) ? "" : " · \(job.day.formatted(.dateTime.month().day()))"))
                Text(subtitle(job)).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func subtitle(_ job: PhotoJob) -> String {
        switch job.state {
        case .queued, .working: "Reading…"
        case .waiting: "Finishing now"
        case .ready: "\(job.summary ?? "Read") · tap to check"
        case .failed: job.failureTitle ?? "Couldn't be read"
        }
    }
}

extension View {
    /// Finishes queued photos whenever the app is in front, and shows a finished one when it's asked for.
    func photoInbox(_ router: AppRouter) -> some View { modifier(PhotoInbox(router: router)) }
}

private struct PhotoInbox: ViewModifier {
    let router: AppRouter
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviewing: Target?
    @State private var reviewed: UUID?
    @State private var baseline = 0

    private struct Target: Identifiable { let id: UUID }

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase) { if scenePhase == .active { PhotoQueue.shared.resume(context) } }
            .onChange(of: PhotoQueue.shared.openRequest, initial: true) { _, id in
                guard let id else { return }
                PhotoQueue.shared.openRequest = nil
                Task {
                    // one sheet at a time: close Add Food before showing the photo
                    if router.showAddFood { router.showAddFood = false; try? await Task.sleep(for: .milliseconds(600)) }
                    baseline = router.addedCount
                    reviewed = id
                    reviewing = Target(id: id)
                }
            }
            .sheet(item: $reviewing, onDismiss: closed) { target in
                PhotoReviewView(id: target.id).environment(router).healthAccent(.nutrition).tallSheet()
            }
    }

    /// Anything added from the sheet means the photo has been dealt with.
    private func closed() {
        if let reviewed, router.addedCount > baseline { PhotoQueue.shared.remove(reviewed) }
        router.addedCount = 0
        reviewed = nil
    }
}

/// A finished photo: the same editable review as Describe, or what went wrong.
struct PhotoReviewView: View {
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    private var queue: PhotoQueue { .shared }

    var body: some View {
        if let job = queue.job(id), job.state == .ready, let rows = queue.rows[id] {
            DescribeView(meal: job.mealValue, day: job.day, preloaded: rows, note: job.note)
        } else {
            NavigationStack {
                Group {
                    if let job = queue.job(id), job.state == .failed {
                        ContentUnavailableView {
                            Label(job.failureTitle ?? "Couldn't read that photo", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(job.failureDetail ?? "")
                        } actions: {
                            Button("Try Again") { queue.retry(id) }.buttonStyle(.borderedProminent).tint(.actionGreen)
                            Button("Delete", role: .destructive) { queue.remove(id); dismiss() }
                        }
                    } else {
                        ProgressView("Reading photo…").task(id: queue.job(id)?.state) { await queue.loadRows(id, context) }
                    }
                }
                .navigationTitle("Photo").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) } }
            }
        }
    }
}
