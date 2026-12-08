//
//  SleepMetricTrendChart.swift
//  UmitDietCompanion
//
//  Shared Daily / Weekly / Monthly trend chart for sleep and night metrics.
//

import SwiftUI
import Charts

struct SleepMetricTrendChart: View {
    enum Period: String, CaseIterable, Identifiable {
        case daily = "Daily"
        case weekly = "Weekly"
        case monthly = "Monthly"

        var id: String { rawValue }
        var dayCount: Int {
            switch self {
            case .daily: return 1
            case .weekly: return 7
            case .monthly: return 28
            }
        }
    }

    let metricKey: String
    let title: String
    let unit: String
    let currentValue: Double?
    let color: Color
    var onPeriodChange: ((Period) -> Void)? = nil

    @State private var period: Period = .daily
    @State private var entries: [HealthMetricEntry] = []

    private var validEntries: [HealthMetricEntry] {
        entries.filter { $0.value.isFinite && $0.value > 0 }
    }

    private var average: Double? {
        guard !validEntries.isEmpty else { return nil }
        return validEntries.map(\.value).reduce(0, +) / Double(validEntries.count)
    }

    private var minimum: Double? { validEntries.map(\.value).min() }
    private var maximum: Double? { validEntries.map(\.value).max() }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.text(title)).font(.headline)
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { item in
                        Text(L10n.text(item.rawValue)).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)
            }

            if let average {
                VStack(alignment: .leading, spacing: 3) {
                    Text(formatted(average))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(period == .daily ? "Most recent night" : "Average per night · \(validEntries.count) of \(period.dayCount) nights with data")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if validEntries.isEmpty {
                ContentUnavailableView(
                    "No History Yet",
                    systemImage: "chart.xyaxis.line",
                    description: Text(period == .daily ? "No value is available for the most recent night." : "No saved nightly values are available for this period yet.")
                )
                .frame(maxWidth: .infinity, minHeight: 150)
            } else {
                Chart {
                    ForEach(validEntries) { entry in
                        AreaMark(
                            x: .value("Night", entry.date),
                            y: .value(title, entry.value)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [color.opacity(0.25), color.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("Night", entry.date),
                            y: .value(title, entry.value)
                        )
                        .interpolationMethod(.linear)
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))

                        PointMark(
                            x: .value("Night", entry.date),
                            y: .value(title, entry.value)
                        )
                        .foregroundStyle(color)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: period == .daily ? 1 : 5)) {
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .chartXScale(domain: dateDomain)
                .chartYAxis {
                    AxisMarks(position: .leading) { axisValue in
                        AxisGridLine()
                        if let value = axisValue.as(Double.self) {
                            AxisValueLabel(axisLabel(value))
                        }
                    }
                }
                .frame(height: 190)

                if period != .daily {
                    HStack(spacing: 10) {
                        stat(title: "Period Min", value: minimum)
                        stat(title: "Nightly Avg", value: average)
                        stat(title: "Period Max", value: maximum)
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task(id: "\(period.rawValue)-\(currentValue ?? -1)") {
            loadEntries()
        }
        .onChange(of: period) { _, newValue in
            onPeriodChange?(newValue)
        }
    }

    private func stat(title: String, value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text(title))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value.map(formatted) ?? "—")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func loadEntries() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let start = calendar.date(byAdding: .day, value: -(period.dayCount - 1), to: today) else {
            entries = []
            return
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        if period == .daily {
            if let currentValue, currentValue > 0 {
                entries = [HealthMetricEntry(date: today, value: currentValue)]
            } else {
                entries = []
            }
            return
        }

        let rows: [(date: Date, value: Double)]
        if metricKey == "lightSleep" {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: today) ?? today
            let lightRecords = L2Repository().load(from: start, to: nextDay)
                .filter { $0.metricKey == "sleep.light_seconds" && $0.value > 0 }
            var preferredByDay: [Date: L2MetricRecord] = [:]
            for record in lightRecords {
                let date: Date
                if record.source == "GarminConnect",
                   let json = record.metadataJSON?.data(using: .utf8),
                   let metadata = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
                   let sourceDate = metadata["calendarDate"] as? String,
                   let parsed = formatter.date(from: sourceDate) {
                    date = calendar.startOfDay(for: parsed)
                } else {
                    date = calendar.startOfDay(for: record.periodEnd.addingTimeInterval(-1))
                }
                if preferredByDay[date] == nil || record.source == "GarminConnect" {
                    preferredByDay[date] = record
                }
            }
            rows = preferredByDay.map { (date: $0.key, value: $0.value.value) }
        } else {
            rows = PersistenceService.loadSleepMetricHistory(
                metricKey: metricKey,
                startDate: formatter.string(from: start),
                endDate: formatter.string(from: today)
            )
        }
        var byDay: [Date: Double] = [:]
        for row in rows {
            byDay[calendar.startOfDay(for: row.date)] = row.value
        }
        // Prefer the live value for today when the persisted snapshot is stale.
        if let currentValue, currentValue > 0 {
            byDay[today] = currentValue
        }
        entries = byDay.keys.sorted().compactMap { date in
            guard let value = byDay[date] else { return nil }
            return HealthMetricEntry(date: date, value: value)
        }
    }

    private func formatted(_ value: Double) -> String {
        switch metricKey {
        case "totalSleep":
            let totalMinutes = Int((value * 60).rounded())
            return "\(totalMinutes / 60)h \(totalMinutes % 60)m"
        case "deepSleep", "lightSleep", "coreSleep", "remSleep", "awake":
            let minutes = Int((value / 60).rounded())
            return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
        case "heartRate": return "\(Int(value.rounded())) bpm"
        case "hrv": return "\(Int(value.rounded())) ms"
        case "spo2": return String(format: "%.1f%%", value)
        case "respiratoryRate": return String(format: "%.1f br/min", value)
        default: return String(format: "%.1f %@", value, unit)
        }
    }

    private func axisLabel(_ value: Double) -> String {
        let seconds = metricKey == "totalSleep" ? value * 3600 : value
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        let minutes = Int((seconds / 60).rounded())
        if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes)m"
    }

    private var dateDomain: ClosedRange<Date> {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -(period.dayCount - 1), to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        return start...end
    }
}
