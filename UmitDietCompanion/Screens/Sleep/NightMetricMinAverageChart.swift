//
//  NightMetricMinAverageChart.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 30.10.2026.
//

import SwiftUI
import Charts

/// Timestamped Min/Average chart for the four nightly vital metrics.
/// Daily summary values are shown as summaries when no timed series exists.
struct NightMetricMinAverageChart: View {
    enum Period: String, CaseIterable, Identifiable {
        case daily = "Daily", weekly = "Weekly", monthly = "Monthly"
        var id: String { rawValue }
    }

    let metricKey: String
    let title: String
    let unit: String
    let currentValue: Double?
    let currentSource: String
    let color: Color

    @State private var period: Period = .daily
    @StateObject private var viewModel = NightMetricChartViewModel()

    private var points: [NightMetricChartDatum] { viewModel.points }

    private var values: [Double] { points.flatMap { [$0.minimum, $0.average].compactMap { $0 } } }
    private var hasChartData: Bool { points.contains { $0.minimum != nil || $0.average != nil } }
    private var periodDayCount: Int { period == .weekly ? 7 : 28 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.text(title)).font(.headline)
            Picker("Period", selection: $period) {
                Text("Daily").tag(Period.daily)
                Text("Weekly").tag(Period.weekly)
                Text("Monthly").tag(Period.monthly)
            }
            .pickerStyle(.segmented)

