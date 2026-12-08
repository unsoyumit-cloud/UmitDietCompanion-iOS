//
// L2DailyMetricsEngine.swift
// Zindivo — L1 → L2 daily metric migration
//
// Reads only persisted L1 SQLite records. It never queries HealthKit/Garmin and
// never writes to HealthStore. Each source is aggregated independently so values
// from iPhone, Apple Watch and Garmin-imported HealthKit records are not blindly
// added together. HealthStore/source selection is a separate cutover step.
//

import Foundation
import CoreFoundation

enum PreferredHealthDevice: String, CaseIterable {
    case automatic
    case appleWatch
    case garminWatch

    var displayName: String {
        switch self {
        case .automatic: return "Automatic"
        case .appleWatch: return "Apple Watch"
        case .garminWatch: return "Garmin Watch"
        }
    }

    static let defaultsKey = "preferredHealthDevice"

    static var current: PreferredHealthDevice {
        PreferredHealthDevice(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .automatic
    }
}

struct L2DailyMetricsEngine {
    private let l1Repository: L1Repository
    private let l2Repository: L2Repository

    init(
        l1Repository: L1Repository = L1Repository(),
        l2Repository: L2Repository = L2Repository()
    ) {
        self.l1Repository = l1Repository
        self.l2Repository = l2Repository
    }

