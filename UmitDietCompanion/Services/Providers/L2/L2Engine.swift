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
        let records = l1Repository.loadPersistedSleepRecords(
            appleHealthFrom: request.startDate,
            appleHealthTo: request.endDate,
            garminStartDate: request.garminStartDate,
            garminEndDate: request.garminEndDate
        )
        let calculatedAt = Date()
        var results = calculateAppleSleep(
            records.appleHealth.samples,
            calculatedAt: calculatedAt
        )
        results.append(contentsOf: calculateGarminSleep(
            records.garmin,
            calculatedAt: calculatedAt
        ))
        persist(results)

        let persisted = loadResults(from: request.startDate, to: request.endDate)
        let readBackCount = persisted.filter { $0.calculationVersion == "sleep-v2" }.count
        print("🧮 L2 sleep processing: calculated=\(results.count), readBack=\(readBackCount)")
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
                && $0.value != nil
                && $0.startDate < $0.endDate
        }
        guard !sleepSamples.isEmpty else { return [] }

        // Keep providers/apps separate and split long gaps into separate sessions.
        let sourceGroups = Dictionary(grouping: sleepSamples) {
            $0.sourceBundleIdentifier ?? $0.sourceName ?? "unknown"
        }
        var output: [L2MetricRecord] = []

        for (sourceID, sourceSamples) in sourceGroups {
            let sorted = sourceSamples.sorted {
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
                    inputIDs.append(sample.id.uuidString)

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
        // Daily index rows are preferred because they carry an explicit source date;
        // fall back to untouched endpoint responses when no daily rows are present.
        let dailyDates = Set(records.dailyRecords.map(\.sourceCalendarDate))
        let responseFallbacks = records.responses
            .filter { !dailyDates.contains($0.calendarDate) }
            .map {
                (dataType: $0.dataType, endpoint: $0.endpoint, calendarDate: $0.calendarDate,
                 fetchedAt: $0.fetchedAt, sourceCalendarDate: $0.calendarDate, rawJSON: $0.rawJSON)
            }
        let rawRecords = records.dailyRecords + responseFallbacks

        var output: [L2MetricRecord] = []
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"

        for raw in rawRecords {
            guard let jsonData = raw.rawJSON.data(using: .utf8),
                  let root = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any],
                  let dto = (root["dailySleepDTO"] as? [String: Any]) ?? ((root["dailySleepDTO"] as? [[String: Any]])?.first),
                  let date = formatter.date(from: raw.sourceCalendarDate) ?? formatter.date(from: raw.calendarDate),
                  let nextDate = Calendar.current.date(byAdding: .day, value: 1, to: date) else { continue }

            let fields: [(String, String, String)] = [
                ("sleep.total_seconds", "sleepTimeSeconds", "s"),
                ("sleep.deep_seconds", "deepSleepSeconds", "s"),
                ("sleep.light_seconds", "lightSleepSeconds", "s"),
                ("sleep.rem_seconds", "remSleepSeconds", "s"),
                ("sleep.awake_seconds", "awakeSleepSeconds", "s")
            ]
            let recordID = "Garmin:\(raw.dataType):\(raw.sourceCalendarDate):\(raw.fetchedAt.timeIntervalSince1970)"
            var values: [String: Double] = [:]
            for (metricKey, jsonKey, _) in fields {
                guard let number = dto[jsonKey] as? NSNumber else { continue }
                let value = number.doubleValue
                guard value.isFinite, value >= 0 else { continue }
                values[metricKey] = value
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
                    inputRecordIDs: [recordID],
                    calculationVersion: "sleep-v2",
                    metadataJSON: "{\"endpoint\":\"\(raw.endpoint)\",\"calendarDate\":\"\(raw.sourceCalendarDate)\",\"sessionBoundsAvailable\":false}"
                ))
            }
        }
        return output
    }
}
