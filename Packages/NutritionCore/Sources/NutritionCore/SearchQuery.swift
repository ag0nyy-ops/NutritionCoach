import Foundation

/// Helpers for the global search: recognising dates in a query ("nov 5", "11/5", "yesterday") and keyword matching.
public enum SearchQuery {
    /// A date mentioned in the query, resolved to the start of that day. Future dates roll back a year ("nov 5" in January is last November).
    public static func date(in query: String, now: Date = .now, calendar: Calendar = .current) -> Date? {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 3, q.rangeOfCharacter(from: .decimalDigits) != nil || q.lowercased().contains(where: \.isLetter),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let range = NSRange(q.startIndex..., in: q)
        guard let m = detector.firstMatch(in: q, options: [], range: range), m.range == range, var d = m.date else { return nil }
        if d > now.addingTimeInterval(86_400) {
            // a year-less date lands in the future: it meant the most recent one
            d = calendar.date(byAdding: .year, value: -1, to: d) ?? d
        }
        return calendar.startOfDay(for: d)
    }

    /// True when every word of `query` starts a word in `text` (so "gol wei" finds "Goal weight").
    public static func matches(_ query: String, in text: String) -> Bool {
        let q = FoodText.words(query)
        guard !q.isEmpty else { return false }
        let words = FoodText.words(text)
        return q.allSatisfy { t in words.contains { $0.hasPrefix(t) } }
    }
}
