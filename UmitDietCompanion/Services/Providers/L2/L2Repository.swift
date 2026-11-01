//
//  L2Repository.swift
//  UmitDietCompanion
//
//  Persistence boundary for calculated and normalized L2 metrics.
//  This layer does not collect source data or calculate metrics.

import Foundation

struct L2Repository {

    /// Persists L2 results while retaining their source and calculation lineage.
    func save(_ records: [L2MetricRecord]) {
        PersistenceService.saveL2MetricRecords(records)
    }

    /// Reads persisted L2 results whose measurement periods overlap the requested range.
    func load(from startDate: Date, to endDate: Date) -> [L2MetricRecord] {
        PersistenceService.loadL2MetricRecords(from: startDate, to: endDate)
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
