//
//  SleepMetricChartPoint.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 30.10.2026.
//


import Foundation

struct SleepMetricChartPoint: Identifiable {
    let date: Date
    let minimum: Double?
    let average: Double?
    let source: String
    var id: Date { date }
}

enum SleepMetricChartData {
    private struct Session {
        let start: Date
        let end: Date
    }

    static func load(metricKey: String, daily: Bool, now: Date = Date()) -> [SleepMetricChartPoint] {
        let calendar = Calendar.current
        guard let firstDay = calendar.date(byAdding: .day, value: daily ? -1 : -27, to: calendar.startOfDay(for: now)),
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return [] }
        let samples = PersistenceService.loadRawSamples(from: firstDay, to: end)
        let type: String
        switch metricKey {
        case "heartRate": type = "HKQuantityTypeIdentifierHeartRate"
        case "hrv": type = "HKQuantityTypeIdentifierHeartRateVariabilitySDNN"
        case "spo2": type = "HKQuantityTypeIdentifierOxygenSaturation"
        case "respiratoryRate": type = "HKQuantityTypeIdentifierRespiratoryRate"
        default: return []
        }

        let sleepSamples = samples.filter {
            $0.metricType == "HKCategoryTypeIdentifierSleepAnalysis" &&
            [3, 4, 5, 6].contains(Int($0.value ?? -1)) && $0.startDate < $0.endDate
        }.sorted { $0.startDate < $1.startDate }
        let sessions = makeSessions(sleepSamples)
        let values = samples.filter {
            $0.metricType == type && $0.value?.isFinite == true && ($0.value ?? 0) > 0
        }

        if daily {
            if let session = sessions.max(by: { $0.end < $1.end }) {
                let inSession = values.filter { $0.startDate < session.end && $0.endDate > session.start }
                let buckets = Dictionary(grouping: inSession) {
                    calendar.dateInterval(of: .hour, for: $0.startDate)?.start ?? $0.startDate
                }
                let applePoints = buckets.keys.sorted().compactMap { hour -> SleepMetricChartPoint? in
                    guard let group = buckets[hour], !group.isEmpty else { return nil }
                    let numbers = group.compactMap(\.value)
                    return SleepMetricChartPoint(date: hour, minimum: numbers.min(), average: numbers.reduce(0, +) / Double(numbers.count), source: "Apple Health")
                }
                if !applePoints.isEmpty { return applePoints }
            }
            return loadGarminTimedNight(metricKey: metricKey, from: firstDay, to: end, now: now)
        }

