//
//  L2CanonicalMetricResolver.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 25.10.2026.
//


//
//  L2CanonicalMetricResolver.swift
//  UmitDietCompanion
//
//  Resolves source-specific daily L2 records into one canonical value per
//  metric/day. Source-specific daily-metrics-v1 records are never modified.
//

import Foundation

struct L2CanonicalMetricResolver {

    static let source = "Canonical"
    static let calculationVersion = "daily-metrics-canonical-v1"
    static let inputCalculationVersion = "daily-metrics-v1"

    /// Metrics included in the first resolution pass.
    /// Add metrics only after their source coverage and units have been reviewed.
    static let supportedMetricKeys: Set<String> = [
        "activity.steps",
        "activity.distance_walking_running",
        "energy.active",
        "energy.resting"
    ]

    private let repository: L2Repository
    private let calendar: Calendar

    init(
        repository: L2Repository = L2Repository(),
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.repository = repository
        var localCalendar = calendar
        localCalendar.timeZone = TimeZone.current
        self.calendar = localCalendar
    }

    /// Prints source-by-source candidates without choosing a winner or writing data.
    /// Use this before supplying source priorities to `resolve`.
    func audit(from startDate: Date, to endDate: Date) {
        let candidates = loadCandidates(from: startDate, to: endDate)
        print("🧭 L2 canonical audit: groups=\(candidates.count), version=\(Self.inputCalculationVersion)")

        for group in candidates.sorted(by: Self.groupSort) {
            let day = Self.dayLabel(group.periodStart, calendar: calendar)
            let ordered = group.records.sorted { $0.source < $1.source }
            let sources = ordered.map {
                "source=\($0.source), value=\($0.value), unit=\($0.unit ?? "nil"), sampleCount=\(Self.sampleCount($0.metadataJSON) ?? -1), id=\($0.id.uuidString)"
            }.joined(separator: " | ")
            let status = ordered.count > 1 ? "SOURCE_CONFLICT_REQUIRES_POLICY" : "SINGLE_SOURCE"
            print("🧭 L2 canonical candidate: day=\(day), metric=\(group.metricKey), status=\(status), \(sources)")
        }
    }

    /// Creates and persists canonical records.
    ///
    /// `sourcePriorityByMetric` is intentionally explicit and metric-specific.
    /// Each array is ordered from highest to lowest priority and may contain
    /// exact source names or prefix patterns ending in `*` (e.g. `AppleHealth:*`).
    ///
    /// If a metric/day has multiple source candidates and no supplied rule matches
    /// any candidate, that group is left unresolved rather than guessing a winner.
    /// A group with exactly one source is safe to select without a priority rule.
    @discardableResult
    func resolve(
        from startDate: Date,
        to endDate: Date,
        sourcePriorityByMetric: [String: [String]] = [:]
    ) -> [L2MetricRecord] {
        let groups = loadCandidates(from: startDate, to: endDate)
        var canonicalRecords: [L2MetricRecord] = []
        var unresolvedCount = 0

        for group in groups {
            let ordered = group.records.sorted { $0.source < $1.source }
            guard let selected = selectCandidate(
                from: ordered,
                priority: sourcePriorityByMetric[group.metricKey]
            ) else {
                unresolvedCount += 1
                let sources = ordered.map { "\($0.source)=\($0.value)" }.joined(separator: ", ")
                print("⚠️ L2 canonical unresolved: day=\(Self.dayLabel(group.periodStart, calendar: calendar)), metric=\(group.metricKey), candidates=[\(sources)]")
                continue
            }

            let metadata = makeMetadata(
                group: group,
                selected: selected,
                candidates: ordered,
                priority: sourcePriorityByMetric[group.metricKey]
            )

            canonicalRecords.append(
                L2MetricRecord(
                    metricKey: selected.metricKey,
                    value: selected.value,
                    unit: selected.unit,
                    periodStart: selected.periodStart,
                    periodEnd: selected.periodEnd,
                    source: Self.source,
                    calculatedAt: Date(),
                    inputRecordIDs: selected.inputRecordIDs,
                    calculationVersion: Self.calculationVersion,
                    metadataJSON: metadata
                )
            )
        }

        guard !canonicalRecords.isEmpty else {
            print("🧭 L2 canonical resolve: written=0, unresolved=\(unresolvedCount), reason=no-resolvable-groups")
            return []
        }

        // The unique source/version pair prevents canonical rows from replacing
        // source-specific daily-metrics-v1 records in SQLite.
        repository.save(canonicalRecords)

        let readBack = repository.load(from: startDate, to: endDate).filter {
            $0.calculationVersion == Self.calculationVersion && $0.source == Self.source
        }
        let readBackIDs = Set(readBack.map(\.id))
        let missing = canonicalRecords.filter { !readBackIDs.contains($0.id) }
        let expectedIDs = Set(canonicalRecords.map(\.id))
        let extra = readBack.filter { !expectedIDs.contains($0.id) }

        print(
            "🧭 L2 canonical readback: calculated=\(canonicalRecords.count), " +
            "readBack=\(readBack.count), missing=\(missing.count), extra=\(extra.count), " +
            "unresolved=\(unresolvedCount)"
        )
        for record in missing {
            print("❌ L2 canonical readback missing: id=\(record.id.uuidString), metric=\(record.metricKey), periodStart=\(record.periodStart)")
        }
        for record in extra {
            print("ℹ️ L2 canonical readback extra: id=\(record.id.uuidString), metric=\(record.metricKey), periodStart=\(record.periodStart)")
        }

        return canonicalRecords
    }

