//
//  L2Engine.swift
//  UmitDietCompanion
//
//  Reads persisted L1 records, calculates supported sleep metrics, and persists L2.
//  No source provider/client or SQLite service is accessed directly here.
//

import Foundation

struct L2ProcessingRequest {
    let startDate: Date
    let endDate: Date
    let garminDataType: String
    let garminStartDate: String
    let garminEndDate: String

    init(
        startDate: Date,
        endDate: Date,
        garminDataType: String,
        garminStartDate: String,
        garminEndDate: String
    ) {
        self.startDate = startDate
        self.endDate = endDate
        self.garminDataType = garminDataType
        self.garminStartDate = garminStartDate
        self.garminEndDate = garminEndDate
    }
}

struct L2ProcessingInput {
    let request: L2ProcessingRequest
    let records: L1PersistedRecords
}

struct L2Engine {
    private let l1Repository: L1Repository
    private let l2Repository: L2Repository

    init(
        l1Repository: L1Repository = L1Repository(),
        l2Repository: L2Repository = L2Repository()
    ) {
        self.l1Repository = l1Repository
        self.l2Repository = l2Repository
    }

    func loadInputs(for request: L2ProcessingRequest) -> L2ProcessingInput {
        let records = l1Repository.loadPersistedRecords(
            appleHealthFrom: request.startDate,
            appleHealthTo: request.endDate,
            garminDataType: request.garminDataType,
            garminStartDate: request.garminStartDate,
            garminEndDate: request.garminEndDate
        )
        return L2ProcessingInput(request: request, records: records)
    }

    /// Calculates available sleep metrics independently per source. A missing
    /// source never prevents valid metrics from the other source being produced.
    @discardableResult
    func processSleep(for request: L2ProcessingRequest) -> [L2MetricRecord] {
        processSleepBatch(for: request) ?? []
    }

