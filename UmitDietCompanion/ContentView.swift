//
//  ContentView.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 5.07.2026.
//

import SwiftUI

struct ContentView: View {
    private let historyBackfillKey = "appleHealthL1History28DayBackfillCompleted"

    var body: some View {
        DashboardView()
            .task {
                guard !UserDefaults.standard.bool(forKey: historyBackfillKey) else {
                    print("ℹ️ Apple Health historical L1 import already completed; skipping startup backfill.")
                    return
                }

                do {
                    print("🍎 Starting one-time 28-day Apple Health import")
                    try await HealthStore.shared.backfillAppleHealthHistory(days: 28)
                    UserDefaults.standard.set(true, forKey: historyBackfillKey)
                } catch {
                    // Leave the marker unset so a failed import can retry next launch.
                    print("❌ Apple Health historical import failed: \(error)")
                }
            }
    }
}

#Preview {
    ContentView()
}