    // MARK: - Candidate loading

    private struct CandidateGroup {
        let metricKey: String
        let periodStart: Date
        let periodEnd: Date
        let records: [L2MetricRecord]
    }

    private func loadCandidates(from startDate: Date, to endDate: Date) -> [CandidateGroup] {
        let sourceRecords = repository.load(from: startDate, to: endDate).filter { record in
            record.calculationVersion == Self.inputCalculationVersion &&
            Self.supportedMetricKeys.contains(record.metricKey) &&
            record.source != Self.source &&
            record.periodEnd > record.periodStart &&
            record.value.isFinite
        }

        // Daily-metrics-v1 records use local-day bounds. Restrict this resolver to
        // those records so workout/session intervals cannot enter daily resolution.
        let dailyRecords = sourceRecords.filter { record in
            let start = calendar.startOfDay(for: record.periodStart)
            guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return false }
            return abs(record.periodStart.timeIntervalSince(start)) < 1 &&
                abs(record.periodEnd.timeIntervalSince(end)) < 1
        }

        struct GroupKey: Hashable {
            let metricKey: String
            let start: TimeInterval
            let end: TimeInterval
        }
        let grouped = Dictionary(grouping: dailyRecords) { record in
            GroupKey(
                metricKey: record.metricKey,
                start: record.periodStart.timeIntervalSince1970,
                end: record.periodEnd.timeIntervalSince1970
            )
        }

        return grouped.map { key, records in
            // If the database contains duplicate rows from the same source for a
            // metric/day, retain the most recently calculated row for that source.
            let bySource = Dictionary(grouping: records, by: \.source)
            let onePerSource = bySource.values.compactMap { sourceRows in
                sourceRows.max { $0.calculatedAt < $1.calculatedAt }
            }
            return CandidateGroup(
                metricKey: key.metricKey,
                periodStart: Date(timeIntervalSince1970: key.start),
                periodEnd: Date(timeIntervalSince1970: key.end),
                records: onePerSource
            )
        }
    }

    // MARK: - Selection policy

    private func selectCandidate(
        from candidates: [L2MetricRecord],
        priority: [String]?
    ) -> L2MetricRecord? {
        guard !candidates.isEmpty else { return nil }
        if candidates.count == 1 { return candidates[0] }
        guard let priority, !priority.isEmpty else { return nil }

        for rule in priority {
            if let match = candidates.first(where: { Self.source($0.source, matches: rule) }) {
                return match
            }
        }
        // A configured policy that does not match the actual source names is
        // treated as unresolved. It must not silently fall back to an arbitrary row.
        return nil
    }

    private static func source(_ source: String, matches rule: String) -> Bool {
        if rule.hasSuffix("*") {
            return source.hasPrefix(String(rule.dropLast()))
        }
        return source == rule
    }

    // MARK: - Metadata and diagnostics

    private func makeMetadata(
        group: CandidateGroup,
        selected: L2MetricRecord,
        candidates: [L2MetricRecord],
        priority: [String]?
    ) -> String? {
        let candidateDetails: [[String: Any]] = candidates.map { record in
            [
                "id": record.id.uuidString,
                "source": record.source,
                "value": record.value,
                "unit": record.unit as Any? ?? NSNull(),
                "sampleCount": Self.sampleCount(record.metadataJSON) as Any? ?? NSNull(),
                "inputRecordCount": record.inputRecordIDs.count,
                "calculationVersion": record.calculationVersion
            ]
        }
        let object: [String: Any] = [
            "resolverVersion": Self.calculationVersion,
            "selectionMethod": candidates.count == 1 ? "only-source-available" : "explicit-metric-source-priority",
            "selectedSource": selected.source,
            "selectedSourceRecordID": selected.id.uuidString,
            "candidateCount": candidates.count,
            "sourcePriority": priority ?? [],
            "metricKey": group.metricKey,
            "day": Self.dayLabel(group.periodStart, calendar: calendar),
            "candidates": candidateDetails
        ]
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            print("⚠️ L2 canonical metadata serialization failed for metric=\(group.metricKey)")
            return nil
        }
        return json
    }

    private static func sampleCount(_ metadataJSON: String?) -> Int? {
        guard let metadataJSON,
              let data = metadataJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object["sampleCount"] as? Int
    }

    private static func dayLabel(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func groupSort(_ lhs: CandidateGroup, _ rhs: CandidateGroup) -> Bool {
        if lhs.periodStart != rhs.periodStart { return lhs.periodStart < rhs.periodStart }
        return lhs.metricKey < rhs.metricKey
    }
}