        let recentSessions = sessions.filter { $0.end >= firstDay && $0.end < end }
        var pointsByDay: [Date: SleepMetricChartPoint] = [:]
        for session in recentSessions.sorted(by: { $0.end < $1.end }) {
            let day = calendar.startOfDay(for: session.end)
            let group = values.filter { $0.startDate < session.end && $0.endDate > session.start }
            let numbers = group.compactMap(\.value)
            guard let minimum = numbers.min(), !numbers.isEmpty else { continue }
            pointsByDay[day] = SleepMetricChartPoint(date: day, minimum: minimum, average: numbers.reduce(0, +) / Double(numbers.count), source: "Apple Health")
        }
        // Garmin L1 stores the confirmed nightly summaries in the untouched sleep DTO.
        // Use them only as whole-night points; they are never expanded into hourly values.
        for summary in loadGarminSummaries(from: firstDay, to: end, metricKey: metricKey) {
            let day = calendar.startOfDay(for: summary.date)
            guard pointsByDay[day] == nil else { continue }
            pointsByDay[day] = SleepMetricChartPoint(date: day, minimum: summary.minimum, average: summary.average, source: "Garmin Connect")
        }
        return pointsByDay.keys.sorted().compactMap { pointsByDay[$0] }
    }

    private static func loadGarminTimedNight(metricKey: String, from start: Date, to end: Date, now: Date) -> [SleepMetricChartPoint] {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let rows = PersistenceService.loadGarminSleepDailyRawRecords(
            startDate: formatter.string(from: start),
            endDate: formatter.string(from: end.addingTimeInterval(-1))
        )
        let seriesKeys: [String]
        let valueKeys: [String]
        switch metricKey {
        case "spo2":
            seriesKeys = ["spO2HourlyAverages", "spo2HourlyAverages"]
            valueKeys = ["value", "spo2", "spO2", "spo2Value", "average", "averageSpO2", "spO2Average"]
        case "respiratoryRate":
            seriesKeys = ["respirationValuesArray"]
            valueKeys = ["value", "respiration", "respirationValue", "averageRespirationValue"]
        default: return []
        }
        let timeKeys = ["timestamp", "timestampGMT", "startTimeGMT", "startGMT", "startTimestampGMT", "measurementTime", "time"]
        var readings: [(date: Date, value: Double)] = []
        func parseDate(_ value: Any?) -> Date? {
            if let number = value as? NSNumber {
                let raw = number.doubleValue
                guard raw.isFinite else { return nil }
                return Date(timeIntervalSince1970: raw > 10_000_000_000 ? raw / 1000 : raw)
            }
            guard let string = value as? String else { return nil }
            let iso = ISO8601DateFormatter()
            if let date = iso.date(from: string) { return date }
            return formatter.date(from: string)
        }
        func collect(_ item: Any) {
            if let array = item as? [Any] { array.forEach(collect); return }
            guard let object = item as? [String: Any],
                  let date = timeKeys.compactMap({ parseDate(object[$0]) }).first,
                  let number = valueKeys.compactMap({ object[$0] as? NSNumber }).first else { return }
            let value = number.doubleValue
            guard value.isFinite, value > 0 else { return }
            readings.append((date, value))
        }
        func visit(_ item: Any) {
            if let object = item as? [String: Any] {
                for (key, value) in object {
                    if seriesKeys.contains(key) { collect(value) }
                    else { visit(value) }
                }
            } else if let array = item as? [Any] {
                array.forEach(visit)
            }
        }
        for row in rows {
            guard let data = row.rawJSON.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data) else { continue }
            visit(root)
        }
        guard let latest = readings.map(\.date).filter({ $0 <= now && $0 >= now.addingTimeInterval(-36 * 60 * 60) }).max() else { return [] }
        let nightReadings = readings.filter { $0.date <= latest && $0.date >= latest.addingTimeInterval(-18 * 60 * 60) }
        let buckets = Dictionary(grouping: nightReadings) { calendar.dateInterval(of: .hour, for: $0.date)?.start ?? $0.date }
        return buckets.keys.sorted().compactMap { hour in
            guard let values = buckets[hour]?.map(\.value), !values.isEmpty else { return nil }
            return SleepMetricChartPoint(date: hour, minimum: values.min(), average: values.reduce(0, +) / Double(values.count), source: "Garmin Connect")
        }
    }

    static func latestGarminMinimum(metricKey: String, now: Date = Date()) -> Double? {
        let calendar = Calendar.current
        guard let start = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: now)),
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return nil }
        return loadGarminSummaries(from: start, to: end, metricKey: metricKey)
            .max(by: { $0.date < $1.date })?.minimum
    }

    private static func loadGarminSummaries(from start: Date, to end: Date, metricKey: String) -> [(date: Date, minimum: Double?, average: Double?)] {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let startString = formatter.string(from: start)
        let endString = formatter.string(from: end.addingTimeInterval(-1))
        var rows = PersistenceService.loadGarminSleepDailyRawRecords(startDate: startString, endDate: endString)
        if metricKey == "hrv" {
            var day = calendar.startOfDay(for: start)
            while day < end {
                let dateString = formatter.string(from: day)
                let endpoint = "/hrv-service/hrv/\(dateString)"
                rows.append(contentsOf: PersistenceService.loadGarminDailyRawRecords(
                    dataType: endpoint, startDate: dateString, endDate: dateString
                ))
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? end
            }
        }
        let fields: (average: String, minimum: String?)
        switch metricKey {
        case "heartRate": fields = ("avgHeartRate", nil)
        case "hrv": fields = ("avgOvernightHrv", nil)
        case "spo2": fields = ("averageSpO2Value", "lowestSpO2Value")
        case "respiratoryRate": fields = ("averageRespirationValue", "lowestRespirationValue")
        default: return []
        }
        var result: [Date: (minimum: Double?, average: Double?)] = [:]
        for row in rows {
            guard let date = formatter.date(from: row.sourceCalendarDate),
                  let data = row.rawJSON.data(using: .utf8),
                  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            let dto = (root["dailySleepDTO"] as? [String: Any])
                ?? (root["dailySleepDTO"] as? [[String: Any]])?.first
                ?? (root["hrvSummary"] as? [String: Any])
                ?? root
            func positiveNumber(_ key: String?) -> Double? {
                guard let key, let number = dto[key] as? NSNumber else { return nil }
                let value = number.doubleValue
                return value.isFinite && value > 0 ? value : nil
            }
            let average = positiveNumber(fields.average)
            let minimum = positiveNumber(fields.minimum)
            guard average != nil || minimum != nil else { continue }
            result[calendar.startOfDay(for: date)] = (minimum, average)
        }
        return result.map { (date: $0.key, minimum: $0.value.minimum, average: $0.value.average) }
    }

    private static func makeSessions(_ samples: [ActivityRawSample]) -> [Session] {
        var sessions: [Session] = []
        var start: Date?
        var end: Date?
        for sample in samples {
            if let currentEnd = end, sample.startDate.timeIntervalSince(currentEnd) > 4 * 60 * 60 {
                if let start { sessions.append(Session(start: start, end: currentEnd)) }
                start = nil
                end = nil
            }
            start = min(start ?? sample.startDate, sample.startDate)
            end = max(end ?? sample.endDate, sample.endDate)
        }
        if let start, let end { sessions.append(Session(start: start, end: end)) }
        return sessions
    }
}
