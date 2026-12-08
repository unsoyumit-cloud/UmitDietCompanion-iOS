import Foundation

struct L2SleepScoreSummary {
    let score: Int
    let hrvNights: Int
    let heartRateNights: Int
    let hasHRV: Bool
    let hasHeartRate: Bool

    var isPreliminary: Bool {
        hrvNights < 7 || heartRateNights < 7 || !hasHRV || !hasHeartRate
    }

    var referenceMessage: String {
        if hrvNights < 7 || heartRateNights < 7 {
            return "Building your personal baseline. HRV \(hrvNights)/7 nights; nighttime heart rate \(heartRateNights)/7 nights. Each component joins the score after 7 prior valid nights. Your score is preliminary while data is collected."
        }
        return "HRV or nighttime heart rate is unavailable for this night. Your preliminary sleep score uses the available components."
    }
}

struct L2SleepScoreEngine {
    private let repository = L2Repository()

    func resolve(for date: Date) -> L2SleepScoreSummary {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let start = calendar.date(byAdding: .day, value: -28, to: day) ?? day
        let end = calendar.date(byAdding: .day, value: 1, to: day) ?? date
        let rows = repository.load(from: start.addingTimeInterval(-86400), to: end)
        let sleep = repository.loadSleepSummary(for: date)

        func metric(_ key: String) -> (current: Double?, baseline: Double?, count: Int) {
            let currentRows = rows.filter {
                $0.metricKey == key &&
                $0.calculationVersion == L2NightMetricsEngine.calculationVersion &&
                $0.value.isFinite && $0.value > 0 &&
                calendar.isDate($0.periodEnd.addingTimeInterval(-0.001), inSameDayAs: day)
            }
            // Preserve the existing night read model's Apple-first source choice.
            let current = currentRows.sorted {
                let appleA = $0.source.hasPrefix("AppleHealth:")
                let appleB = $1.source.hasPrefix("AppleHealth:")
                if appleA != appleB { return appleA }
                if $0.periodEnd != $1.periodEnd { return $0.periodEnd > $1.periodEnd }
                return $0.calculatedAt > $1.calculatedAt
            }.first
            let source = current?.source ?? sleep?.source
            let history = rows.filter {
                $0.metricKey == key && $0.source == source &&
                $0.calculationVersion == L2NightMetricsEngine.calculationVersion &&
                $0.value.isFinite && $0.value > 0 &&
                $0.periodEnd > start && $0.periodEnd <= day
            }
            let byDay = Dictionary(grouping: history) {
                calendar.startOfDay(for: $0.periodEnd.addingTimeInterval(-0.001))
            }
            let values = byDay.keys.sorted(by: >).prefix(7).compactMap { day in
                byDay[day]?.max {
                    if $0.periodEnd != $1.periodEnd { return $0.periodEnd < $1.periodEnd }
                    return $0.calculatedAt < $1.calculatedAt
                }?.value
            }.sorted()
            guard values.count == 7 else { return (current?.value, nil, values.count) }
            return (current?.value, values[3], 7)
        }

        let hrv = metric("night.hrv.average")
        let heart = metric("night.heartRate.average")
        let score = HealthScoreCalculator.sleepScore(
            sleepHours: (sleep?.totalSleepSeconds ?? 0) / 3600,
            primeSleepHours: sleep?.primeSleepSeconds.map { $0 / 3600 },
            remMinutes: sleep?.remSleepSeconds.map { $0 / 60 },
            hrv: hrv.current, hrvBaseline: hrv.baseline,
            heartRate: heart.current, heartRateBaseline: heart.baseline
        )
        let values = repository.materializeDailyValues(
            for: date, source: "DailySleepScore", version: "sleep-score-v2"
        ) { _, _ in
            ([
                ("score.sleep", Double(score), "points"),
                ("score.sleep.hrv_reference_nights", Double(hrv.count), "count"),
                ("score.sleep.heart_reference_nights", Double(heart.count), "count")
            ], [])
        }
        return L2SleepScoreSummary(
            score: Int(values["score.sleep"] ?? Double(score)),
            hrvNights: hrv.count, heartRateNights: heart.count,
            hasHRV: hrv.current != nil, hasHeartRate: heart.current != nil
        )
    }
}
