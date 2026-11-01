//
//  NightMetricChartViewModel.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 1.11.2026.
//


//
//  NightMetricsViewModel.swift
//  UmitDietCompanion
//

import Combine
import Foundation

@MainActor
final class NightMetricChartViewModel: ObservableObject {
    @Published private(set) var points: [NightMetricChartDatum] = []
    @Published private(set) var summary: L2NightMetricSummary?

    func load(metricKey: String, daily: Bool, dayCount: Int) {
        points = NightMetricChartDataProvider.load(
            metricKey: metricKey,
            daily: daily,
            dayCount: dayCount
        )
    }

    func loadSummary(metricKey: String, for date: Date = Date()) {
        summary = L2Repository().loadNightMetricSummary(metricKey: metricKey, for: date)
    }

    func garminMinimum(metricKey: String, on date: Date) -> Double? {
        NightMetricChartDataProvider.garminMinimum(metricKey: metricKey, on: date)
    }

    func latestGarminMinimum(metricKey: String) -> Double? {
        NightMetricChartDataProvider.latestGarminMinimum(metricKey: metricKey)
    }
}
