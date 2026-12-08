import Foundation

struct L2HealthScores: Equatable {
    let water: Int
    let activity: Int
    let sleep: Int
    let total: Int
}

struct L2HealthScoreEngine {
    private let repository = L2Repository()
    private static let source = "DailyHealthScore"
    private static let version = "health-score-v2"

    func resolve(for date: Date, water: Int, activity: Int, sleep: Int) -> L2HealthScores {
        let total = HealthScoreCalculator.totalScore(
            liquidScore: water, activitiesScore: activity, sleepScore: sleep
        )
        let scores = L2HealthScores(water: water, activity: activity, sleep: sleep, total: total)

        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return scores }

        let values = [
            "score.water": Double(water),
            "score.activity": Double(activity),
            "score.sleep": Double(sleep),
            "score.total": Double(total)
        ]
        let stored = repository.loadVersionedRecords(
            from: start, to: end, source: Self.source, version: Self.version
        ).filter { $0.periodStart == start && $0.periodEnd == end }
        let previous = Dictionary(stored.map { ($0.metricKey, $0.value) }, uniquingKeysWith: { first, _ in first })

        if previous == values,
           let savedWater = previous["score.water"],
           let savedActivity = previous["score.activity"],
           let savedSleep = previous["score.sleep"],
           let savedTotal = previous["score.total"] {
            return L2HealthScores(
                water: Int(savedWater), activity: Int(savedActivity),
                sleep: Int(savedSleep), total: Int(savedTotal)
            )
        }

        repository.save(values.map { key, value in
            L2MetricRecord(
                metricKey: key, value: value, unit: "points", periodStart: start,
                periodEnd: end, source: Self.source, inputRecordIDs: [],
                calculationVersion: Self.version
            )
        })
        return scores
    }
}
