import Foundation

/// Reads existing local records only; never starts a sync or writes while rendering.
struct CoachInputBuilder {
    static func build(snapshot: DailyHealthSnapshot, now: Date = Date()) -> CoachInput {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: snapshot.date)
        let records = L2Repository().load(from: calendar.date(byAdding: .day, value: -7, to: today)!,
                                         to: calendar.date(byAdding: .day, value: 1, to: today)!)
        func sourceIdentity(_ row: L2MetricRecord) -> String {
            let metadata = row.metadataJSON.flatMap { $0.data(using: .utf8) }
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            return row.source + "|" + (metadata?["sourceName"] as? String ?? "")
        }
        func sourceAllowed(_ row: L2MetricRecord) -> Bool {
            let label = (row.source + (row.metadataJSON ?? "")).lowercased()
            switch PreferredHealthDevice.current {
            case .automatic: return true
            case .garminWatch: return label.contains("garmin")
            case .appleWatch: return label.contains("watch") && !label.contains("garmin")
            }
        }
        func current(_ key: String, matching value: Double) -> L2MetricRecord? {
            let matches = records.filter {
                $0.metricKey == key && $0.calculationVersion == L2DailyMetricsEngine.version &&
                calendar.isDate($0.periodStart, inSameDayAs: today) && sourceAllowed($0) &&
                $0.value.isFinite && abs($0.value - value) < 1 &&
                $0.calculatedAt >= now.addingTimeInterval(-6 * 3600) && $0.calculatedAt <= now.addingTimeInterval(300)
            }
            // Ambiguous provenance must not produce a personal heart baseline.
            if key == "heart.rate.resting", Set(matches.map { sourceIdentity($0) }).count > 1 { return nil }
            return matches.max { $0.calculatedAt < $1.calculatedAt }
        }
        var input = CoachInput()
        let metrics = snapshot.metrics
        let profile = snapshot.profile
        let time = calendar.dateComponents([.hour, .minute], from: now)
        input.hour = Double(time.hour ?? 12) + Double(time.minute ?? 0) / 60
        input.waterML = metrics.waterIntake
        input.waterGoal = profile.waterGoal
        input.stepGoal = profile.stepGoal
        input.steps = current("activity.steps", matching: Double(metrics.steps)).map { Int($0.value) }
        input.sleepGoal = profile.sleepGoal
        if let summary = L2Repository().loadSleepSummary(for: today, sourcePreference: PreferredHealthDevice.current == .appleWatch ? .appleHealthFirst : .garminFirst), summary.hasData,
           PreferredHealthDevice.current != .garminWatch || summary.source.lowercased().contains("garmin") {
            input.sleepHours = summary.totalSleepSeconds / 3600
        }
        if let heart = current("heart.rate.resting", matching: Double(metrics.restingHeartRate)) {
            input.restingHeartRate = heart.value
            let history = CoachReferenceHistory.mean(samples: records.filter {
                $0.metricKey == "heart.rate.resting" && $0.calculationVersion == L2DailyMetricsEngine.version
            }.map { CoachReferenceSample(date: $0.periodStart, value: $0.value, source: sourceIdentity($0)) },
                before: today, source: sourceIdentity(heart))
            input.restingHeartBaseline = history.value
            input.heartBaselineDays = history.days
        }
        if PreferredHealthDevice.current != .appleWatch,
           let battery = records.filter({
               $0.metricKey == "recovery.body_battery" &&
               $0.source == "GarminBodyBattery" && $0.calculationVersion == "body-battery-v1" &&
               $0.value.isFinite && (0...100).contains($0.value) &&
               calendar.isDate($0.periodStart, inSameDayAs: today) &&
               $0.calculatedAt >= now.addingTimeInterval(-6 * 3600) && $0.calculatedAt <= now
           }).max(by: { $0.calculatedAt < $1.calculatedAt }) {
            input.bodyBattery = Int(battery.value)
        }
        _ = MealLogState.shared.revision
        let meals = PersistenceService.loadMeals(for: today)
        let analyses = meals.compactMap { PersistenceService.loadMealAnalysis(for: $0.id)?.nutrition }
        input.mealCount = meals.count
        input.analyzedMealCount = analyses.filter { ($0.calories?.isFinite == true) && ($0.calories ?? -1) >= 0 }.count
        input.hasUnknownFiber = analyses.contains { $0.fiber == nil }
        input.intake = snapshot.energyBalance.intake
        input.calorieGoal = profile.calorieGoal
        input.deficitGoal = profile.dailyEnergyDeficitGoal
        if current("energy.active", matching: Double(metrics.activeCaloriesBurned)) != nil,
           current("energy.resting", matching: Double(metrics.restingCaloriesBurned)) != nil {
            input.burned = snapshot.energyBalance.burned
        }
        input.beverageCalories = LiquidsStore.shared.consumptions.filter {
            calendar.isDate($0.date, inSameDayAs: today)
        }.reduce(0) { $0 + $1.nutrition.calories }
        input.weight = metrics.weight
        input.targetWeight = profile.targetWeight
        return input
    }
}
