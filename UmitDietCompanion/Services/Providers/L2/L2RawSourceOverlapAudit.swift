//
// L2RawSourceOverlapAudit.swift
// Ümit Diet Companion — read-only diagnostic for L1 → L2 source reconciliation.
//
// This audit does not write SQLite, change source data, or alter HealthStore.
// It exposes samples that may be duplicated/overlapping within a source or
// across sources before a canonical daily aggregation strategy is selected.
//

import Foundation

struct L2RawSourceOverlapAudit {
    private let l1Repository: L1Repository

    init(l1Repository: L1Repository = L1Repository()) {
        self.l1Repository = l1Repository
    }

    func printReport(for date: Date = Date()) {
        let calendar = Calendar.autoupdatingCurrent
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            print("🔎 L2 RAW SOURCE OVERLAP AUDIT: could not calculate day range")
            return
        }

        let result = l1Repository.loadAppleHealthRecords(from: dayStart, to: dayEnd)
        let metricNames: [(String, String)] = [
            ("HKQuantityTypeIdentifierStepCount", "activity.steps"),
            ("HKQuantityTypeIdentifierDistanceWalkingRunning", "activity.distance_walking_running"),
            ("HKQuantityTypeIdentifierActiveEnergyBurned", "energy.active"),
            ("HKQuantityTypeIdentifierBasalEnergyBurned", "energy.resting")
        ]
        let targetTypes = Set(metricNames.map(\.0))
        let samples = result.samples.filter {
            targetTypes.contains($0.metricType) &&
            $0.value?.isFinite == true &&
            $0.startDate < dayEnd &&
            $0.endDate > dayStart
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm:ss"

        print("")
        print("================================================")
        print("🔎 L2 RAW SOURCE OVERLAP AUDIT — LOCAL DAY")
        print("Date: \(dayStart.formatted(date: .numeric, time: .omitted))")
        print("Window: \(dayStart) → \(dayEnd)")
        print("Read-only: no SQLite writes, no HealthStore changes")
        print("================================================")

        for (type, key) in metricNames {
            let metricSamples = samples.filter { $0.metricType == type }
            guard !metricSamples.isEmpty else {
                print("\n\(key): no persisted raw samples in this window")
                continue
            }

            let groups = Dictionary(grouping: metricSamples) { sample in
                sample.sourceBundleIdentifier ?? sample.sourceName ?? "unknown"
            }

            print("\n--- \(key) [\(type)] ---")
            for source in groups.keys.sorted() {
                let group = (groups[source] ?? []).sorted { $0.startDate < $1.startDate }
                let total = group.compactMap(\.value).reduce(0, +)
                print("SOURCE: \(source)")
                print("  count=\(group.count), naiveSum=\(total), firstStart=\(group.first.map { formatter.string(from: $0.startDate) } ?? "-"), lastEnd=\(group.map(\.endDate).max().map { formatter.string(from: $0) } ?? "-")")

                // Long interval samples are especially important: a daily summary
                // can overlap granular samples and must not be blindly added.
                let longIntervals = group.filter { $0.endDate.timeIntervalSince($0.startDate) >= 30 * 60 }
                if !longIntervals.isEmpty {
                    print("  LONG INTERVAL SAMPLES (>=30 min): \(longIntervals.count)")
                    for sample in longIntervals.prefix(20) {
                        print("    value=\(sample.value ?? .nan) \(sample.unit ?? "") interval=\(formatter.string(from: sample.startDate))-\(formatter.string(from: sample.endDate)) id=\(sample.id.uuidString)")
                    }
                }

                // Show interval overlaps inside this source. A positive result
                // is a warning to investigate, not proof that the records duplicate.
                var overlapCount = 0
                if group.count > 1 {
                    for i in 0..<(group.count - 1) {
                        for j in (i + 1)..<group.count {
                            if group[j].startDate >= group[i].endDate { break }
                            if group[i].startDate < group[j].endDate &&
                               group[j].startDate < group[i].endDate {
                                overlapCount += 1
                                if overlapCount <= 12 {
                                    print("  OVERLAP \(overlapCount): \(formatter.string(from: group[i].startDate))-\(formatter.string(from: group[i].endDate)) value=\(group[i].value ?? .nan)  <>  \(formatter.string(from: group[j].startDate))-\(formatter.string(from: group[j].endDate)) value=\(group[j].value ?? .nan)")
                                }
                            }
                        }
                    }
                }
                print("  overlappingPairs=\(overlapCount)")
            }

            // Compare intervals across distinct sources. The previous report only
            // checked overlap pairs within each source; this block checks cross-source
            // overlap and reports intersecting intervals without assuming duplication.
            let sourceNames = groups.keys.sorted()
            if sourceNames.count > 1 {
                print("  CROSS-SOURCE INTERVAL CHECK:")
                var crossOverlapCount = 0
                for leftIndex in 0..<(sourceNames.count - 1) {
                    for rightIndex in (leftIndex + 1)..<sourceNames.count {
                        let leftSource = sourceNames[leftIndex]
                        let rightSource = sourceNames[rightIndex]
                        let leftGroup = groups[leftSource] ?? []
                        let rightGroup = groups[rightSource] ?? []
                        var pairCount = 0
                        var overlapSeconds = 0.0

                        for left in leftGroup {
                            for right in rightGroup {
                                let overlapStart = max(left.startDate, right.startDate)
                                let overlapEnd = min(left.endDate, right.endDate)
                                if overlapStart < overlapEnd {
                                    pairCount += 1
                                    crossOverlapCount += 1
                                    overlapSeconds += overlapEnd.timeIntervalSince(overlapStart)
                                    if pairCount <= 8 {
                                        print("    CROSS OVERLAP: \(leftSource) [\(formatter.string(from: left.startDate))-\(formatter.string(from: left.endDate)), value=\(left.value ?? .nan)] <> \(rightSource) [\(formatter.string(from: right.startDate))-\(formatter.string(from: right.endDate)), value=\(right.value ?? .nan)]")
                                    }
                                }
                            }
                        }

                        print("    pair=\(leftSource) <> \(rightSource): overlappingPairs=\(pairCount), summedIntersectionDuration=\(Int(overlapSeconds))s")
                    }
                }
                print("  crossSourceOverlappingPairsTotal=\(crossOverlapCount)")
            }
        }

        print("\nNOTE: naiveSum is diagnostic only. Interval overlap is evidence for review, not proof of duplicate values.")
        print("================================================")
        print("================================================")
    }
}
