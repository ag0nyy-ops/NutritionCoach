import Foundation
import SwiftData
import UserNotifications
import WidgetKit
import NutritionModels

/// Optional daily "weigh in" reminder. Schedules the next 14 days as one-shot notifications so today's
/// can be skipped once you've already weighed in. Re-scheduled on every launch/foreground and after each weigh-in.
/// if the app isn't opened for 14 days the reminders stop; switch to a repeating trigger if that bites.
@MainActor enum Reminders {
    private static let prefix = "weighin-"
    static let days = 14

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func refresh(context: ModelContext) async {
        let d = SharedStore.defaults
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<days).map { "\(prefix)\($0)" })
        guard d.bool(forKey: SettingsKey.reminderOn) else { return }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }

        let minutes = d.object(forKey: SettingsKey.reminderMinutes) as? Int ?? 450   // 7:30
        let cal = Calendar.current, now = Date(), today = cal.startOfDay(for: now)
        let weighedToday = ((try? context.fetchCount(FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.date >= today }))) ?? 0) > 0

        let content = UNMutableNotificationContent()
        content.title = "Time to weigh in"
        content.body = "A morning weigh-in keeps your trend accurate."
        content.sound = .default
        for i in 0..<days {
            guard let day = cal.date(byAdding: .day, value: i, to: today),
                  let fire = cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                  fire > now, !(i == 0 && weighedToday) else { continue }
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let req = UNNotificationRequest(identifier: "\(prefix)\(i)", content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            try? await center.add(req)
        }
    }
}

/// Everything that should happen after weigh-ins or trend settings change.
@MainActor enum AppRefresh {
    static func weightsChanged(_ context: ModelContext) async {
        WidgetCenter.shared.reloadAllTimelines()
        await Reminders.refresh(context: context)
    }
}
