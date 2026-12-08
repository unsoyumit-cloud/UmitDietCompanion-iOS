//
//  L2NightMetricsEngine.swift
//  UmitDietCompanion
//
//  Builds persisted nightly vital summaries and timestamped hourly readings
//  from source-faithful L1 records.
//

import Foundation

struct L2NightMetricsEngine {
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
        processBatch(from: startDate, to: endDate) ?? []
    }

    func processBatch(from startDate: Date, to endDate: Date) -> [L2MetricRecord]? {
        guard startDate < endDate else { return nil }
        let inputs = l1Repository.loadAppleHealthRecords(from: startDate, to: endDate)
        let now = Date()
        var records = processApple(samples: inputs.samples, calculatedAt: now)
        records.append(contentsOf: processGarmin(from: startDate, to: endDate, calculatedAt: now))
        guard l2Repository.save(records) else { return nil }
        return records
    }

    static let calculationVersion = "night-metrics-v1"

    private struct Session {
        let start: Date
        let end: Date
        let sourceID: String
    }

    private struct Reading {
        let date: Date
        let value: Double
        let id: String
        let minimumEligible: Bool
    }

    private let rawTypes: [(metric: String, rawType: String, unit: String)] = [
        ("heartRate", "HKQuantityTypeIdentifierHeartRate", "bpm"),
        ("hrv", "HKQuantityTypeIdentifierHeartRateVariabilitySDNN", "ms"),
        ("spo2", "HKQuantityTypeIdentifierOxygenSaturation", "%"),
        ("respiratoryRate", "HKQuantityTypeIdentifierRespiratoryRate", "br/min")
    ]

    private func processApple(samples: [ActivityRawSample], calculatedAt: Date) -> [L2MetricRecord] {
        let sessions = makeSessions(from: samples)
        var output: [L2MetricRecord] = []
        for session in sessions {
            for definition in rawTypes {
                let readings = samples.compactMap { sample -> Reading? in
                    guard sample.metricType == definition.rawType,
                          sourceID(for: sample) == session.sourceID,
                          let value = sample.value, value.isFinite, value > 0,
                          sample.startDate < session.end, sample.endDate > session.start else { return nil }
                    return Reading(date: sample.startDate, value: value, id: sample.id.uuidString, minimumEligible: true)
                }
                output.append(contentsOf: makeRecords(
                    metric: definition.metric,
                    unit: definition.unit,
                    readings: readings,
                    sessionStart: session.start,
                    sessionEnd: session.end,
                    source: "AppleHealth:\(session.sourceID)",
                    calculatedAt: calculatedAt
                ))
            }
        }
        return output
    }

    private func makeSessions(from samples: [ActivityRawSample]) -> [Session] {
        let sleep = samples.filter {
            $0.metricType == "HKCategoryTypeIdentifierSleepAnalysis" &&
            [3, 4, 5, 6].contains(Int($0.value ?? -1)) && $0.startDate < $0.endDate
        }
        let groups = Dictionary(grouping: sleep, by: sourceID(for:))
        var result: [Session] = []
        for (source, values) in groups {
            let sorted = values.sorted { $0.startDate < $1.startDate }
            var current: [ActivityRawSample] = []
            var end: Date?
            for sample in sorted {
                if let end, sample.startDate.timeIntervalSince(end) > 4 * 60 * 60, !current.isEmpty {
                    if let start = current.map(\.startDate).min(), let last = current.map(\.endDate).max() {
                        result.append(Session(start: start, end: last, sourceID: source))
                    }
                    current.removeAll(keepingCapacity: true)
                }
                current.append(sample)
                end = max(end ?? sample.endDate, sample.endDate)
            }
            if let start = current.map(\.startDate).min(), let last = current.map(\.endDate).max() {
                result.append(Session(start: start, end: last, sourceID: source))
            }
        }
        return result.filter { $0.start < $0.end }
    }

    private func makeRecords(
        metric: String,
        unit: String,
        readings: [Reading],
        sessionStart: Date,
        sessionEnd: Date,
        source: String,
        calculatedAt: Date,
        includeSummary: Bool = true
    ) -> [L2MetricRecord] {
        guard !readings.isEmpty else { return [] }
        let ordered = readings.sorted { $0.date < $1.date }
        let ids = ordered.map(\.id)
        var output: [L2MetricRecord] = []
        let base = "night.\(metric)"
        let eligibleMinimum = ordered.filter(\.minimumEligible).map(\.value).min()
        if includeSummary {
            if let eligibleMinimum {
                output.append(record(
                    key: "\(base).minimum", value: eligibleMinimum, unit: unit,
                    start: sessionStart, end: sessionEnd, source: source, ids: ids,
                    count: ordered.count, aggregation: "minimum", calculatedAt: calculatedAt
                ))
            }
            output.append(record(
                key: "\(base).average", value: ordered.map(\.value).reduce(0, +) / Double(ordered.count), unit: unit,
                start: sessionStart, end: sessionEnd, source: source, ids: ids,
                count: ordered.count, aggregation: "average", calculatedAt: calculatedAt
            ))
            output.append(record(
                key: "\(base).maximum", value: ordered.map(\.value).max()!, unit: unit,
                start: sessionStart, end: sessionEnd, source: source, ids: ids,
                count: ordered.count, aggregation: "maximum", calculatedAt: calculatedAt
            ))
        }

        let calendar = Calendar.autoupdatingCurrent
        let hourly = Dictionary(grouping: ordered) {
            calendar.dateInterval(of: .hour, for: $0.date)?.start ?? $0.date
        }
        for hour in hourly.keys.sorted() {
            guard let group = hourly[hour], !group.isEmpty,
                  let hourEnd = calendar.date(byAdding: .hour, value: 1, to: hour) else { continue }
            let values = group.map(\.value)
            let hourIDs = group.map(\.id)
            if let minimum = group.filter(\.minimumEligible).map(\.value).min() {
                output.append(record(
                    key: "\(base).hourly.minimum", value: minimum, unit: unit,
                    start: hour, end: hourEnd, source: source, ids: hourIDs,
                    count: group.count, aggregation: "minimum", calculatedAt: calculatedAt
                ))
            }
            output.append(record(
                key: "\(base).hourly.average", value: values.reduce(0, +) / Double(values.count), unit: unit,
                start: hour, end: hourEnd, source: source, ids: hourIDs,
                count: group.count, aggregation: "average", calculatedAt: calculatedAt
            ))
        }
        return output
    }

    private func processGarmin(from startDate: Date, to endDate: Date, calculatedAt: Date) -> [L2MetricRecord] {
        var calendar = Calendar.autoupdatingCurrent
        calendar.timeZone = TimeZone.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        let dateStart = calendar.startOfDay(for: startDate)
        let lastDate = calendar.startOfDay(for: endDate.addingTimeInterval(-0.001))
        guard dateStart <= lastDate else { return [] }
        let sleepRows = l1Repository.loadPersistedSleepRecords(
            appleHealthFrom: startDate,
            appleHealthTo: endDate,
            garminStartDate: formatter.string(from: dateStart),
            garminEndDate: formatter.string(from: lastDate)
        ).garmin.dailyRecords
        let accountIDsByLastSeen = Dictionary(grouping: sleepRows) {
            URL(fileURLWithPath: $0.endpoint).lastPathComponent
        }
        let accountIDs = accountIDsByLastSeen.sorted {
            ($0.value.map(\.fetchedAt).max() ?? .distantPast) >
            ($1.value.map(\.fetchedAt).max() ?? .distantPast)
        }.prefix(1).map(\.key)

        var rowsByDay: [String: [String: Any]] = [:]
        var sourceIDsByDay: [String: [String]] = [:]
        var richnessByDay: [String: Int] = [:]
        var fetchedAtByDay: [String: Date] = [:]
        for row in sleepRows {
            guard let data = row.rawJSON.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let dto = (root["dailySleepDTO"] as? [String: Any])
                ?? (root["dailySleepDTO"] as? [[String: Any]])?.first
                ?? root
            // Garmin's sleep endpoint can be requested for one date while its
            // response describes the following morning's sleep. `sourceCalendarDate`
            // is the request/index date; the DTO calendarDate identifies the
            // night that its summary belongs to.
            let summaryDay = (dto["calendarDate"] as? String).flatMap { value -> String? in
                value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil ? nil : value
            } ?? row.sourceCalendarDate
            let valueKeys = [
                "avgHeartRate", "avgOvernightHrv", "averageSpO2Value", "avgSleepSpO2",
                "lowestSpO2Value", "averageRespirationValue", "avgSleepRespirationValue",
                "lowestRespirationValue", "sleepTimeSeconds", "deepSleepSeconds",
                "lightSleepSeconds", "remSleepSeconds", "awakeSleepSeconds"
            ]
            let richness = valueKeys.reduce(into: 0) { count, field in
                if number(dto, keys: [field]) != nil { count += 1 }
            }
            let shouldReplace = richness > (richnessByDay[summaryDay] ?? -1)
                || (richness == richnessByDay[summaryDay] && row.fetchedAt >= (fetchedAtByDay[summaryDay] ?? .distantPast))
            guard shouldReplace else { continue }
            rowsByDay[summaryDay] = dto
            richnessByDay[summaryDay] = richness
            fetchedAtByDay[summaryDay] = row.fetchedAt
            sourceIDsByDay[summaryDay] = [
                "GarminRaw|\(row.endpoint)|\(row.sourceCalendarDate)|\(row.fetchedAt.timeIntervalSince1970)"
            ]
        }

        let fields: [(metric: String, averageKeys: [String], minimumKeys: [String], unit: String)] = [
            ("heartRate", ["avgHeartRate"], [], "bpm"),
            ("hrv", ["lastNightAvg", "avgOvernightHrv"], [], "ms"),
            ("spo2", ["averageSpO2Value", "avgSleepSpO2", "averageSpO2"], ["lowestSpO2Value", "lowestSpO2"], "%"),
            ("respiratoryRate", ["averageRespirationValue", "avgSleepRespirationValue"], ["lowestRespirationValue"], "br/min")
        ]
        var output: [L2MetricRecord] = []
        var day = dateStart
        while day <= lastDate {
            let key = formatter.string(from: day)
            let dto = rowsByDay[key] ?? [:]
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            let startCandidate = dateValue(dto["sleepStartTimestampGMT"])
            let endCandidate = dateValue(dto["sleepEndTimestampGMT"])
            let hasSessionBounds = startCandidate != nil && endCandidate != nil && endCandidate! > startCandidate!
            let start = hasSessionBounds ? startCandidate! : day
            let end = hasSessionBounds ? endCandidate! : nextDay
            for field in fields {
                let average = number(dto, keys: field.averageKeys)
                let minimum = number(dto, keys: field.minimumKeys)
                guard average != nil || minimum != nil else { continue }
                if let average {
                    output.append(record(key: "night.\(field.metric).average", value: average, unit: field.unit,
                                         start: start, end: end, source: "GarminConnect", ids: sourceIDsByDay[key] ?? [], count: 1,
                                         aggregation: "source-nightly-summary", calculatedAt: calculatedAt,
                                         metadata: ["calendarDate": key, "timestamped": false]))
                }
                if let minimum {
                    output.append(record(key: "night.\(field.metric).minimum", value: minimum, unit: field.unit,
                                         start: start, end: end, source: "GarminConnect", ids: sourceIDsByDay[key] ?? [], count: 1,
                                         aggregation: "source-nightly-summary", calculatedAt: calculatedAt,
                                         metadata: ["calendarDate": key, "timestamped": false]))
                }
            }

            var seriesToRead = [
                (metric: "spo2", endpoint: "/wellness-service/wellness/daily/spo2acclimation/\(key)"),
                (metric: "respiratoryRate", endpoint: "/wellness-service/wellness/daily/respiration/\(key)")
            ]
            seriesToRead.append(contentsOf: accountIDs.map {
                (metric: "heartRate", endpoint: "/wellness-service/wellness/dailyHeartRate/\($0)")
            })
            for series in seriesToRead {
                guard hasSessionBounds else { continue }
                for row in l1Repository.loadGarminDailyRecords(
                    dataType: series.endpoint,
                    startDate: key,
                    endDate: key
                ) {
                    // Garmin stores nightly SpO₂/respiration summaries on the
                    // wellness endpoint, separately from dailySleepDTO. Keep
                    // those source summaries as nightly L2 records so the
                    // headline cards and period charts read the same dataset.
                    if series.metric == "spo2" || series.metric == "respiratoryRate",
                       let summary = garminNightSummary(
                            row.rawJSON,
                            metric: series.metric,
                            fallbackStart: start,
                            fallbackEnd: end
                       ) {
                        let existingAverage = number(dto, keys: series.metric == "spo2"
                            ? ["avgSleepSpO2", "averageSpO2Value", "averageSpO2"]
                            : ["avgSleepRespirationValue", "averageRespirationValue"])
                        let existingMinimum = number(dto, keys: series.metric == "spo2"
                            ? ["lowestSpO2Value", "lowestSpO2"]
                            : ["lowestRespirationValue"])
                        let rawID = "GarminRaw|\(row.endpoint)|\(row.sourceCalendarDate)|\(row.fetchedAt.timeIntervalSince1970)"
                        if existingAverage == nil, let average = summary.average {
                            output.append(record(
                                key: "night.\(series.metric).average", value: average,
                                unit: series.metric == "spo2" ? "%" : "br/min",
                                start: start, end: end, source: "GarminConnect", ids: [rawID], count: 1,
                                aggregation: "source-nightly-summary", calculatedAt: calculatedAt,
                                metadata: ["calendarDate": key, "timestamped": false]
                            ))
                        }
                        if existingMinimum == nil, let minimum = summary.minimum {
                            output.append(record(
                                key: "night.\(series.metric).minimum", value: minimum,
                                unit: series.metric == "spo2" ? "%" : "br/min",
                                start: start, end: end, source: "GarminConnect", ids: [rawID], count: 1,
                                aggregation: "source-nightly-summary", calculatedAt: calculatedAt,
                                metadata: ["calendarDate": key, "timestamped": false]
                            ))
                        }
                    }
                    let readings = timedGarminReadings(
                        row.rawJSON,
                        metric: series.metric,
                        recordID: "\(row.endpoint)|\(row.sourceCalendarDate)|\(row.fetchedAt.timeIntervalSince1970)"
                    ).filter { $0.date >= start && $0.date < end }
                    let unit: String
                    switch series.metric {
                    case "heartRate": unit = "bpm"
                    case "spo2": unit = "%"
                    default: unit = "br/min"
                    }
                    let eligibleReadings = readings.filter(\.minimumEligible)
                    let sourceIDs = Array(Set(readings.map(\.id))).sorted()
                    let summaryMinimumExists: Bool
                    switch series.metric {
                    case "heartRate": summaryMinimumExists = false
                    case "spo2": summaryMinimumExists = number(dto, keys: ["lowestSpO2Value", "lowestSpO2"]) != nil
                    default: summaryMinimumExists = number(dto, keys: ["lowestRespirationValue"]) != nil
                    }
                    if !summaryMinimumExists, let measuredMinimum = eligibleReadings.map(\.value).min() {
                        output.append(record(
                            key: "night.\(series.metric).minimum", value: measuredMinimum, unit: unit,
                            start: start, end: end, source: "GarminConnect", ids: sourceIDs,
                            count: eligibleReadings.count, aggregation: "minimum-of-timestamped-night-readings",
                            calculatedAt: calculatedAt, metadata: ["calendarDate": key, "timestamped": true]
                        ))
                    }
                    if series.metric == "heartRate", let measuredMaximum = readings.map(\.value).max() {
                        output.append(record(
                            key: "night.heartRate.maximum", value: measuredMaximum, unit: unit,
                            start: start, end: end, source: "GarminConnect", ids: sourceIDs,
                            count: readings.count, aggregation: "maximum-of-timestamped-night-readings",
                            calculatedAt: calculatedAt, metadata: ["calendarDate": key, "timestamped": true]
                        ))
                    }
                    output.append(contentsOf: makeRecords(
                        metric: series.metric,
                        unit: unit,
                        readings: readings,
                        sessionStart: start,
                        sessionEnd: end,
                        source: "GarminConnect",
                        calculatedAt: calculatedAt,
                        includeSummary: false
                    ))
                }
            }

            // Garmin's HRV endpoint carries lastNightAvg in hrvSummary; its
            // official payload does not expose a nightly minimum series.
            let hrvEndpoint = "/hrv-service/hrv/\(key)"
            for row in l1Repository.loadGarminDailyRecords(
                dataType: hrvEndpoint,
                startDate: key,
                endDate: key
            ) {
                guard let data = row.rawJSON.data(using: .utf8),
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                let hrvDTO = root["hrvSummary"] as? [String: Any] ?? root
                guard let average = number(hrvDTO, keys: ["lastNightAvg", "avgOvernightHrv"]) else { continue }
                output.append(record(
                    key: "night.hrv.average", value: average, unit: "ms",
                    start: start, end: end, source: "GarminConnect",
                    ids: ["GarminRaw|\(row.endpoint)|\(row.sourceCalendarDate)|\(row.fetchedAt.timeIntervalSince1970)"], count: 1,
                    aggregation: "source-nightly-summary", calculatedAt: calculatedAt,
                    metadata: ["calendarDate": key, "timestamped": false]
                ))
            }
            day = nextDay
        }
        return output
    }

    private func number(_ object: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            guard let number = object[key] as? NSNumber else { continue }
            let value = number.doubleValue
            if value.isFinite, value > 0 { return value }
        }
        return nil
    }

    private func garminNightSummary(
        _ rawJSON: String,
        metric: String,
        fallbackStart: Date,
        fallbackEnd: Date
    ) -> (average: Double?, minimum: Double?)? {
        guard let data = rawJSON.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let averageKeys = metric == "spo2"
            ? ["avgSleepSpO2", "averageSpO2Value", "averageSpO2"]
            : ["avgSleepRespirationValue", "averageRespirationValue"]
        let minimumKeys = metric == "spo2"
            ? ["lowestSpO2Value", "lowestSpO2"]
            : ["lowestRespirationValue"]
        let average = number(root, keys: averageKeys)
        let minimum = number(root, keys: minimumKeys)
        guard average != nil || minimum != nil else { return nil }

        // The endpoint summary can describe the sleep ending on this date.
        // If Garmin supplies bounds, require overlap with the sleep session;
        // otherwise its date-keyed nightly aggregate is still valid as a
        // nightly summary (but never as fabricated hourly data).
        let summaryStart = dateValue(root["startTimestampGMT"] ?? root["startTimeGMT"])
        let summaryEnd = dateValue(root["endTimestampGMT"] ?? root["endTimeGMT"])
        if let summaryStart, let summaryEnd, summaryEnd > summaryStart,
           (summaryEnd <= fallbackStart || summaryStart >= fallbackEnd) {
            return nil
        }
        return (average, minimum)
    }

    private func dateValue(_ value: Any?) -> Date? {
        if let number = value as? NSNumber {
            let timestamp = number.doubleValue
            guard timestamp.isFinite else { return nil }
            return Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp)
        }
        guard let string = value as? String else { return nil }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: string) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS"
        return formatter.date(from: string)
    }

    private func timedGarminReadings(_ rawJSON: String, metric: String, recordID: String) -> [Reading] {
        guard let data = rawJSON.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let seriesKeys: Set<String>
        let valueKeys: [String]
        switch metric {
        case "heartRate":
            seriesKeys = ["heartRateValues"]
            valueKeys = ["heartrate", "heartRate", "value"]
        case "spo2":
            seriesKeys = ["spO2HourlyAverages", "spo2HourlyAverages", "spO2SingleValues"]
            valueKeys = ["value", "spo2", "spO2", "spo2Value", "average", "averageSpO2", "spO2Average"]
        default:
            seriesKeys = ["respirationValuesArray"]
            valueKeys = ["value", "respiration", "respirationValue", "averageRespirationValue"]
        }
        let timeKeys = ["timestamp", "timestampGMT", "startTimeGMT", "startGMT", "startTimestampGMT", "measurementTime", "time"]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        let isoFormatter = ISO8601DateFormatter()
        var result: [Reading] = []

        func date(_ value: Any?) -> Date? {
            if let number = value as? NSNumber {
                let raw = number.doubleValue
                guard raw.isFinite else { return nil }
                return Date(timeIntervalSince1970: raw > 10_000_000_000 ? raw / 1000 : raw)
            }
            guard let string = value as? String else { return nil }
            return isoFormatter.date(from: string) ?? formatter.date(from: string)
        }

        func number(_ value: Any?) -> Double? {
            guard let value = value as? NSNumber else { return nil }
            let number = value.doubleValue
            return number.isFinite && number > 0 ? number : nil
        }

        func collect(_ item: Any, minimumEligible: Bool) {
            if let array = item as? [Any] {
                if array.count >= 2, let timestamp = date(array[0]), let value = number(array[1]) {
                    if minimumEligible, array.count >= 3,
                       let plottable = array[2] as? NSNumber, plottable.doubleValue == 0 { return }
                    result.append(Reading(date: timestamp, value: value, id: "\(recordID)|\(result.count)", minimumEligible: minimumEligible))
                    return
                }
                array.forEach { collect($0, minimumEligible: minimumEligible) }
                return
            }
            guard let object = item as? [String: Any] else { return }
            if let timestamp = timeKeys.compactMap({ date(object[$0]) }).first,
               let value = valueKeys.compactMap({ number(object[$0]) }).first {
                result.append(Reading(date: timestamp, value: value, id: "\(recordID)|\(result.count)", minimumEligible: minimumEligible))
            } else {
                object.values.forEach { collect($0, minimumEligible: minimumEligible) }
            }
        }

        func visit(_ item: Any) {
            if let object = item as? [String: Any] {
                for (key, value) in object {
                    if seriesKeys.contains(key) {
                        let isSingleSpO2 = key == "spO2SingleValues"
                        collect(value, minimumEligible: metric != "spo2" || isSingleSpO2)
                    } else {
                        visit(value)
                    }
                }
            } else if let array = item as? [Any] {
                array.forEach(visit)
            }
        }
        visit(root)
        return result
    }

    private func sourceID(for sample: ActivityRawSample) -> String {
        sample.sourceBundleIdentifier ?? sample.sourceName ?? "unknown"
    }

    private func record(
        key: String, value: Double, unit: String, start: Date, end: Date,
        source: String, ids: [String], count: Int, aggregation: String,
        calculatedAt: Date, metadata: [String: Any] = [:]
    ) -> L2MetricRecord {
        var details = metadata
        details["aggregation"] = aggregation
        details["sampleCount"] = count
        let data = try? JSONSerialization.data(withJSONObject: details, options: [.sortedKeys])
        return L2MetricRecord(
            metricKey: key, value: value, unit: unit, periodStart: start, periodEnd: end,
            source: source, calculatedAt: calculatedAt, inputRecordIDs: ids,
            calculationVersion: Self.calculationVersion,
            metadataJSON: data.flatMap { String(data: $0, encoding: .utf8) }
        )
    }
}
