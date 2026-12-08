//
//  L2Repository.swift
//  UmitDietCompanion
//
//  Persistence boundary for calculated and normalized L2 metrics.
//  This layer does not collect source data or calculate metrics.

import Foundation

/// A complete persisted sleep snapshot for a source and local wake day.
/// Empty scopes require independently verified, successfully persisted empty L1.
struct L2SleepReplacementScope {
    let source: String
    let dayStart: Date
    let dayEnd: Date
}

struct L2Repository {

    /// Persists L2 results while retaining their source and calculation lineage.
    @discardableResult
    func save(_ records: [L2MetricRecord]) -> Bool {
        PersistenceService.saveL2MetricRecords(records)
    }

    /// Replace all sleep-v2 stages/sessions for the days represented by totals.
    /// Call only after loading complete local-day inputs, including overnight context.
    /// Unknown/failed/empty input preserves old results unless independently confirmed.
    @discardableResult
    func replaceSleepResults(
        _ records: [L2MetricRecord],
        confirmedEmptyDays: [L2SleepReplacementScope] = []
    ) -> Bool {
        guard records.allSatisfy({ $0.calculationVersion == "sleep-v2" && $0.metricKey.hasPrefix("sleep.") }) else { return false }
        let calendar = Calendar.autoupdatingCurrent
        var scopes = confirmedEmptyDays
        for record in records where record.metricKey == "sleep.total_seconds" {
            let start = calendar.startOfDay(for: record.periodEnd.addingTimeInterval(-0.001))
            guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return false }
            if !scopes.contains(where: { $0.source == record.source && $0.dayStart == start }) {
                scopes.append(.init(source: record.source, dayStart: start, dayEnd: end))
            }
        }
        return PersistenceService.saveL2MetricRecords(records, replacingSleepDays: scopes)
    }

    /// Reads persisted L2 results whose measurement periods overlap the requested range.
    func load(from startDate: Date, to endDate: Date) -> [L2MetricRecord] {
        PersistenceService.loadL2MetricRecords(from: startDate, to: endDate)
    }

    func loadVersionedRecords(from start: Date, to end: Date, source: String, version: String) -> [L2MetricRecord] {
        PersistenceService.loadVersionedRecords(from: start, to: end, source: source, version: version)
    }

    typealias DailyInput = (metrics: [(key: String, value: Double, unit: String)], ids: [String])

    func materializeDailyValues(
        for date: Date, source: String, version: String, input: (Date, Date) -> DailyInput?
    ) -> [String: Double] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [:] }

        let stored = loadVersionedRecords(from: start, to: end, source: source, version: version)
        let exactDay = stored.filter { $0.periodStart == start && $0.periodEnd == end }
        let byKey = Dictionary(exactDay.map { ($0.metricKey, $0) }, uniquingKeysWith: {
            $0.calculatedAt > $1.calculatedAt ? $0 : $1
        })
        let previous = byKey.mapValues(\.value)
        guard let input = input(start, end) else { return previous }
        let ids = input.ids.sorted()
        let records = input.metrics.map { field in
            L2MetricRecord(
                metricKey: field.key, value: field.value.isFinite ? field.value : 0,
                unit: field.unit, periodStart: start, periodEnd: end, source: source,
                inputRecordIDs: ids, calculationVersion: version
            )
        }
        guard records.contains(where: {
            byKey[$0.metricKey]?.value != $0.value ||
                byKey[$0.metricKey]?.inputRecordIDs != ids
        }) else { return previous }
        guard save(records) else { return previous }
        return Dictionary(uniqueKeysWithValues: records.map { ($0.metricKey, $0.value) })
    }

    /// Loads the persisted L2 sleep summary for a local calendar day.
    /// Source records are selected, never summed across Apple Health and Garmin.
    func loadSleepSummary(
        for day: Date,
        sourcePreference: L2SleepSourcePreference = .garminFirst
    ) -> L2SleepSummary? {
        var calendar = Calendar.autoupdatingCurrent
        calendar.timeZone = TimeZone.current
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return nil }

        let records = load(from: dayStart, to: dayEnd).filter {
            $0.calculationVersion == "sleep-v2" && $0.metricKey.hasPrefix("sleep.")
        }
        guard !records.isEmpty else { return nil }

        struct SessionKey: Hashable {
            let source: String
            let start: TimeInterval
            let end: TimeInterval
        }
        let groups = Dictionary(grouping: records) { record in
            SessionKey(
                source: record.source,
                start: record.periodStart.timeIntervalSince1970,
                end: record.periodEnd.timeIntervalSince1970
            )
        }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.calendar = Calendar(identifier: .gregorian)
        dateFormatter.timeZone = TimeZone.current
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let requestedDate = dateFormatter.string(from: dayStart)

        let candidates: [(key: SessionKey, values: [String: L2MetricRecord], start: Date, end: Date)] = groups.compactMap { key, rows in
            let values = Dictionary(rows.map { ($0.metricKey, $0) }, uniquingKeysWith: { first, _ in first })
            guard values["sleep.total_seconds"] != nil else { return nil }
            let start = Date(timeIntervalSince1970: key.start)
            let end = Date(timeIntervalSince1970: key.end)
            let isGarmin = key.source == "GarminConnect"
            let belongsToDay: Bool
            if isGarmin {
                let metadata = values["sleep.total_seconds"]?.metadataJSON?.data(using: .utf8)
                let object = metadata.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
                let sourceDate = object?["calendarDate"] as? String
                belongsToDay = sourceDate == requestedDate || dateFormatter.string(from: start) == requestedDate
            } else {
                // Sleep is assigned to the local date on which the session ends.
                belongsToDay = calendar.isDate(end.addingTimeInterval(-1), inSameDayAs: dayStart)
            }
            guard belongsToDay else { return nil }
            return (key, values, start, end)
        }
        guard !candidates.isEmpty else { return nil }

        let preferred: (String) -> Int = { source in
            switch sourcePreference {
            case .appleHealthFirst: return source.hasPrefix("AppleHealth:") ? 0 : (source == "GarminConnect" ? 1 : 2)
            case .garminFirst: return source == "GarminConnect" ? 0 : (source.hasPrefix("AppleHealth:") ? 1 : 2)
            }
        }
        let orderedCandidates = candidates.sorted { lhs, rhs in
            let leftRank = preferred(lhs.key.source)
            let rightRank = preferred(rhs.key.source)
            if leftRank != rightRank { return leftRank < rightRank }
            let leftTotal = lhs.values["sleep.total_seconds"]?.value ?? 0
            let rightTotal = rhs.values["sleep.total_seconds"]?.value ?? 0
            if leftTotal != rightTotal { return leftTotal > rightTotal }
            return lhs.end > rhs.end
        }
        let selected = orderedCandidates[0]

        // Source selection is session-wide. Once a session is selected, every
        // metric must come from that exact source/session. Missing metrics remain
        // nil; they are never silently filled from another provider.
        func value(_ keys: [String]) -> Double? {
            for key in keys {
                if let record = selected.values[key] { return record.value }
            }
            return nil
        }
        let total = selected.values["sleep.total_seconds"]?.value ?? 0
        let totalRecord = selected.values["sleep.total_seconds"]
        let totalMetadata = totalRecord?.metadataJSON?.data(using: .utf8)
        let totalMetadataObject = totalMetadata.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let sessionBoundsAvailable = totalMetadataObject?["sessionBoundsAvailable"] as? Bool ?? !selected.key.source.hasPrefix("Garmin")
        return L2SleepSummary(
            date: dayStart,
            source: selected.key.source,
            calculationVersion: totalRecord?.calculationVersion ?? "sleep-v2",
            sleepStart: selected.start,
            sleepEnd: selected.end,
            sessionBoundsAvailable: sessionBoundsAvailable,
            totalSleepSeconds: total,
            deepSleepSeconds: value(["sleep.deep_seconds"]),
            coreSleepSeconds: value(["sleep.core_seconds"]),
            lightSleepSeconds: value(["sleep.light_seconds"]),
            remSleepSeconds: value(["sleep.rem_seconds"]),
            awakeSeconds: value(["sleep.awake_seconds"]),
            unspecifiedSleepSeconds: value(["sleep.unspecified_seconds"]),
            timeInBedSeconds: value(["sleep.time_in_bed_seconds"]),
            primeSleepSeconds: value(["sleep.prime_seconds"]),
            deepPercentage: value(["sleep.deep_percentage"]),
            corePercentage: value(["sleep.core_percentage"]),
            lightPercentage: value(["sleep.light_percentage"]),
            unspecifiedPercentage: value(["sleep.unspecified_percentage"]),
            remPercentage: value(["sleep.rem_percentage"]),
            sleepEfficiencyPercent: value(["sleep.efficiency_percent"])
        )
    }

}
