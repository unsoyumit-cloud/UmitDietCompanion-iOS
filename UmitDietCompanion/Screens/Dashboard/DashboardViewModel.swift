//
//  DashboardViewModel.swift
//

import Foundation
import Observation

@Observable
final class DashboardViewModel {

    // MARK: - Dependencies

    let healthStore =
        HealthStore.shared

    // MARK: - Data Refresh

    /// Dashboard pull-to-refresh: update Apple Health data and then collect
    /// the currently integrated Garmin L1 responses.
    @MainActor
    func refreshAllSources() async {
        // SwiftUI can cancel the .refreshable task as the view/refresh control
        // lifecycle changes. L1 collection should not be torn down halfway
        // through after HealthStore has completed. Run the actual source-sync
        // sequence in an unstructured task so it does not inherit later
        // cancellation from the UI caller.
        let refreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performRefreshAllSources()
        }

        await refreshTask.value
    }

    @MainActor
    private func performRefreshAllSources() async {
        let refreshID = String(UUID().uuidString.prefix(6))
        let totalStart = Date()

        print("""
        🧪 [SYNC \(refreshID)] DASHBOARD START
        cancelled=\(Task.isCancelled)
        time=\(totalStart)
        """)

        print("🧪 [SYNC \(refreshID)] BEFORE HealthStore.refresh cancelled=\(Task.isCancelled)")
        await healthStore.refresh()
        print("🧪 [SYNC \(refreshID)] AFTER HealthStore.refresh cancelled=\(Task.isCancelled)")

        print("🧪 [SYNC \(refreshID)] BEFORE Garmin.refreshDashboardL1 cancelled=\(Task.isCancelled)")
        await GarminHealthClient.shared.refreshDashboardL1()
        print("🧪 [SYNC \(refreshID)] AFTER Garmin.refreshDashboardL1 cancelled=\(Task.isCancelled)")

        print("""
        🧪 [SYNC \(refreshID)] DASHBOARD END
        elapsed=\(String(format: "%.2f", Date().timeIntervalSince(totalStart)))s
        cancelled=\(Task.isCancelled)
        """)
    }

    private let contextBuilder =
        CoachingContextBuilder()

    // MARK: - Water

    var targetWater: Double {

        healthStore.waterTarget
    }

    var waterAmount: Double {

        get {
            healthStore.waterAmount
        }

        set {
            healthStore.waterAmount =
                newValue
        }
    }

    // MARK: - Water Ring Progress

    var waterProgress: Double {

        Double(
            HealthScoreCalculator.liquidScore(
                current:
                    waterAmount,

                target:
                    targetWater
            )
        ) / 100.0
    }

    // MARK: - Current Values

    var stepsCurrentValue: String {

        "\(healthStore.steps)"
    }

    var nutritionCurrentValue: String {

        let currentCalories =
            healthStore.dailyMetrics.calorieIntake

        let targetCalories =
            healthStore.energyTarget

        guard
            targetCalories > 0
        else {
            return "0%"
        }

        let percentage =
            Int(
                (
                    Double(currentCalories) /
                    Double(targetCalories)
                ) * 100
            )

        return "\(percentage)%"
    }

    var sleepCurrentValue: String {

        String(
            format:
                "%.1f sa",
            healthStore.sleepHours
        )
    }

    var weightCurrentValue: String {

        String(
            format:
                "%.1f kg",
            healthStore.weight
        )
    }

    var heartCurrentValue: String {

        "\(healthStore.restingHeartRate) bpm"
    }

    var waterCurrentValue: String {

        String(
            format:
                "%.1f L",
            waterAmount
        )
    }

    var waterTargetValue: String {

        String(
            format:
                "%.1f L",
            targetWater
        )
    }

    // MARK: - Nutrition Progress

    var nutritionProgress: Double {

        let currentCalories =
            healthStore.dailyMetrics.calorieIntake

        let targetCalories =
            healthStore.energyTarget

        guard
            targetCalories > 0
        else {
            return 0
        }

        return min(
            max(
                Double(currentCalories) /
                Double(targetCalories),
                0.0
            ),
            1.0
        )
    }

    // MARK: - Internal Category Scores

    var liquidScore: Int {

        HealthScoreCalculator.liquidScore(
            current:
                waterAmount,

            target:
                targetWater
        )
    }

    var activitiesScore: Int {

        HealthScoreCalculator.activitiesScore(
            currentSteps:
                healthStore.steps,

            targetSteps:
                healthStore.stepsTarget
        )
    }

    var sleepScore: Int {

        HealthScoreCalculator.sleepScore(

            sleepHours:
                healthStore.sleepHours,

            primeSleepHours:
                healthStore.primeSleepHours,

            hasHRVData:
                healthStore.hasHRVData,

            hrv:
                healthStore.hrv,

            hasSpO2Data:
                healthStore.hasSpO2Data,

            spo2:
                healthStore.spo2,

            hasRespiratoryRateData:
                healthStore.hasRespiratoryRateData,

            respiratoryRate:
                healthStore.respiratoryRate
        )
    }

    // MARK: - Daily Health Score

    var totalScore: Int {

        HealthScoreCalculator.totalScore(

            liquidScore:
                liquidScore,

            activitiesScore:
                activitiesScore,

            sleepScore:
                sleepScore
        )
    }

    // MARK: - Snapshot

    var dailySnapshot:
        DailyHealthSnapshot {

        healthStore.dailySnapshot
    }

    // MARK: - Coaching Context

    var coachingContext:
        CoachingContext {

        contextBuilder.build(
            snapshot:
                dailySnapshot
        )
    }

    // MARK: - Coach Message

    var coachMessage:
        CoachMessage {

        AICoachService.generateMessage(
            snapshot:
                dailySnapshot
        )
    }

    // MARK: - Weight Progress

    var weightProgress: Double {

        let startWeight =
            89.0

        let targetWeight =
            healthStore.weightTarget

        let currentWeight =
            healthStore.weight

        let totalWeightToLose =
            startWeight -
            targetWeight

        guard
            totalWeightToLose > 0
        else {
            return 0
        }

        let weightLost =
            startWeight -
            currentWeight

        return min(
            max(
                weightLost /
                totalWeightToLose,
                0.0
            ),
            1.0
        )
    }

    // MARK: - Metrics

    var metrics:
        [HealthMetric] {

        [

            // MARK: Water

            HealthMetric(
                type:
                    .water,

                progress:
                    waterProgress,

                currentValue:
                    waterCurrentValue,

                targetValue:
                    waterTargetValue
            ),

            // MARK: Activities

            HealthMetric(
                type:
                    .activities,

                progress:
                    Double(
                        activitiesScore
                    ) / 100.0,

                currentValue:
                    stepsCurrentValue,

                targetValue:
                    "\(healthStore.stepsTarget)"
            ),

            // MARK: Nutrition

            HealthMetric(
                type:
                    .nutrition,

                progress:
                    nutritionProgress,

                currentValue:
                    nutritionCurrentValue,

                targetValue:
                    "\(healthStore.energyTarget) kcal"
            ),

            // MARK: Sleep

            HealthMetric(
                type:
                    .sleep,

                progress:
                    Double(
                        sleepScore
                    ) / 100.0,

                currentValue:
                    sleepCurrentValue,

                targetValue:
                    "8 sa"
            ),

            // MARK: Weight

            HealthMetric(
                type:
                    .weight,

                progress:
                    weightProgress,

                currentValue:
                    weightCurrentValue,

                targetValue:
                    "75 kg"
            ),

            // MARK: Heart

            HealthMetric(
                type:
                    .heart,

                progress:
                    HealthCalculator.heartRateProgress(
                        restingHeartRate:
                            healthStore
                                .restingHeartRate
                    ),

                currentValue:
                    heartCurrentValue,

                targetValue:
                    nil
            )
        ]
    }
}
