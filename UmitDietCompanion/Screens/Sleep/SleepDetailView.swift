//
//  SleepDetailView.swift
//  UmitDietCompanion
//

import SwiftUI

struct SleepDetailView: View {
    @State private var healthStore = HealthStore.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                EndpointCoachCard(domain: .sleep)

                let score = healthStore.sleepScoreSummary
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sleep Score · \(score.score)/100")
                        .font(.headline)
                    if score.isPreliminary {
                        Text(score.referenceMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))

                // MARK: - Total Sleep
                TotalSleepCard(
                    totalSleep: formatDuration(healthStore.sleepHours * 3600),
                    goal: formatDuration(healthStore.sleepTarget * 3600),
                    status: sleepStatus
                )

                SleepMetricTrendChart(
                    metricKey: "totalSleep",
                    title: "Total Sleep Trend",
                    unit: "hours",
                    currentValue: healthStore.sleepHours > 0 ? healthStore.sleepHours : nil,
                    color: .indigo
                )

                // MARK: - Deep Sleep
                SleepStageCard(
                    stage: .deep,
                    duration: formatDuration(healthStore.deepSleep),
                    percentage: formatSleepPercentage(healthStore.deepSleepPercentage),
                    source: displaySleepSource
                ) {
                    DeepSleepDetailView()
                }

                // MARK: - Light Sleep
                SleepStageCard(
                    stage: .light,
                    duration: formatOptionalDuration(healthStore.lightSleep),
                    percentage: formatSleepPercentage(healthStore.lightSleepPercentage),
                    source: displaySleepSource
                ) {
                    LightSleepDetailView()
                }

                // MARK: - REM Sleep
                SleepStageCard(
                    stage: .rem,
                    duration: formatDuration(healthStore.remSleep),
                    percentage: formatSleepPercentage(healthStore.remSleepPercentage),
                    source: displaySleepSource
                ) {
                    REMSleepDetailView()
                }

                // MARK: - Awake
                SleepStageCard(
                    stage: .awake,
                    duration: formatDuration(healthStore.awakeTime),
                    percentage: formatAwakePercentage,
                    source: displaySleepSource
                ) {
                    AwakeDetailView()
                }

                // MARK: - Night Metrics
                NightMetricsCard {
                    NightMetricsView()
                }
            }
            .padding()
        }
        .navigationTitle("Sleep")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var displaySleepSource: String {
        healthStore.sleepSource == "No Data"
            ? "Source unavailable"
            : healthStore.sleepSource
    }

    private var sleepStatus: SleepStatus {
        healthStore.sleepHours >= healthStore.sleepTarget
            ? .ready
            : .recoveryNeeded
    }

    private var formatAwakePercentage: String? {
        guard healthStore.timeInBed > 0 else { return nil }
        let percentage = healthStore.awakeTime / healthStore.timeInBed * 100
        return String(format: "%.0f%% of time in bed", percentage)
    }

    private func formatSleepPercentage(_ percentage: Double?) -> String? {
        guard let percentage, percentage.isFinite, percentage > 0 else {
            return nil
        }
        return String(format: "%.0f%% of sleep", percentage)
    }

    private func formatOptionalDuration(_ seconds: TimeInterval?) -> String? {
        guard let seconds else { return nil }
        return formatDuration(seconds)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        guard seconds > 0 else { return "0m" }

        let totalMinutes = Int((seconds / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return minutes > 0
                ? "\(hours)h \(minutes)m"
                : "\(hours)h"
        }

        return "\(minutes)m"
    }
}

#Preview {
    NavigationStack {
        SleepDetailView()
    }
}

struct LightSleepDetailView: View {
    @State private var healthStore = HealthStore.shared
    @State private var selectedTrendPeriod = SleepMetricTrendChart.Period.daily

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                SleepNightMetricRow(
                    title: "Light Sleep",
                    value: healthStore.lightSleep.map(formatDuration) ?? "No Data",
                    subtitle: "Time in light sleep during the night",
                    source: healthStore.sleepSource == "No Data" ? nil : healthStore.sleepSource,
                    icon: "bed.double.fill",
                    iconColor: .blue
                )

                SleepMetricTrendChart(
                    metricKey: "lightSleep",
                    title: "Light Sleep Trend",
                    unit: "seconds",
                    currentValue: healthStore.lightSleep,
                    color: .blue,
                    onPeriodChange: { selectedTrendPeriod = $0 }
                )

                if let dailyPercentage = healthStore.lightSleepPercentage,
                   dailyPercentage.isFinite, dailyPercentage >= 0 {
                    let share = selectedTrendPeriod == .daily ? dailyPercentage : selectedSleepShare
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sleep Share").font(.headline)
                        if let share {
                            Text(String(format: "%.0f%% of total sleep", share))
                                .font(.title2.weight(.semibold)).foregroundStyle(.blue)
                        } else {
                            Text("No sleep share data for this period")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                SleepNightInfoCard(
                    title: "About Light Sleep",
                    text: "Light sleep is part of the normal sleep cycle. This screen shows the duration and share reported by your connected health source.",
                    icon: "info.circle.fill",
                    iconColor: .blue
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .navigationTitle("Light Sleep")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    private var selectedSleepShare: Double? {
        selectedTrendPeriod == .daily
            ? healthStore.lightSleepPercentage
            : SleepPeriodShare.percentage(metricKey: "lightSleep", days: selectedTrendPeriod.dayCount)
    }
}
