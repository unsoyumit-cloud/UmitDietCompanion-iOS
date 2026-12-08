import Foundation

enum DailyReviewSchedule {
    static func reportDay(now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        // Before 04:00 retain the previous report rather than showing a partial day.
        return calendar.date(byAdding: .day, value: calendar.component(.hour, from: now) < 4 ? -2 : -1, to: today)!
    }
}

