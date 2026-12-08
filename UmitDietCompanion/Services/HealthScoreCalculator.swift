//
//  HealthScoreCalculator.swift
//  UmitDietCompanion
//
//  Daily Health Score V1
//

import Foundation

struct HealthScoreCalculator {

    // MARK: - Daily Score Weights

    static let waterWeight: Double = 33.33
    static let activitiesWeight: Double = 33.33
    static let sleepWeight: Double = 33.34

    // MARK: - Generic Progress

    static func progress(
        current: Double,
        target: Double
    ) -> Double {

        guard target > 0 else {
            return 0
        }

        return min(
            max(
                current / target,
                0
            ),
            1.0
        )
    }

    // MARK: - Water

    /// Calculates the internal Water Score (0–100).
    ///
    /// Current V1 target profiles:
    ///
    /// 2.5 L:
    /// 0.25 L = 10
    /// 0.50 L = 20
    /// 0.75 L = 35
    /// 1.00 L = 50
    /// 1.75 L = 80
    /// 2.50 L = 100
    ///
    /// 3.0 L:
    /// 1.50 L = 50
    /// 2.50 L = 80
    /// 3.00 L = 100
    ///
    /// The first meaningful hydration milestone carries
    /// the greatest behavioral value.

    static func liquidScore(
        current: Double,
        target: Double
    ) -> Int {

        guard target > 0 else {
            return 0
        }

        let amount =
            max(
                current,
                0
            )

        // MARK: - 2.5 L Target

        if target <= 2.5 {

            if amount <= 0.25 {

                return Int(
                    (
                        amount /
                        0.25
                    ) * 10
                )

            } else if amount <= 0.50 {

                return Int(
                    10 +
                    (
                        (
                            amount -
                            0.25
                        ) /
                        0.25
                    ) * 10
                )

            } else if amount <= 0.75 {

                return Int(
                    20 +
                    (
                        (
                            amount -
                            0.50
                        ) /
                        0.25
                    ) * 15
                )

            } else if amount <= 1.00 {

                return Int(
                    35 +
                    (
                        (
                            amount -
                            0.75
                        ) /
                        0.25
                    ) * 15
                )

            } else if amount <= 1.75 {

                return Int(
                    50 +
                    (
                        (
                            amount -
                            1.00
                        ) /
                        0.75
                    ) * 30
                )

            } else if amount <= 2.50 {

                return Int(
                    80 +
                    (
                        (
                            amount -
                            1.75
                        ) /
                        0.75
                    ) * 20
                )

            } else {

                return 100
            }
        }

        // MARK: - 3.0 L Target

        if target <= 3.0 {

            if amount <= 1.50 {

                return Int(
                    (
                        amount /
                        1.50
                    ) * 50
                )

            } else if amount <= 2.50 {

                return Int(
                    50 +
                    (
                        (
                            amount -
                            1.50
                        ) /
                        1.00
                    ) * 30
                )

            } else if amount <= 3.00 {

                return Int(
                    80 +
                    (
                        (
                            amount -
                            2.50
                        ) /
                        0.50
                    ) * 20
                )

            } else {

                return 100
            }
        }

        // MARK: - Generic Fallback

        return Int(
            progress(
                current:
                    amount,
                target:
                    target
            ) * 100
        )
    }

    // MARK: - Activities

    /// Calculates the internal Activities Score (0–100).
    ///
    /// Current target: 10,000 steps.
    ///
    /// Marginal scoring:
    ///
    /// 0–3,000       = 1.00×
    /// 3,000–5,000   = 0.80×
    /// 5,000–7,500   = 0.65×
    /// 7,500–10,000  = 0.50×
    ///
    /// NOTE:
    /// The current implementation preserves the agreed
    /// diminishing-return model. Final normalization so that
    /// exactly 10,000 steps equals exactly 100/100 will be
    /// refined separately before Activities scoring is finalized.