    func processSleepBatch(
        for request: L2ProcessingRequest,
        garminHistoryStart: Date? = nil
    ) -> [L2MetricRecord]? {
        guard request.startDate < request.endDate else { return nil }
        let calendar = Calendar.autoupdatingCurrent
        // Complete wake-day inputs plus context prevent a partial refresh from
        // replacing an overnight session with only its tail.
        let firstDay = calendar.startOfDay(for: request.startDate)
        guard let inputStart = calendar.date(byAdding: .day, value: -2, to: firstDay),
              let inputEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: request.endDate)) else { return nil }
        let records = l1Repository.loadPersistedSleepRecords(
            appleHealthFrom: inputStart,
            appleHealthTo: inputEnd,
            garminStartDate: request.garminStartDate,
            garminEndDate: request.garminEndDate
        )
        let calculatedAt = Date()
        // The Apple window stays short after initialization. Garmin can revise
        // any previously fetched day, so compare the retained history with L2.
        let garminFirstDay = min(firstDay, calendar.startOfDay(for: garminHistoryStart ?? firstDay))
        var results = calculateAppleSleep(records.appleHealth.samples, calculatedAt: calculatedAt)
            .filter { $0.periodEnd > firstDay && $0.periodEnd <= inputEnd }
        let garminResults = calculateGarminSleep(records.garmin, calculatedAt: calculatedAt)
            .filter { $0.periodStart >= garminFirstDay && $0.periodEnd <= inputEnd }
        let auditStart = min(firstDay, garminFirstDay)
        let historicalGarmin = Dictionary(grouping: loadResults(from: auditStart, to: firstDay).filter {
            $0.source == "GarminConnect" && $0.calculationVersion == "sleep-v2"
        }, by: \.periodStart)

        for (day, revision) in Dictionary(grouping: garminResults, by: \.periodStart) {
            if day < firstDay, let stored = historicalGarmin[day], stored.count == revision.count,
               revision.allSatisfy({ expected in
                   stored.contains { actual in
                       actual.metricKey == expected.metricKey && actual.value == expected.value &&
                       actual.unit == expected.unit && actual.periodEnd == expected.periodEnd &&
                       actual.inputRecordIDs == expected.inputRecordIDs &&
                       actual.metadataJSON == expected.metadataJSON
                   }
               }) { continue }
            results.append(contentsOf: revision)
        }
        guard l2Repository.replaceSleepResults(results) else {
            print("❌ L2 sleep replacement failed; previous results retained.")
            return nil
        }

        // Audit this run by exact IDs. Other persisted days/sources can be valid
        // extras, so a raw count difference is not a persistence failure.
        let persisted = loadResults(from: auditStart, to: inputEnd)
            .filter { $0.calculationVersion == "sleep-v2" }
        let expectedIDs = Set(results.map(\.id))
        let persistedByID = Dictionary(persisted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let missingIDs = expectedIDs.subtracting(persistedByID.keys)
        let mismatched = results.filter { expected in
            guard let actual = persistedByID[expected.id] else { return false }
            return actual.metricKey != expected.metricKey || actual.value != expected.value ||
                actual.unit != expected.unit || actual.source != expected.source ||
                actual.periodStart != expected.periodStart || actual.periodEnd != expected.periodEnd ||
                actual.inputRecordIDs != expected.inputRecordIDs || actual.metadataJSON != expected.metadataJSON
        }
        let extraCount = persisted.filter { !expectedIDs.contains($0.id) }.count
        print("🧮 L2 sleep readback: calculated=\(results.count), readBackInRange=\(persisted.count), matched=\(expectedIDs.count - missingIDs.count), missing=\(missingIDs.count), mismatched=\(mismatched.count), extra=\(extraCount)")
        for id in missingIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            print("❌ L2 sleep readback missing: id=\(id)")
        }
        for record in mismatched {
            print("❌ L2 sleep readback mismatch: id=\(record.id), metric=\(record.metricKey)")
        }
        guard missingIDs.isEmpty && mismatched.isEmpty else { return nil }
        return results
    }

    func persist(_ records: [L2MetricRecord]) {
        guard !records.isEmpty else { return }
        l2Repository.save(records)
    }

    func loadResults(from startDate: Date, to endDate: Date) -> [L2MetricRecord] {
        l2Repository.load(from: startDate, to: endDate)
    }

    // MARK: - Apple Health sleep samples

    private func calculateAppleSleep(
        _ samples: [ActivityRawSample],
        calculatedAt: Date
    ) -> [L2MetricRecord] {
        let sleepSamples = samples.filter {
            $0.metricType == "HKCategoryTypeIdentifierSleepAnalysis"
                && $0.value?.isFinite == true
                && ($0.value ?? -1) >= 0 && ($0.value ?? .infinity) < Double(Int.max)
                && $0.startDate < $0.endDate
        }
        guard !sleepSamples.isEmpty else { return [] }

        // Keep providers/apps separate and split long gaps into separate sessions.
        let sourceGroups = Dictionary(grouping: sleepSamples) {
            $0.sourceBundleIdentifier ?? $0.sourceName ?? "unknown"
        }
        var output: [L2MetricRecord] = []

        // Re-imported HealthKit intervals may have different UUIDs. Preserve
        // every input ID for lineage, but count identical source/stage/time once.
        struct IntervalKey: Hashable {
            let category: Double
            let start: Date
            let end: Date
            init(_ sample: ActivityRawSample) {
                category = sample.value!
                start = sample.startDate
                end = sample.endDate
            }
        }
        for (sourceID, sourceSamples) in sourceGroups {
            let byInterval = Dictionary(grouping: sourceSamples, by: IntervalKey.init)
            let uniqueSamples = byInterval.values.compactMap {
                $0.min { $0.id.uuidString < $1.id.uuidString }
            }
            let sorted = uniqueSamples.sorted {
                if $0.startDate == $1.startDate { return $0.endDate < $1.endDate }
                return $0.startDate < $1.startDate
            }
            var sessions: [[ActivityRawSample]] = []
            var currentSession: [ActivityRawSample] = []
            var currentEnd: Date?

            for sample in sorted {
                if let end = currentEnd,
                   sample.startDate.timeIntervalSince(end) > 4 * 60 * 60,
                   !currentSession.isEmpty {
                    sessions.append(currentSession)
                    currentSession = []
                }
                currentSession.append(sample)
                currentEnd = max(currentEnd ?? sample.endDate, sample.endDate)
            }
            if !currentSession.isEmpty { sessions.append(currentSession) }

            for session in sessions {
                var generalSession: TimeInterval = 0
                var deepSleep: TimeInterval = 0
                var lightSleep: TimeInterval = 0
                var remSleep: TimeInterval = 0
                var awakeTime: TimeInterval = 0
                var unspecifiedSleep: TimeInterval = 0
                var generalIntervals: [(start: Date, end: Date)] = []
                var inputIDs: [String] = []

                // Match SleepMetricsCalculator's current category semantics exactly:
                // 0 = general/in-bed session; 2 = awake; 3 = Apple Core/Light; 4 = deep;
                // 5 = REM; 6 = unspecified; other values fall back to unspecified.
                for sample in session {
                    guard let rawValue = sample.value else { continue }
                    let category = Int(rawValue)
                    let duration = sample.endDate.timeIntervalSince(sample.startDate)
                    guard duration.isFinite, duration > 0 else { continue }
                    inputIDs.append(contentsOf: (byInterval[IntervalKey(sample)] ?? [sample])
                        .map { $0.id.uuidString }.sorted())

                    switch category {
                    case 0:
                        generalSession += duration
                        generalIntervals.append((sample.startDate, sample.endDate))
                    case 2:
                        awakeTime += duration
                    case 3:
                        lightSleep += duration
                    case 4:
                        deepSleep += duration
                    case 5:
                        remSleep += duration
                    case 6:
                        unspecifiedSleep += duration
                    default:
                        // Preserve the established calculator's fallback for legacy
                        // and unknown categories rather than introducing new semantics.
                        unspecifiedSleep += duration
                    }
                }

                let stageSleep = deepSleep + lightSleep + remSleep
                let stageSession = stageSleep + awakeTime
                let hasSleepStages = stageSleep > 0
                let duplicateGeneralSession = abs(generalSession - stageSession) <= 60

                if hasSleepStages && duplicateGeneralSession {
                    generalSession = 0
                    generalIntervals.removeAll()
                }
                if !hasSleepStages {
                    // This intentionally mirrors the existing calculator's fallback.
                    unspecifiedSleep = generalSession
                }

                let totalSleep = deepSleep + lightSleep + remSleep + unspecifiedSleep
                let timeInBed = totalSleep + awakeTime
                guard totalSleep.isFinite, totalSleep > 0,
                      let sessionStart = session.map(\.startDate).min(),
                      let sessionEnd = session.map(\.endDate).max() else { continue }

                // The existing provider supplies actual session bounds when possible.
                // L1 persisted category samples don't currently persist that separate
                // bound, so mirror SleepMetricsCalculator's documented fallback.
                let resolvedStart: Date?
                let resolvedEnd: Date?
                if hasSleepStages {
                    let asleepSamples = session.filter { [3, 4, 5, 6].contains(Int($0.value ?? -1)) }
                    resolvedStart = asleepSamples.map(\.startDate).min()
                    resolvedEnd = asleepSamples.map(\.endDate).max()
                } else {
                    resolvedStart = generalIntervals.map(\.start).min()
                    resolvedEnd = generalIntervals.map(\.end).max()
                }
                let primeSleep = calculatePrimeSleepTime(
                    sleepStart: resolvedStart,
                    sleepEnd: resolvedEnd
                )

                // Apple Health's Core stage is presented as Light Sleep in this app,
                // matching its localized “Yüzeyel” label. Garmin's Light Sleep field
                // maps to the same app metric. Category 6 remains Unspecified.
                let stageTotal = deepSleep + lightSleep + remSleep + unspecifiedSleep
                var secondsByMetric: [String: Double] = [
                    "sleep.total_seconds": totalSleep,
                    "sleep.deep_seconds": deepSleep,
                    "sleep.light_seconds": lightSleep,
                    "sleep.rem_seconds": remSleep,
                    "sleep.awake_seconds": awakeTime,
                    "sleep.unspecified_seconds": unspecifiedSleep,
                    "sleep.time_in_bed_seconds": timeInBed,
                    "sleep.prime_seconds": primeSleep,
                    "sleep.deep_percentage": stageTotal > 0 ? deepSleep / stageTotal * 100 : 0,
                    "sleep.light_percentage": stageTotal > 0 ? lightSleep / stageTotal * 100 : 0,
                    "sleep.unspecified_percentage": stageTotal > 0 ? unspecifiedSleep / stageTotal * 100 : 0,
                    "sleep.rem_percentage": stageTotal > 0 ? remSleep / stageTotal * 100 : 0,
                    "sleep.efficiency_percent": timeInBed > 0 ? totalSleep / timeInBed * 100 : 0
                ]
                // Filter invalid numbers and retain zero-valued derived metrics for a
                // valid session so the query layer can distinguish zero from missing.
                secondsByMetric = secondsByMetric.filter { $0.value.isFinite && $0.value >= 0 }
                for (key, value) in secondsByMetric.sorted(by: { $0.key < $1.key }) {
                    let unit = key.hasSuffix("percentage") || key.hasSuffix("percent") ? "%" : "s"
                    output.append(L2MetricRecord(
                        metricKey: key,
                        value: value,
                        unit: unit,
                        periodStart: resolvedStart ?? sessionStart,
                        periodEnd: resolvedEnd ?? sessionEnd,
                        source: "AppleHealth:\(sourceID)",
                        calculatedAt: calculatedAt,
                        inputRecordIDs: inputIDs,
                        calculationVersion: "sleep-v2",
                        metadataJSON: "{\"aggregation\":\"SleepMetricsCalculator-parity\",\"sessionGapHours\":4,\"sessionBoundsAvailable\":\(resolvedStart != nil && resolvedEnd != nil)}"
                    ))
                }
            }
        }
        return output
    }

    private func calculatePrimeSleepTime(sleepStart: Date?, sleepEnd: Date?) -> TimeInterval {
        guard let sleepStart, let sleepEnd, sleepEnd > sleepStart else { return 0 }
        var calendar = Calendar.autoupdatingCurrent
        calendar.timeZone = TimeZone.current
        let startDay = calendar.startOfDay(for: sleepStart)
        let endDay = calendar.startOfDay(for: sleepEnd)
        var days: Set<Date> = [startDay, endDay]
        if let nextDay = calendar.date(byAdding: .day, value: 1, to: startDay) {
            days.insert(nextDay)
        }
        var total: TimeInterval = 0
        for day in days {
            guard let primeStart = calendar.date(bySettingHour: 0, minute: 0, second: 0, of: day),
                  let primeEnd = calendar.date(bySettingHour: 3, minute: 0, second: 0, of: day) else { continue }
            let overlapStart = max(sleepStart, primeStart)
            let overlapEnd = min(sleepEnd, primeEnd)
            if overlapEnd > overlapStart {
                total += overlapEnd.timeIntervalSince(overlapStart)
            }
        }
        return min(total, 3 * 3600)
    }

    // MARK: - Garmin sleep raw JSON

    private func calculateGarminSleep(
        _ records: L1GarminRecords,
        calculatedAt: Date
    ) -> [L2MetricRecord] {
        // The daily index can contain a flattened DTO, a wrapped DTO or
        // unrelated objects (e.g. sleep coaching). Parse both index and endpoint
        // responses; an unusable index row must not suppress a valid fallback.
        let responseRows = records.responses.map {
            (dataType: $0.dataType, endpoint: $0.endpoint, calendarDate: $0.calendarDate,
             fetchedAt: $0.fetchedAt, sourceCalendarDate: $0.calendarDate, rawJSON: $0.rawJSON)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        let calendar = Calendar.autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"

        struct Candidate {
            let dto: [String: Any]
            let date: Date
            let dateString: String
            let fetchedAt: Date
            let endpoint: String
            let requestedDate: String
            let recordID: String
            let richness: Int
        }
        struct Stages {
            let levels: [[String: Any]]
            let fetchedAt: Date
            let recordID: String
        }
        var stagesByBounds: [String: Stages] = [:]
        func boundsKey(_ dto: [String: Any]) -> String? {
            guard let start = dto["sleepStartTimestampGMT"] as? NSNumber,
                  let end = dto["sleepEndTimestampGMT"] as? NSNumber,
                  end.doubleValue > start.doubleValue else { return nil }
            return "\(start):\(end)"
        }
        var byDay: [String: Candidate] = [:]
        for raw in records.dailyRecords + responseRows {
            guard let data = raw.rawJSON.data(using: .utf8),
                  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            let dtos: [[String: Any]]
            if let dto = root["dailySleepDTO"] as? [String: Any] { dtos = [dto] }
            else if let list = root["dailySleepDTO"] as? [[String: Any]] { dtos = list }
            else { dtos = [root] }
            for dto in dtos {
                if let key = boundsKey(dto),
                   let levels = root["sleepLevels"] as? [[String: Any]], !levels.isEmpty,
                   stagesByBounds[key].map({ $0.fetchedAt <= raw.fetchedAt }) ?? true {
                    stagesByBounds[key] = Stages(
                        levels: levels, fetchedAt: raw.fetchedAt,
                        recordID: "Garmin:\(raw.dataType):\(raw.sourceCalendarDate):\(raw.fetchedAt.timeIntervalSince1970)"
                    )
                }
                guard let total = dto["sleepTimeSeconds"] as? NSNumber,
                      total.doubleValue.isFinite, total.doubleValue > 0 else { continue }
                // DTO date is the wake day; request/index dates can differ.
                let dayString = (dto["calendarDate"] as? String) ?? raw.sourceCalendarDate
                guard let date = formatter.date(from: dayString),
                      formatter.string(from: date) == dayString else { continue }
                let richness = ["sleepTimeSeconds", "deepSleepSeconds", "lightSleepSeconds",
                                "remSleepSeconds", "awakeSleepSeconds"].filter {
                    guard let value = dto[$0] as? NSNumber else { return false }
                    return value.doubleValue.isFinite && value.doubleValue >= 0
                }.count
                if let current = byDay[dayString],
                   current.fetchedAt > raw.fetchedAt ||
                    (current.fetchedAt == raw.fetchedAt && current.richness >= richness) { continue }
                byDay[dayString] = Candidate(
                    dto: dto, date: date, dateString: dayString, fetchedAt: raw.fetchedAt,
                    endpoint: raw.endpoint, requestedDate: raw.sourceCalendarDate,
                    recordID: "Garmin:\(raw.dataType):\(raw.sourceCalendarDate):\(raw.fetchedAt.timeIntervalSince1970)",
                    richness: richness
                )
            }
        }

        var output: [L2MetricRecord] = []
        for day in byDay.keys.sorted() {
            guard let candidate = byDay[day],
                  let nextDate = calendar.date(byAdding: .day, value: 1, to: candidate.date) else { continue }
            let dto = candidate.dto
            let date = candidate.date
            let fields: [(String, String, String)] = [
                ("sleep.total_seconds", "sleepTimeSeconds", "s"),
                ("sleep.deep_seconds", "deepSleepSeconds", "s"),
                ("sleep.light_seconds", "lightSleepSeconds", "s"),
                ("sleep.rem_seconds", "remSleepSeconds", "s"),
                ("sleep.awake_seconds", "awakeSleepSeconds", "s")
            ]
            var inputIDs = [candidate.recordID]
            var values: [String: Double] = [:]
            for (metricKey, jsonKey, _) in fields {
                guard let number = dto[jsonKey] as? NSNumber else { continue }
                let value = number.doubleValue
                guard value.isFinite, value >= 0 else { continue }
                values[metricKey] = value
            }
            // Use timed stages so awake periods inside 00:00–03:00 do not
            // earn timing points. A matching session can be retained in the
            // endpoint response even when the newest daily index is flattened.
            if let key = boundsKey(dto), let stages = stagesByBounds[key] {
                let parser = ISO8601DateFormatter()
                parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                func parseGMT(_ text: String) -> Date? {
                    let utc = text.hasSuffix("Z") ? text : text + "Z"
                    if let date = parser.date(from: utc) { return date }
                    let plain = ISO8601DateFormatter()
                    return plain.date(from: utc)
                }
                var intervals: [(start: Date, end: Date)] = []
                var valid = true
                for level in stages.levels {
                    guard let kind = level["activityLevel"] as? NSNumber,
                          [0.0, 1.0, 2.0, 3.0].contains(kind.doubleValue),
                          let startText = level["startGMT"] as? String,
                          let endText = level["endGMT"] as? String,
                          let start = parseGMT(startText), let end = parseGMT(endText),
                          end > start else { valid = false; break }
                    if kind.doubleValue != 3 { intervals.append((start, end)) }
                }
                if valid {
                    // Merge overlaps before summing to tolerate duplicated stages.
                    var merged: [(start: Date, end: Date)] = []
                    for interval in intervals.sorted(by: { $0.start < $1.start }) {
                        if let last = merged.last, interval.start <= last.end {
                            merged[merged.count - 1].end = max(last.end, interval.end)
                        } else { merged.append(interval) }
                    }
                    values["sleep.prime_seconds"] = min(3 * 3600, merged.reduce(0) {
                        $0 + calculatePrimeSleepTime(sleepStart: $1.start, sleepEnd: $1.end)
                    })
                    inputIDs = Array(Set(inputIDs + [stages.recordID])).sorted()
                }
            }
            if let total = values["sleep.total_seconds"] {
                let awake = values["sleep.awake_seconds"] ?? 0
                let timeInBed = total + awake
                values["sleep.time_in_bed_seconds"] = timeInBed
                values["sleep.efficiency_percent"] = timeInBed > 0 ? total / timeInBed * 100 : 0

                // Stage percentages use the sum of available sleep stages: Deep,
                // Light, REM, and any source-reported Core field.
                let stageTotal = (values["sleep.deep_seconds"] ?? 0)
                    + (values["sleep.core_seconds"] ?? 0)
                    + (values["sleep.rem_seconds"] ?? 0)
                    + (values["sleep.light_seconds"] ?? 0)
                if stageTotal > 0 {
                    if let deep = values["sleep.deep_seconds"] { values["sleep.deep_percentage"] = deep / stageTotal * 100 }
                    if let core = values["sleep.core_seconds"] { values["sleep.core_percentage"] = core / stageTotal * 100 }
                    if let light = values["sleep.light_seconds"] { values["sleep.light_percentage"] = light / stageTotal * 100 }
                    if let rem = values["sleep.rem_seconds"] { values["sleep.rem_percentage"] = rem / stageTotal * 100 }
                }
            }
            for (metricKey, value) in values.sorted(by: { $0.key < $1.key }) {
                let unit = metricKey.hasSuffix("percentage") || metricKey.hasSuffix("percent") ? "%" : "s"
                output.append(L2MetricRecord(
                    metricKey: metricKey,
                    value: value,
                    unit: unit,
                    periodStart: date,
                    periodEnd: nextDate,
                    source: "GarminConnect",
                    calculatedAt: calculatedAt,
                    inputRecordIDs: inputIDs,
                    calculationVersion: "sleep-v2",
                    metadataJSON: (try? JSONSerialization.data(withJSONObject: [
                        "endpoint": candidate.endpoint,
                        "calendarDate": candidate.dateString,
                        "requestedDate": candidate.requestedDate,
                        "sessionBoundsAvailable": false
                    ], options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) }
                ))
            }
        }
        return output
    }
}
