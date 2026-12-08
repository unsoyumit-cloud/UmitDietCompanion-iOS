import Foundation
import Observation

struct DailyReview: Codable {
    struct Item: Codable, Identifiable, Equatable {
        let id: String
        let title: String
        let message: String
        let symbol: String
        let needsAttention: Bool
    }
    let day: Date
    let preparedAt: Date
    let items: [Item]
    var attentionCount: Int { items.filter(\.needsAttention).count }
}

@MainActor @Observable
final class DailyReviewService {
    static let shared = DailyReviewService()
    static let enabledKey = "dailyReview.enabled"
    static let notificationKey = "dailyReview.notification"
    static let hourKey = "dailyReview.notificationHour"
    static let readKey = "dailyReview.readDay"
    private static let cacheKey = "dailyReview.cache"
    private(set) var report: DailyReview?

    func refresh(now: Date = Date()) {
        guard UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true,
              AccountService.shared.canUseLocalData,
              !UserDefaults.standard.bool(forKey: LocalDataReset.pendingKey) else {
            report = nil
            return
        }
        let calendar = Calendar.current
        let day = DailyReviewSchedule.reportDay(now: now)
        let end = calendar.date(byAdding: .day, value: 1, to: day)!
        let repository = L2Repository()
        let rows = repository.load(from: day, to: end).filter {
            calendar.isDate($0.periodStart, inSameDayAs: day) && $0.value.isFinite && $0.value >= 0 && $0.value < 1_000_000_000
        }
        func metric(_ key: String) -> L2MetricRecord? {
            let valid = rows.filter { $0.metricKey == key && $0.calculationVersion == L2DailyMetricsEngine.version }
            let garmin = valid.filter { $0.source.lowercased().contains("garmin") }
            let apple = valid.filter { $0.source.hasPrefix("AppleHealth:") }
            let selected: [L2MetricRecord]
            switch PreferredHealthDevice.current {
            case .garminWatch: selected = garmin
            case .appleWatch: selected = apple.filter { ($0.metadataJSON ?? $0.source).lowercased().contains("watch") }
            case .automatic: selected = garmin.isEmpty ? apple : garmin
            }
            // Never sum competing providers or silently choose between Apple sources.
            guard Set(selected.map(\.source)).count == 1 else { return nil }
            return selected.max { $0.calculatedAt < $1.calculatedAt }
        }
        let profile = HealthStore.shared.profile
        var items: [DailyReview.Item] = []
        func add(_ id: String, _ title: String, _ message: String, _ symbol: String, _ attention: Bool) {
            items.append(.init(id: id, title: title, message: message, symbol: symbol, needsAttention: attention))
        }
        let waterLiters = rows.filter {
            $0.metricKey == "liquids.water" && $0.source == "LocalWater" &&
            $0.calculationVersion == "daily-intake-v1" && $0.unit == "L" && $0.value < 1000
        }.max(by: { $0.calculatedAt < $1.calculatedAt })?.value ?? PersistenceService.loadWater(for: day)
        let water = Int(max(0, min(999999, waterLiters.isFinite ? waterLiters * 1000 : 0)))
        if water == 0 {
            add("water", "Water records missing", "No water is recorded for this day. Missing records do not prove that you drank no water.", "drop", true)
        } else {
            add("water", "Recorded water", String(format: "%d ml recorded against your current %d ml goal. Did you record everything you drank?", water, profile.waterGoal), "drop", profile.waterGoal > 0 && Double(water) < Double(profile.waterGoal) * 0.3)
        }
        if let steps = metric("activity.steps") {
            add("steps", "Recorded steps", String(format: "%d steps recorded. If you feel well today, consider a short comfortable walk; there is no need to make up yesterday's steps.", Int(steps.value)), "figure.walk", profile.stepGoal > 0 && steps.value < Double(profile.stepGoal) * 0.5)
        } else {
            add("steps", "Activity data unavailable", "Sync your watch before treating missing activity records as inactivity.", "figure.walk", false)
        }
        let meals = PersistenceService.loadMeals(for: day)
        let nutrition = meals.compactMap { PersistenceService.loadMealAnalysis(for: $0.id)?.nutrition }
        let calories = nutrition.compactMap(\.calories).filter { $0.isFinite && $0 >= 0 }
        if meals.isEmpty || calories.count < meals.count {
            add("energy", "Complete missing nutrition", "Missing meal data can exaggerate a calorie deficit. Complete the food records before drawing a conclusion from this number.", "fork.knife", true)
        } else if let active = metric("energy.active"), let resting = metric("energy.resting"), active.source == resting.source {
            let intake = calories.reduce(0, +)
            let gap = active.value + resting.value - intake
            add("energy", "Recorded energy balance", String(format: "Recorded expenditure: %d kcal. Meal intake: %d kcal. Difference: %d kcal. Check meals, portions and separately logged drinks before interpreting this estimate.", Int(active.value + resting.value), Int(intake), Int(gap)), "flame", profile.dailyEnergyDeficitGoal > 0 && gap > Double(profile.dailyEnergyDeficitGoal) * 1.5)
        } else {
            add("energy", "Energy expenditure unavailable", "Sync active and resting energy before comparing intake with expenditure.", "flame", false)
        }
        if PreferredHealthDevice.current != .appleWatch,
           let battery = rows.filter({ $0.metricKey == "recovery.body_battery" && $0.source == "GarminBodyBattery" && $0.calculationVersion == "body-battery-v1" && $0.value <= 100 }).max(by: { $0.calculatedAt < $1.calculatedAt }) {
            add("battery", "Recovery", String(format: "Last saved Body Battery for this day: %d/100. This is not today's live reading; consider how you feel today too.", Int(battery.value)), "battery.25percent", battery.value <= 20)
        }
        if let heart = metric("heart.rate.resting"), heart.value > 0 {
            let historyStart = calendar.date(byAdding: .day, value: -7, to: day)!
            let history = repository.load(from: historyStart, to: day).filter { $0.metricKey == heart.metricKey && $0.calculationVersion == heart.calculationVersion && $0.source == heart.source }
            let reference = CoachReferenceHistory.mean(samples: history.map { .init(date: $0.periodStart, value: $0.value, source: $0.source) }, before: day, source: heart.source)
            let unusual = reference.value.map { heart.value > $0 * 1.15 || heart.value < $0 * 0.85 } ?? false
            add("heart", "Resting heart rate", String(format: "Recorded resting heart rate: %d bpm. Compare with your usual trend; a single reading does not establish your health status.", Int(heart.value)), "heart", unusual)
        }
        if let sleep = repository.loadSleepSummary(for: day, sourcePreference: PreferredHealthDevice.current == .appleWatch ? .appleHealthFirst : .garminFirst), sleep.hasData,
           PreferredHealthDevice.current == .automatic || (PreferredHealthDevice.current == .garminWatch ? sleep.source.lowercased().contains("garmin") : !sleep.source.lowercased().contains("garmin")) {
            let hours = sleep.totalSleepSeconds / 3600
            add("sleep", "Sleep", String(format: "Recorded sleep: %.1f h. This belongs to the selected wake day; duration alone does not establish sleep quality.", hours), "moon", profile.sleepGoal > 0 && hours < profile.sleepGoal * 0.6)
        }
        let review = DailyReview(day: day, preparedAt: now, items: items.sorted { $0.needsAttention && !$1.needsAttention })
        // Do not publish or rewrite preferences when only the preparation time changed.
        // AppStorage reacts to preference writes; needless writes amplify view refreshes.
        guard report?.day != review.day || report?.items != review.items else { return }
        report = review
        // Local only. Recomputed from persisted records after sync; never sent to a server.
        if let data = try? JSONEncoder().encode(review) { UserDefaults.standard.set(data, forKey: Self.cacheKey) }
    }
}
