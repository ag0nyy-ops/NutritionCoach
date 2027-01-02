import Foundation

/// A photo waiting to become food log entries. It is saved to disk with its picture, so leaving the screen, leaving the app
/// or being shut down by iOS doesn't lose it.
public struct PhotoJob: Codable, Identifiable, Sendable, Equatable {
    public enum State: String, Codable, Sendable {
        case queued, working
        /// iOS stopped the work while the app was in the background: it finishes the next time the app is open.
        case waiting
        /// Read and waiting to be checked. Nothing is logged until the person says so.
        case ready
        case failed
    }

    public var id: UUID
    public var created: Date
    /// The meal's raw value and the log day chosen when the photo was taken.
    public var meal: String
    public var day: Date
    public var state: State
    /// Runs started and not finished cleanly: a photo that keeps taking the app down is given up on.
    public var attempts: Int
    public var items: [AIPhotoItem]
    public var textLines: [String]
    public var note: String?
    public var summary: String?
    public var failureTitle: String?
    public var failureDetail: String?

    public init(id: UUID = UUID(), created: Date = .now, meal: String, day: Date, state: State = .queued) {
        self.id = id; self.created = created; self.meal = meal; self.day = day; self.state = state
        attempts = 0; items = []; textLines = []
    }
}

public enum PhotoQueueRules {
    public static let maxAttempts = 3
    public static let keepFor: TimeInterval = 7 * 24 * 3600

    /// What a fresh launch does with the saved queue: a job caught mid-run goes back in line, one that has been caught that way
    /// too often fails, and anything older than a week is dropped.
    public static func recovered(_ jobs: [PhotoJob], now: Date = .now) -> [PhotoJob] {
        jobs.filter { now.timeIntervalSince($0.created) < keepFor }.map { job in
            guard job.state == .working else { return job }
            var j = job
            if j.attempts >= maxAttempts {
                j.state = .failed
                j.failureTitle = "That photo couldn't be read"
                j.failureDetail = "The app closed every time it tried. Log this one another way."
            } else {
                j.state = .queued
            }
            return j
        }
    }

    /// The oldest job that can run now. Waiting jobs only run with the app open, so they can't spin in the background.
    public static func next(in jobs: [PhotoJob], inForeground: Bool) -> PhotoJob? {
        jobs.filter { $0.state == .queued || ($0.state == .waiting && inForeground) }.min { $0.created < $1.created }
    }

    public static func summary(foods: Int, kcal: Double, unmatched: Int) -> String {
        var text = "\(foods) \(foods == 1 ? "food" : "foods")"
        if kcal >= 1 { text += ", about \(Int(kcal.rounded())) kcal" }
        if unmatched > 0 { text += ", \(unmatched) to pick by hand" }
        return text
    }
}
