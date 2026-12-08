//
//  SleepStageCard.swift
//  UmitDietCompanion
//

import SwiftUI

struct SleepStageCard<Destination: View>: View {
    let stage: SleepStage
    let duration: String?
    let percentage: String?
    let source: String
    let destination: Destination

    init(
        stage: SleepStage,
        duration: String?,
        percentage: String?,
        source: String,
        @ViewBuilder destination: () -> Destination
    ) {
        self.stage = stage
        self.duration = duration
        self.percentage = percentage
        self.source = source
        self.destination = destination()
    }

    var body: some View {
        NavigationLink {
            destination
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                // Top row: stage and duration
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: stage.icon)
                        .font(.title3)
                        .foregroundStyle(stage.color)
                        .frame(width: 28)

                    Text(L10n.text(stage.title))
                        .font(.headline)

                    Spacer(minLength: 8)

                    Text(duration ?? "—")
                        .font(.headline)
                        .fontWeight(.semibold)

                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                // Bottom row: percentage and source
                HStack(alignment: .firstTextBaseline) {
                    Text(percentage ?? "Percentage unavailable")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Spacer(minLength: 8)

                    Text(source)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.trailing)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 104)
            .background(Color(.secondarySystemBackground))
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 20,
                    style: .continuous
                )
            )
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack {
        ScrollView {
            VStack(spacing: 16) {
                SleepStageCard(
                    stage: .deep,
                    duration: "1h 6m",
                    percentage: "19% of sleep",
                    source: "Garmin Connect"
                ) {
                    Text("Deep Sleep Detail")
                }

                SleepStageCard(
                    stage: .core,
                    duration: "0m",
                    percentage: nil,
                    source: "Garmin Connect"
                ) {
                    Text("Core Sleep Detail")
                }

                SleepStageCard(
                    stage: .light,
                    duration: "4h 38m",
                    percentage: "79% of sleep",
                    source: "Garmin Connect"
                ) {
                    Text("Light Sleep Detail")
                }

                SleepStageCard(
                    stage: .rem,
                    duration: "10m",
                    percentage: "3% of sleep",
                    source: "Garmin Connect"
                ) {
                    Text("REM Sleep Detail")
                }

                SleepStageCard(
                    stage: .awake,
                    duration: "47m",
                    percentage: "12% of time in bed",
                    source: "Garmin Connect"
                ) {
                    Text("Awake Detail")
                }
            }
            .padding()
        }
    }
}
