//
//  SleepHeartRateDetailView.swift
//  UmitDietCompanion
//

import SwiftUI

struct SleepHeartRateDetailView: View {
    @StateObject private var viewModel = NightMetricChartViewModel()

    private var summary: L2NightMetricSummary? { viewModel.summary }
    private var sourceLabel: String {
        guard let source = summary?.source else { return "No Data" }
        return source == "GarminConnect" ? "Garmin Connect" : "Apple Health"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                if let average = summary?.average {
                    SleepNightMetricRow(
                        title: "Night Average",
                        value: "\(Int(average.rounded())) bpm",
                        subtitle: "Average heart rate during the night",
                        source: sourceLabel,
                        icon: "heart.fill",
                        iconColor: .red
                    )
                } else {
                    SleepNightInfoCard(
                        title: "No Current Night Heart Rate",
                        text: "No heart rate samples were found for the latest sleep period.",
                        icon: "heart.slash.fill",
                        iconColor: .red
                    )
                }

                NightMetricMinAverageChart(
                    metricKey: "heartRate",
                    title: "Heart Rate During Sleep",
                    unit: "bpm",
                    currentValue: summary?.average,
                    currentSource: sourceLabel,
                    color: .red
                )

                if let summary {
                    HStack(spacing: 12) {
                        if let minimum = summary.minimum {
                            SleepHeartRateStatCard(
                                title: "Minimum",
                                value: "\(Int(minimum.rounded())) bpm",
                                subtitle: "Lowest during sleep",
                                icon: "arrow.down.heart.fill"
                            )
                        }
                        if let maximum = summary.maximum {
                            SleepHeartRateStatCard(
                                title: "Maximum",
                                value: "\(Int(maximum.rounded())) bpm",
                                subtitle: "Highest during sleep",
                                icon: "arrow.up.heart.fill"
                            )
                        }
                    }
                }

                SleepNightInfoCard(
                    title: "About Night Heart Rate",
                    text: "This chart shows saved heart rate measurements during your actual sleep period. Measurements outside the sleep session are excluded.",
                    icon: "info.circle.fill",
                    iconColor: .red
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .navigationTitle("Sleep Heart Rate")
        .navigationBarTitleDisplayMode(.inline)
        .task { viewModel.loadSummary(metricKey: "heartRate") }
    }
}

private struct SleepHeartRateStatCard: View {
    let title: String
    let value: String
    let subtitle: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.red)
                Text(L10n.text(title)).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            }
            Text(value).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

#Preview {
    NavigationStack { SleepHeartRateDetailView() }
}
