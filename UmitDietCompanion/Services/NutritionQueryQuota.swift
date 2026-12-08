import Foundation
import Observation

@MainActor
@Observable
final class NutritionQueryQuota {
    static let shared = NutritionQueryQuota()
    static let dailyLimit = 10
    private static let storageKey = "nutritionAIQueryQuota.v1"

    private let defaults: UserDefaults
    private var savedDay: String
    private var used: Int

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.dictionary(forKey: Self.storageKey) ?? [:]
        savedDay = stored["day"] as? String ?? ""
        used = max(0, stored["used"] as? Int ?? 0)
    }

    private func dayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar.current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    func usedToday(at date: Date = Date()) -> Int {
        savedDay == dayKey(for: date) ? used : 0
    }

    /// Reserve immediately before transmission. A failed response can still
    /// have incurred inference cost, so sent requests are never refunded.
    func consume(at date: Date = Date()) throws {
        try Task.checkCancellation()
        let day = dayKey(for: date)
        let count = usedToday(at: date)
        guard count < Self.dailyLimit else { throw NutritionQueryLimitError() }
        savedDay = day
        used = count + 1
        defaults.set(["day": savedDay, "used": used], forKey: Self.storageKey)
    }
}

struct NutritionQueryLimitError: LocalizedError {
    var errorDescription: String? {
        "You've used today's 10 Nutrition AI queries. Try again after midnight in your local time zone. You can continue editing your saved meals."
    }
}
