import Foundation

enum SleepPeriodShare {
    static func averageDuration(metricKey: String, days: Int, now: Date = Date()) -> Double? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let repository = L2Repository()
        var total = 0.0
        var nightCount = 0
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let summary = repository.loadSleepSummary(for: day) else { continue }
            let value: Double?
            switch metricKey {
            case "awake": value = summary.awakeSeconds
            case "lightSleep": value = summary.lightSleepSeconds
            case "deepSleep": value = summary.deepSleepSeconds
            case "coreSleep": value = summary.coreSleepSeconds
            case "remSleep": value = summary.remSleepSeconds
            default: value = nil
            }
            guard let value, value.isFinite, value >= 0 else { continue }
            total += value
            nightCount += 1
        }
        guard nightCount > 0 else { return nil }
        return total / Double(nightCount)
    }

    static func percentage(metricKey: String, days: Int, now: Date = Date()) -> Double? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let repository = L2Repository()
        var stageTotal = 0.0
        var denominator = 0.0

        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let summary = repository.loadSleepSummary(for: day) else { continue }
            let sleepTotal = summary.totalSleepSeconds
            guard sleepTotal > 0 else { continue }

            let stage: Double?
            switch metricKey {
            case "deepSleep": stage = summary.deepSleepSeconds
            case "lightSleep": stage = summary.lightSleepSeconds
            case "coreSleep": stage = summary.coreSleepSeconds
            case "remSleep": stage = summary.remSleepSeconds
            case "awake": stage = summary.awakeSeconds
            default: stage = nil
            }
            guard let stage, stage.isFinite, stage >= 0 else { continue }
            stageTotal += stage
            denominator += metricKey == "awake" ? (summary.timeInBedSeconds ?? (sleepTotal + stage)) : sleepTotal
        }
        guard denominator > 0 else { return nil }
        return stageTotal / denominator * 100
    }
}