    static func activitiesScore(
        currentSteps: Int,
        targetSteps: Int
    ) -> Int {

        guard targetSteps > 0 else {
            return 0
        }

        let steps =
            max(
                currentSteps,
                0
            )

        let target =
            Double(
                targetSteps
            )

        let firstThreshold =
            target * 0.30

        let secondThreshold =
            target * 0.50

        let thirdThreshold =
            target * 0.75

        let fourthThreshold =
            target

        let firstPoints =
            30.0

        let secondPoints =
            20.0 * 0.80

        let thirdPoints =
            25.0 * 0.65

        let fourthPoints =
            25.0 * 0.50

        var score =
            0.0

        let value =
            Double(
                steps
            )

        if value <= firstThreshold {

            score =
                (
                    value /
                    firstThreshold
                ) *
                firstPoints

        } else {

            score +=
                firstPoints

            if value <= secondThreshold {

                score +=
                    (
                        (
                            value -
                            firstThreshold
                        ) /
                        (
                            secondThreshold -
                            firstThreshold
                        )
                    ) *
                    secondPoints

            } else {

                score +=
                    secondPoints

                if value <= thirdThreshold {

                    score +=
                        (
                            (
                                value -
                                secondThreshold
                            ) /
                            (
                                thirdThreshold -
                                secondThreshold
                            )
                        ) *
                        thirdPoints

                } else {

                    score +=
                        thirdPoints

                    if value <= fourthThreshold {

                        score +=
                            (
                                (
                                    value -
                                    thirdThreshold
                                ) /
                                (
                                    fourthThreshold -
                                    thirdThreshold
                                )
                            ) *
                            fourthPoints

                    } else {

                        score +=
                            fourthPoints
                    }
                }
            }
        }

        let maximumWeightedScore =
            firstPoints +
            secondPoints +
            thirdPoints +
            fourthPoints

        let normalizedScore =
            (
                score /
                maximumWeightedScore
            ) * 100.0

        return min(
            max(
                Int(
                    normalizedScore.rounded()
                ),
                0
            ),
            100
        )
    }

    // MARK: - Sleep

    /// Sleep score v2. Components with unavailable inputs are excluded from
    /// the denominator. Night metrics require seven prior valid same-source nights.
    static func sleepScore(
        sleepHours: Double,
        primeSleepHours: Double?,
        remMinutes: Double?,
        hrv: Double?,
        hrvBaseline: Double?,
        heartRate: Double?,
        heartRateBaseline: Double?
    ) -> Int {
        guard sleepHours.isFinite, sleepHours > 0 else { return 0 }
        var earned = min(sleepHours / 7, 1) * 30
        var available = 30.0
        if let primeSleepHours, primeSleepHours.isFinite {
            let hours = min(max(primeSleepHours, 0), 3)
            let timing: Double
            if hours >= 2 {
                timing = 24 + (hours - 2) * 6
            } else if hours >= 1 {
                timing = 15 + (hours - 1) * 9
            } else {
                timing = hours * 15
            }
            earned += timing
            available += 30
        }
        if let remMinutes, remMinutes.isFinite, remMinutes >= 0 {
            earned += progress(current: remMinutes - 60, target: 60) * 20
            available += 20
        }
        if let hrv, let hrvBaseline, hrv.isFinite, hrv > 0,
           hrvBaseline.isFinite, hrvBaseline > 0 {
            // Full credit down to 90% of baseline, then linear to zero at 70%.
            earned += progress(current: hrv / hrvBaseline - 0.7, target: 0.2) * 10
            available += 10
        }
        if let heartRate, let heartRateBaseline, heartRate.isFinite, heartRate > 0,
           heartRateBaseline.isFinite, heartRateBaseline > 0 {
            // Full credit up to 110% of baseline, then linear to zero at 130%.
            earned += progress(current: 1.3 - heartRate / heartRateBaseline, target: 0.2) * 10
            available += 10
        }
        return Int((earned / available * 100).rounded())
    }

    // MARK: - Daily Health Score

    /// Combines the current V1 categories into
    /// the final Daily Health Score.
    ///
    /// If Sleep has no data, a sleepScore of 0 is treated
    /// as "No Data" and is excluded from the overall score.
    ///
    /// In that case, the remaining category weights are
    /// normalized so that the available categories still
    /// produce a score out of 100.
    static func totalScore(
        liquidScore: Int,
        activitiesScore: Int,
        sleepScore: Int
    ) -> Int {

        let waterContribution =
            Double(
                liquidScore
            ) *
            (
                waterWeight /
                100.0
            )

        let activitiesContribution =
            Double(
                activitiesScore
            ) *
            (
                activitiesWeight /
                100.0
            )

        // Sleep score of 0 currently represents the
        // "No Data" state.
        //
        // Do NOT allow missing sleep data to drag the
        // overall score down to 0.
        if sleepScore <= 0 {

            let availableWeight =
                waterWeight +
                activitiesWeight

            guard availableWeight > 0 else {
                return 0
            }

            let total =
                (
                    waterContribution +
                    activitiesContribution
                ) /
                (
                    availableWeight /
                    100.0
                )

            return min(
                max(
                    Int(
                        total.rounded()
                    ),
                    0
                ),
                100
            )
        }

        let sleepContribution =
            Double(
                sleepScore
            ) *
            (
                sleepWeight /
                100.0
            )

        let total =
            waterContribution +
            activitiesContribution +
            sleepContribution

        return min(
            max(
                Int(
                    total.rounded()
                ),
                0
            ),
            100
        )
    }
}
