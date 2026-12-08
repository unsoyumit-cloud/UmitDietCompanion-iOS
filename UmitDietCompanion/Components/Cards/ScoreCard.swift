//
//  ScoreCard.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 1.07.2026.
//

import SwiftUI

struct ScoreCard: View {
    
    let score: Int
    let liquidScore: Int
    let stepScore: Int
    let sleepScore: Int
    let restingHeartRateScore: Int
    var bodyBatteryLevel: Int? = nil
    
    var encouragement: String {
        if score >= 90 {
            return "🏆 You're having an excellent day!"
        } else if score >= 75 {
            return "💪 You're doing great!"
        } else if score >= 50 {
            return "🙂 Not bad, keep going!"
        } else {
            return "🍀 We can start fresh today."
        }
    }
    
    
    
    var body: some View {
        
        HStack(spacing: 16) {
            VStack(spacing: 12) {
                Text("⭐ Daily Score")
                    .font(.headline)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(score)")
                        .font(.system(size: 42, weight: .bold))
                    Text("/100")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(AppTheme.Score.color(for: score))
                Text(L10n.text(encouragement))
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(AppTheme.Score.color(for: score))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(.secondary.opacity(0.2))
                .frame(width: 1, height: 110)

            VStack(spacing: 10) {
                Text("Body Battery")
                    .font(.headline)
                    .minimumScaleFactor(0.8)
                    .lineLimit(1)
                BodyBatteryView(level: bodyBatteryLevel)
                if bodyBatteryLevel == nil {
                    Text("No data")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background {
            HStack(spacing: 0) {
                AppTheme.Score.background(for: score)
                AppTheme.BodyBattery.background(for: bodyBatteryLevel)
            }
        }
        .clipShape(
            RoundedRectangle(
                cornerRadius: AppTheme.Layout.cardCornerRadius
            )
        )
        
    }
}
    
#Preview {
    ScoreCard(
        score: 45,
        liquidScore: 0,
        stepScore: 10,
        sleepScore: 15,
        restingHeartRateScore: 20
    )
}