            if hasChartData {
                chart
                HStack(spacing: 16) {
                    if points.contains(where: { $0.minimum != nil }) {
                        legend("Minimum", color: color.opacity(0.58), dashed: true)
                    }
                    legend("Average", color: color, dashed: false)
                    Spacer()
                    Text(period == .daily ? "Hourly" : "\(period == .weekly ? 7 : 28) days")
                        .font(.caption).foregroundStyle(.secondary)
                }
                let sources = Array(Set(points.filter { $0.minimum != nil || $0.average != nil }.map(\.source))).sorted()
                Text("Source: \(sources.joined(separator: ", "))")
                    .font(.caption2).foregroundStyle(.secondary)
                if period != .daily {
                    let daysWithData = points.filter { $0.minimum != nil || $0.average != nil }.count
                    Text("\(daysWithData) of \(periodDayCount) days with data")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if metricKey == "hrv", points.allSatisfy({ $0.minimum == nil }),
                   points.contains(where: { $0.source == "Garmin Connect" }) {
                    Text("Garmin's saved nightly HRV summary does not include a minimum value.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if metricKey == "spo2", points.allSatisfy({ $0.minimum == nil }),
                          points.contains(where: { $0.source == "Garmin Connect" }) {
                    Text("Hourly SpO₂ averages are available; the nightly minimum has no hourly timestamp.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if period == .daily,
                   (metricKey == "spo2" || metricKey == "respiratoryRate"),
                   points.allSatisfy({ $0.minimum == nil }),
                   let latestPointDate = points.map(\.date).max() {
                    let nightlyMinimum = viewModel.garminMinimum(
                        metricKey: metricKey,
                        on: latestPointDate
                    )
                    if let nightlyMinimum {
                        HStack {
                            summaryStat("Night Minimum · Garmin", nightlyMinimum)
                        }
                    }
                }
                if period != .daily {
                    HStack(spacing: 10) {
                        if let lowest = points.compactMap(\.minimum).min() {
                            stat("Lowest measured", lowest)
                        }
                        stat("Mean of daily averages", meanAverage)
                    }
                }
            } else if period == .daily, let currentValue, currentValue.isFinite, currentValue > 0 {
                summaryFallback(currentValue)
            } else {
                ContentUnavailableView(
                    "No Saved Nightly Data",
                    systemImage: "chart.xyaxis.line",
                    description: Text("There are no saved measurements for this period yet.")
                )
                .frame(maxWidth: .infinity, minHeight: 150)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task(id: period) { reload() }
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                if let minimum = point.minimum {
                    LineMark(x: .value("Time", point.date), y: .value("Minimum", minimum), series: .value("Series", "Minimum"))
                        .foregroundStyle(color.opacity(0.58))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    PointMark(x: .value("Time", point.date), y: .value("Minimum", minimum))
                        .foregroundStyle(color.opacity(0.58))
                }
                if let average = point.average {
                    LineMark(x: .value("Time", point.date), y: .value("Average", average), series: .value("Series", "Average"))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    PointMark(x: .value("Time", point.date), y: .value("Average", average))
                        .foregroundStyle(color)
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: period == .daily ? 6 : (period == .weekly ? 7 : 5))) {
                AxisGridLine(); AxisTick()
                if period == .daily { AxisValueLabel(format: .dateTime.hour()) }
                else { AxisValueLabel(format: .dateTime.month(.abbreviated).day()) }
            }
        }
        .chartYAxis { AxisMarks(position: .leading) { AxisGridLine(); AxisValueLabel() } }
        .chartYScale(domain: yRange)
        .chartXScale(domain: chartXDomain)
        .frame(height: 210)
    }

    private var chartXDomain: ClosedRange<Date> {
        let calendar = Calendar.current
        if period != .daily {
            let today = calendar.startOfDay(for: Date())
            let start = calendar.date(byAdding: .day, value: -(periodDayCount - 1), to: today) ?? today
            let nextDay = calendar.date(byAdding: .day, value: 1, to: today) ?? today
            return start...(nextDay.addingTimeInterval(-1))
        }
        let dates = points.filter { $0.minimum != nil || $0.average != nil }.map(\.date)
        guard let first = dates.min(), let last = dates.max() else {
            let today = calendar.startOfDay(for: Date())
            return today...(calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400))
        }
        let lower = first.addingTimeInterval(-30 * 60)
        let upper = last.addingTimeInterval(30 * 60)
        return lower...max(upper, lower.addingTimeInterval(60 * 60))
    }

    private var meanAverage: Double? {
        let dailyAverages = points.compactMap(\.average)
        guard !dailyAverages.isEmpty else { return nil }
        return dailyAverages.reduce(0, +) / Double(dailyAverages.count)
    }

    private var yRange: ClosedRange<Double> {
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let pad = max((high - low) * 0.15, max(abs(high), 1) * 0.03)
        return (low - pad)...(high + pad)
    }

    private func reload() {
        let dayCount = period == .weekly ? 7 : 28
        viewModel.load(
            metricKey: metricKey,
            daily: period == .daily,
            dayCount: dayCount
        )
    }

    @ViewBuilder private func summaryFallback(_ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nightly summary").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                if let minimum = viewModel.latestGarminMinimum(metricKey: metricKey) {
                    summaryStat("Minimum", minimum)
                }
                summaryStat("Average", value)
            }
            if metricKey == "hrv", currentSource == "Garmin Connect" {
                Text("Garmin's saved nightly HRV summary does not include a minimum value.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if metricKey == "spo2", currentSource == "Garmin Connect" {
                Text("The nightly SpO₂ minimum has no hourly timestamp, so it is not plotted as an hourly point.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("No timestamped series is available for this night, so the summary is shown without hourly points.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Source: \(currentSource)").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    private func summaryStat(_ label: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value.map(formatted) ?? "—")
                .font(.title3.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func legend(_ title: String, color: Color, dashed: Bool) -> some View {
        HStack(spacing: 5) {
            Rectangle().fill(color).frame(width: 16, height: 3)
                .overlay { if dashed { Rectangle().fill(Color(.secondarySystemBackground)).frame(width: 3, height: 5) } }
            Text(L10n.text(title)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func stat(_ title: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L10n.text(title)).font(.caption).foregroundStyle(.secondary)
            Text(value.map(formatted) ?? "—").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func formatted(_ value: Double) -> String {
        switch metricKey {
        case "heartRate": return "\(Int(value.rounded())) bpm"
        case "hrv": return "\(Int(value.rounded())) ms"
        case "spo2": return String(format: "%.1f%%", value)
        case "respiratoryRate": return String(format: "%.1f br/min", value)
        default: return String(format: "%.1f %@", value, unit)
        }
    }
}
