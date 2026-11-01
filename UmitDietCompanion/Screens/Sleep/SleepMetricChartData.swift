//
//  SleepMetricChartData.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 30.10.2026.
//

import Foundation

struct NightMetricChartDatum: Identifiable {
    let date: Date
    let minimum: Double?
    let average: Double?
    let source: String
    var id: Date { date }
}

/// Presentation read model backed only by persisted L2 nightly metric records.
/// It never queries HealthKit/Garmin or turns nightly summaries into hourly data.
enum NightMetricChartDataProvider {

    static func load(metricKey: String, daily: Bool, dayCount: Int = 28, now: Date = Date()) -> [NightMetricChartDatum] {
        let calendar = Calendar.autoupdatingCurrent
        let numberOfDays = daily ? 1 : max(dayCount, 1)
        let today = calendar.startOfDay(for: now)
        guard let firstDay = calendar.date(byAdding: .day, value: -(numberOfDays - 1), to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today) else { return [] }
        let key = "night.\(metricKey)"
        let records = L2Repository().load(from: firstDay.addingTimeInterval(-36 * 60 * 60), to: end)
            .filter { $0.calculationVersion == L2NightMetricsEngine.calculationVersion && $0.metricKey.hasPrefix(key + ".") }

        if daily {
            return hourlyPoints(records: records, metricKey: key, now: now)
        }

        struct SessionKey: Hashable {
            let source: String
            let start: TimeInterval
            let end: TimeInterval
        }
        let summaries = records.filter {
            $0.metricKey == "\(key).minimum" || $0.metricKey == "\(key).average"
        }
        let grouped = Dictionary(grouping: summaries) {
            SessionKey(source: $0.source, start: $0.periodStart.timeIntervalSince1970, end: $0.periodEnd.timeIntervalSince1970)
        }
        var valuesByDay: [Date: (minimum: Double?, average: Double?, source: String, end: Date, calculatedAt: Date)] = [:]
        for (session, values) in grouped {
            let anchor = values.first(where: { $0.metricKey.hasSuffix(".average") }) ?? values[0]
            let day = recordDay(anchor, calendar: calendar)
            guard day >= firstDay && day <= today else { continue }
            let minimum = values.filter { $0.metricKey.hasSuffix(".minimum") }.max(by: { $0.calculatedAt < $1.calculatedAt })?.value
            let average = values.filter { $0.metricKey.hasSuffix(".average") }.max(by: { $0.calculatedAt < $1.calculatedAt })?.value
            let end = Date(timeIntervalSince1970: session.end)
            let calculatedAt = values.map(\.calculatedAt).max() ?? .distantPast
            let current = valuesByDay[day]
            let preferred = current.map { sourceRank(session.source) < sourceRank($0.source) } ?? true
            let newer = current.map { sourceRank(session.source) == sourceRank($0.source) && (end > $0.end || (end == $0.end && calculatedAt > $0.calculatedAt)) } ?? false
            if preferred || newer {
                valuesByDay[day] = (minimum, average, session.source, end, calculatedAt)
            }
        }

        var result: [NightMetricChartDatum] = []
        var day = firstDay
        while day <= today {
            let values = valuesByDay[day]
            result.append(NightMetricChartDatum(
                date: day,
                minimum: values?.minimum,
                average: values?.average,
                source: values.map { displaySource($0.source) } ?? "No Data"
            ))
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? today.addingTimeInterval(1)
        }
        return result
    }

    static func latestGarminMinimum(metricKey: String, now: Date = Date()) -> Double? {
        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -2, to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        return L2Repository().load(from: start, to: end)
            .filter {
                $0.calculationVersion == L2NightMetricsEngine.calculationVersion &&
                $0.metricKey == "night.\(metricKey).minimum" && $0.source == "GarminConnect"
            }
            .max(by: { $0.periodEnd < $1.periodEnd })?.value
    }

    static func garminMinimum(metricKey: String, on date: Date) -> Double? {
        let calendar = Calendar.autoupdatingCurrent
        let day = calendar.startOfDay(for: date)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        return L2Repository().load(from: day, to: nextDay)
            .filter {
                $0.calculationVersion == L2NightMetricsEngine.calculationVersion &&
                $0.metricKey == "night.\(metricKey).minimum" && $0.source == "GarminConnect"
            }
            .max(by: { $0.calculatedAt < $1.calculatedAt })?.value
    }

    private static func hourlyPoints(records: [L2MetricRecord], metricKey: String, now: Date) -> [NightMetricChartDatum] {
        let summaries = records.filter { $0.metricKey == "\(metricKey).average" && $0.periodEnd <= now }
            .sorted { lhs, rhs in
                if lhs.periodEnd != rhs.periodEnd { return lhs.periodEnd > rhs.periodEnd }
                if sourceRank(lhs.source) != sourceRank(rhs.source) { return sourceRank(lhs.source) < sourceRank(rhs.source) }
                return lhs.calculatedAt > rhs.calculatedAt
            }
        guard let session = summaries.first else { return [] }
        let hourly = records.filter {
            ($0.metricKey == "\(metricKey).hourly.minimum" || $0.metricKey == "\(metricKey).hourly.average") &&
            $0.source == session.source && $0.periodStart >= session.periodStart && $0.periodStart < session.periodEnd
        }
        let byHour = Dictionary(grouping: hourly, by: \.periodStart)
        return byHour.keys.sorted().compactMap { hour in
            guard let group = byHour[hour], !group.isEmpty else { return nil }
            let minimum = group.filter { $0.metricKey.hasSuffix(".minimum") }.max(by: { $0.calculatedAt < $1.calculatedAt })?.value
            let average = group.filter { $0.metricKey.hasSuffix(".average") }.max(by: { $0.calculatedAt < $1.calculatedAt })?.value
            return NightMetricChartDatum(date: hour, minimum: minimum, average: average, source: displaySource(session.source))
        }
    }

    private static func recordDay(_ record: L2MetricRecord, calendar: Calendar) -> Date {
        if let json = record.metadataJSON?.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
           let dateString = object["calendarDate"] as? String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd"
            if let date = formatter.date(from: dateString) { return calendar.startOfDay(for: date) }
        }
        return calendar.startOfDay(for: record.periodEnd.addingTimeInterval(-0.001))
    }

    private static func displaySource(_ source: String) -> String {
        source == "GarminConnect" ? "Garmin Connect" : source.replacingOccurrences(of: "AppleHealth:", with: "Apple Health · ")
    }

    private static func sourceRank(_ source: String) -> Int {
        source.hasPrefix("AppleHealth:") ? 0 : (source == "GarminConnect" ? 1 : 2)
    }
}