    @discardableResult
    func process(from startDate: Date, to endDate: Date) -> [L2MetricRecord] {
        guard startDate < endDate else { return [] }
        let input = l1Repository.loadAppleHealthRecords(from: startDate, to: endDate)
        let now = Date()
        var output = aggregateSamples(input.samples, calculatedAt: now)
        output.append(contentsOf: aggregateWorkouts(input.workouts, calculatedAt: now))
        output.append(contentsOf: garminDailySummaries(from: startDate, to: endDate))
        guard !output.isEmpty else {
            print("🧮 L2 daily metrics: no supported persisted L1 records in requested range")
            return []
        }
        l2Repository.save(output)

        // L2Repository.load(from:to:) intentionally uses period-overlap semantics.
        // It can therefore return an older daily record whose period overlaps the
        // requested window even though that record was not produced by this run.
        // Verify this run by exact record IDs instead of comparing raw row counts.
        let readBackInRange = l2Repository.load(from: startDate, to: endDate)
            .filter { $0.calculationVersion == Self.version }

        let calculatedIDs = Set(output.map(\.id))
        let readBackByID = Dictionary(
            readBackInRange.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let matchedIDs = calculatedIDs.intersection(Set(readBackByID.keys))
        let missingIDs = calculatedIDs.subtracting(Set(readBackByID.keys))
        let extraRecords = readBackInRange.filter { !calculatedIDs.contains($0.id) }

        print(
            "🧮 L2 daily metrics readback: " +
            "calculated=\(output.count), " +
            "readBackInRange=\(readBackInRange.count), " +
            "matched=\(matchedIDs.count), " +
            "missing=\(missingIDs.count), " +
            "extra=\(extraRecords.count)"
        )

        for (index, record) in extraRecords.enumerated() {
            print(
                "🔬 L2 READBACK EXTRA[\(index + 1)]: " +
                "id=\(record.id), metric=\(record.metricKey), " +
                "source=\(record.source), value=\(record.value), " +
                "periodStart=\(record.periodStart), periodEnd=\(record.periodEnd), " +
                "version=\(record.calculationVersion)"
            )
        }

        for missingID in missingIDs.sorted() {
            print("❌ L2 READBACK MISSING: id=\(missingID)")
        }

        return output
    }

    static let garminDailySource = "GarminConnect:DailySummary"

    private func garminDailySummaries(from startDate: Date, to endDate: Date) -> [L2MetricRecord] {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        let calendar = Calendar.current
        let rows = l1Repository.loadGarminDailyRecords(
            dataType: "/usersummary-service/usersummary/daily",
            startDate: formatter.string(from: startDate),
            endDate: formatter.string(from: endDate)
        )
        let fields = [
            ("totalSteps", "activity.steps", "count"),
            ("activeKilocalories", "energy.active", "kcal"),
            ("bmrKilocalories", "energy.resting", "kcal")
        ]
        var selected: [Date: [String: L2MetricRecord]] = [:]
        // Daily summaries are cumulative snapshots. Keep the latest usable
        // value for each metric and day, including a reported zero.
        for row in rows.reversed() {
            guard let json = try? JSONSerialization.jsonObject(with: Data(row.rawJSON.utf8)) as? [String: Any],
                  (json["calendarDate"] as? String) == row.calendarDate,
                  let day = formatter.date(from: row.calendarDate), day < endDate,
                  let nextDay = calendar.date(byAdding: .day, value: 1, to: day), nextDay > startDate else { continue }
            for (field, key, unit) in fields {
                guard selected[day]?[key] == nil,
                      let number = json[field] as? NSNumber,
                      CFGetTypeID(number) != CFBooleanGetTypeID() else { continue }
                let value = number.doubleValue
                guard value.isFinite, value >= 0, value.rounded() < Double(Int.max) else { continue }
                selected[day, default: [:]][key] = L2MetricRecord(
                    metricKey: key, value: value, unit: unit,
                    periodStart: day, periodEnd: nextDay,
                    source: Self.garminDailySource,
                    calculatedAt: row.fetchedAt,
                    inputRecordIDs: ["GarminRaw|\(row.endpoint)|\(row.sourceCalendarDate)|\(row.fetchedAt.timeIntervalSince1970)"],
                    calculationVersion: Self.version
                )
            }
        }
        return selected.values.flatMap { $0.values }
    }

    static let version = "daily-metrics-v2"

    private enum Aggregation {
        case sum
        case average
        case latest
        case maximum
    }

    private struct Definition {
        let key: String
        let unit: String
        let aggregation: Aggregation
    }

    // HealthKit identifiers are the identifiers persisted by HealthKitService.
    // Values and units are those already normalized by its query's requested HKUnit.
    private let definitions: [String: Definition] = [
        "HKQuantityTypeIdentifierStepCount": .init(key: "activity.steps", unit: "count", aggregation: .sum),
        "HKQuantityTypeIdentifierDistanceWalkingRunning": .init(key: "activity.distance_walking_running", unit: "m", aggregation: .sum),
        "HKQuantityTypeIdentifierDistanceCycling": .init(key: "activity.distance_cycling", unit: "m", aggregation: .sum),
        "HKQuantityTypeIdentifierActiveEnergyBurned": .init(key: "energy.active", unit: "kcal", aggregation: .sum),
        "HKQuantityTypeIdentifierBasalEnergyBurned": .init(key: "energy.resting", unit: "kcal", aggregation: .sum),
        "HKQuantityTypeIdentifierHeartRate": .init(key: "heart.rate.average", unit: "count/min", aggregation: .average),
        "HKQuantityTypeIdentifierRestingHeartRate": .init(key: "heart.rate.resting", unit: "count/min", aggregation: .latest),
        "HKQuantityTypeIdentifierHeartRateVariabilitySDNN": .init(key: "heart.hrv_sdnn", unit: "ms", aggregation: .average),
        "HKQuantityTypeIdentifierBodyMass": .init(key: "body.weight", unit: "kg", aggregation: .latest),
        "HKQuantityTypeIdentifierBodyFatPercentage": .init(key: "body.fat_percentage", unit: "%", aggregation: .latest),
        "HKQuantityTypeIdentifierOxygenSaturation": .init(key: "heart.spo2", unit: "%", aggregation: .average),
        "HKQuantityTypeIdentifierRespiratoryRate": .init(key: "heart.respiratory_rate", unit: "count/min", aggregation: .average),
        "HKQuantityTypeIdentifierWalkingHeartRateAverage": .init(key: "heart.rate.walking_average", unit: "count/min", aggregation: .average),
        "HKQuantityTypeIdentifierHeartRateRecoveryOneMinute": .init(key: "heart.rate_recovery_1min", unit: "count/min", aggregation: .average)
    ]

    private func aggregateSamples(
        _ samples: [ActivityRawSample],
        calculatedAt: Date
    ) -> [L2MetricRecord] {
        let calendar = Calendar.autoupdatingCurrent
        let valid = samples.filter {
            definitions[$0.metricType] != nil &&
            $0.value?.isFinite == true &&
            $0.startDate < $0.endDate
        }

        // Preserve source provenance and avoid summing independent devices together.
        let groups: [String: [ActivityRawSample]] = Dictionary(grouping: valid) { sample -> String in
            let day = calendar.startOfDay(for: sample.endDate.addingTimeInterval(-0.001))
            let source = sample.sourceBundleIdentifier ?? sample.sourceName ?? "unknown"
            return "\(day.timeIntervalSince1970)|\(source)|\(sample.metricType)"
        }

        return groups.compactMap { (_, group) -> L2MetricRecord? in
            guard let first = group.first,
                  let definition = definitions[first.metricType] else { return nil }
            let rawValues: [Double] = group.compactMap { $0.value }
            guard !rawValues.isEmpty else { return nil }

            let value: Double
            switch definition.aggregation {
            case .sum:
                value = rawValues.reduce(0, +)
            case .average:
                value = rawValues.reduce(0, +) / Double(rawValues.count)
            case .latest:
                guard let latest = group.max(by: { $0.endDate < $1.endDate })?.value else { return nil }
                value = latest
            case .maximum:
                value = rawValues.max() ?? 0
            }
            guard value.isFinite else { return nil }

            let dayStart = calendar.startOfDay(for: first.endDate.addingTimeInterval(-0.001))
            guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return nil }
            let source = first.sourceBundleIdentifier ?? first.sourceName ?? "unknown"
            let ids = group.map { $0.id.uuidString }
            return L2MetricRecord(
                metricKey: definition.key,
                value: value,
                unit: definition.unit,
                periodStart: dayStart,
                periodEnd: dayEnd,
                source: "AppleHealth:\(source)",
                calculatedAt: calculatedAt,
                inputRecordIDs: ids,
                calculationVersion: Self.version,
                metadataJSON: metadataJSON([
                    "aggregation": aggregationName(definition.aggregation),
                    "sampleCount": group.count,
                    "rawMetricType": first.metricType,
                "rawUnit": first.unit ?? "unknown",
                "sourceName": first.sourceName ?? "unknown"
                ])
            )
        }
    }

