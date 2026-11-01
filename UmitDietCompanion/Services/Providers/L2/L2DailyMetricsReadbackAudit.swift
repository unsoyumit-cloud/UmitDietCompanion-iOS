//
// L2DailyMetricsReadbackAudit.swift
// Ümit Diet Companion — read-only audit of current-day L2 daily metric records.
//
// IMPORTANT:
// - This file does not modify HealthStore or write to SQLite.
// - It filters by periodStart within today's local calendar day, because
//   L2Repository.load(from:to:) returns records whose periods overlap the range.
// - Multiple sources remain separate; this audit never sums them.
//

import Foundation

struct L2DailyMetricsReadbackAudit {
    private let repository: L2Repository

    init(repository: L2Repository = L2Repository()) {
        self.repository = repository
    }

    func printReport(for date: Date = Date()) {
        var calendar = Calendar.autoupdatingCurrent
        calendar.timeZone = .current

        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            print("🔎 L2 daily readback audit: could not calculate day bounds")
            return
        }

        // L2Repository.load uses overlap semantics. Filter the returned rows to
        // records whose period START belongs to the requested local day.
        let records = repository.load(from: dayStart, to: dayEnd)
            .filter {
                $0.calculationVersion == L2DailyMetricsEngine.version &&
                $0.periodStart >= dayStart &&
                $0.periodStart < dayEnd
            }
            .sorted {
                if $0.metricKey != $1.metricKey { return $0.metricKey < $1.metricKey }
                if $0.source != $1.source { return $0.source < $1.source }
                return $0.periodStart < $1.periodStart
            }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        print("\n============================================")
        print("🔎 L2 DAILY METRICS READBACK AUDIT — LOCAL DAY")
        print("Date: \(formatter.string(from: dayStart))")
        print("Calculation version: \(L2DailyMetricsEngine.version)")
        print("Persisted records for this day's periodStart: \(records.count)")
        print("--------------------------------------------")

        guard !records.isEmpty else {
            print("⚠️ No daily-metric L2 records found for this local day.")
            print("============================================\n")
            return
        }

        let groups = Dictionary(grouping: records, by: \.metricKey)
        for key in groups.keys.sorted() {
            guard let metricRecords = groups[key] else { continue }
            print("\(key)")
            for record in metricRecords {
                let count = inputCount(from: record.metadataJSON)
                print("  source=\(record.source) | value=\(record.value) \(record.unit ?? "") | inputs=\(count.map { String($0) } ?? "unknown") | period=\(record.periodStart.formatted())..\(record.periodEnd.formatted())")
            }
        }

        let multiSourceKeys = groups.keys.sorted().filter { key in
            let sources = Set((groups[key] ?? []).map(\.source))
            return sources.count > 1
        }
        print("--------------------------------------------")
        if multiSourceKeys.isEmpty {
            print("✅ No multi-source conflict detected among these records.")
        } else {
            print("⚠️ Metrics with multiple source records (do not sum blindly):")
            for key in multiSourceKeys {
                let sources = Set((groups[key] ?? []).map(\.source)).sorted()
                print("  \(key): \(sources.joined(separator: " | "))")
            }
        }
        print("ℹ️ Read-only audit: source records are not summed or selected.")
        print("============================================\n")
    }

    private func inputCount(from metadataJSON: String?) -> Int? {
        guard let metadataJSON,
              let data = metadataJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object["sampleCount"] as? Int
    }
}
