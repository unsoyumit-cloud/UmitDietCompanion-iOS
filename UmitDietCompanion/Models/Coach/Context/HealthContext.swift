//
//  HealthContext.swift
//  UmitDietCompanion
//

import Foundation

struct HealthContext {

    // MARK: - Overall

    let healthScore: Int

    // nil means insufficient measurements or an undefined goal.
    // MARK: - Core Health Domains

    let hydrationProgress: Double?

    let nutritionProgress: Double?

    let movementProgress: Double?

    let sleepProgress: Double?

    let heartProgress: Double?

    let weightProgress: Double?

}