    private func aggregateWorkouts(
        _ workouts: [ActivityRawWorkout],
        calculatedAt: Date
    ) -> [L2MetricRecord] {
        var output: [L2MetricRecord] = []
        for workout in workouts where workout.startDate < workout.endDate && workout.duration.isFinite && workout.duration > 0 {
            let sourceName = workout.sourceBundleIdentifier ?? workout.sourceName ?? "unknown"
            let source = "AppleHealth:\(sourceName)"
            let baseMetadata: [String: Any] = [
                "activityType": workout.activityType,
                "workoutID": workout.id.uuidString
            ]
            output.append(L2MetricRecord(
                metricKey: "workout.duration_seconds",
                value: workout.duration,
                unit: "s",
                periodStart: workout.startDate,
                periodEnd: workout.endDate,
                source: source,
                calculatedAt: calculatedAt,
                inputRecordIDs: [workout.id.uuidString],
                calculationVersion: Self.version,
                metadataJSON: metadataJSON(baseMetadata)
            ))
            if let energy = workout.totalEnergyBurned, energy.isFinite, energy >= 0 {
                output.append(L2MetricRecord(
                    metricKey: "workout.energy_kcal", value: energy, unit: "kcal",
                    periodStart: workout.startDate, periodEnd: workout.endDate, source: source,
                    calculatedAt: calculatedAt, inputRecordIDs: [workout.id.uuidString],
                    calculationVersion: Self.version, metadataJSON: metadataJSON(baseMetadata)
                ))
            }
            if let distance = workout.totalDistance, distance.isFinite, distance >= 0 {
                output.append(L2MetricRecord(
                    metricKey: "workout.distance_meters", value: distance, unit: "m",
                    periodStart: workout.startDate, periodEnd: workout.endDate, source: source,
                    calculatedAt: calculatedAt, inputRecordIDs: [workout.id.uuidString],
                    calculationVersion: Self.version, metadataJSON: metadataJSON(baseMetadata)
                ))
            }
        }
        return output
    }

    private func aggregationName(_ aggregation: Aggregation) -> String {
        switch aggregation {
        case .sum: return "sum"
        case .average: return "average"
        case .latest: return "latest"
        case .maximum: return "maximum"
        }
    }

    private func metadataJSON(_ object: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
