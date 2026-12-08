//
//  L2NightMetricSummary.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 1.11.2026.
//


//
//  L2NightMetricsReadModel.swift
//  UmitDietCompanion
//

import Foundation

struct L2NightMetricSummary {
    let minimum: Double?
    let average: Double?
    let maximum: Double?
    let source: String
    let periodStart: Date
    let periodEnd: Date
}

extension L2Repository {
    /// Reads one source/session's persisted nightly values. Apple Health is
    /// preferred when both providers have a session for the requested day.
    func loadNightMetricSummary(metricKey: String, for date: Date) -> L2NightMetricSummary? {
        let calendar = Calendar.autoupdatingCurrent
        let day = calendar.startOfDay(for: date)
        guard let followingDay = calendar.date(byAdding: .day, value: 1, to: day),
              let queryStart = calendar.date(byAdding: .hour, value: -36, to: day) else { return nil }
        let rows = load(from: queryStart, to: followingDay).filter {
            $0.calculationVersion == L2NightMetricsEngine.calculationVersion &&
            ["night.\(metricKey).minimum", "night.\(metricKey).average", "night.\(metricKey).maximum"].contains($0.metricKey)
        }
        struct Key: Hashable {
            let source: String
            let start: TimeInterval
            let end: TimeInterval
        }
        let grouped = Dictionary(grouping: rows) {
            Key(source: $0.source, start: $0.periodStart.timeIntervalSince1970, end: $0.periodEnd.timeIntervalSince1970)
        }
        let candidates: [L2NightMetricSummary] = grouped.compactMap { key, values in
            let minimum = values.filter { $0.metricKey.hasSuffix(".minimum") }.max(by: { $0.calculatedAt < $1.calculatedAt })?.value
            let average = values.filter { $0.metricKey.hasSuffix(".average") }.max(by: { $0.calculatedAt < $1.calculatedAt })?.value
            let maximum = values.filter { $0.metricKey.hasSuffix(".maximum") }.max(by: { $0.calculatedAt < $1.calculatedAt })?.value
            guard average != nil || minimum != nil || maximum != nil else { return nil }
            return L2NightMetricSummary(
                minimum: minimum,
                average: average,
                maximum: maximum,
                source: key.source,
                periodStart: Date(timeIntervalSince1970: key.start),
                periodEnd: Date(timeIntervalSince1970: key.end)
            )
        }
        // Match sleep's requested wake day; never label an older night as today.
        let forDay = candidates.filter { calendar.isDate($0.periodEnd.addingTimeInterval(-0.001), inSameDayAs: day) }
        return forDay.sorted { lhs, rhs in
            let lhsApple = lhs.source.hasPrefix("AppleHealth:")
            let rhsApple = rhs.source.hasPrefix("AppleHealth:")
            if lhsApple != rhsApple { return lhsApple }
            return lhs.periodEnd > rhs.periodEnd
        }.first
    }
}
