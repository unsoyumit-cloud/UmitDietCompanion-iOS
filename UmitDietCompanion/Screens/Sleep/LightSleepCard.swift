//
//  LightSleepCard.swift
//  UmitDietCompanion
//

import SwiftUI

struct LightSleepCard: View {

    let duration: TimeInterval?
    let percentage: Double?
    let source: String

    private var formattedDuration: String {
        guard let duration, duration > 0 else { return "Unavailable" }

        let totalMinutes = Int((duration / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
    }

    private var formattedPercentage: String {
        guard let percentage, percentage.isFinite else { return "Percentage unavailable" }
        return "\(Int(percentage.rounded()))% of sleep"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Image(systemName: "moon.zzz.fill")
                    .font(.title3)
                    .foregroundStyle(.teal)
                    .frame(width: 28)

                Text("Light Sleep")
                    .font(.headline)

                Spacer()

                Text(formattedDuration)
                    .font(.headline)
                    .fontWeight(.semibold)
            }

            HStack {
                Text(formattedPercentage)
                Spacer()
                Text(source == "No Data" ? "Source unavailable" : source)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 88)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 16) {
            LightSleepCard(
                duration: 10_200,
                percentage: 40,
                source: "Garmin Connect"
            )
            LightSleepCard(
                duration: nil,
                percentage: nil,
                source: "Apple Health"
            )
        }
        .padding()
    }
}
