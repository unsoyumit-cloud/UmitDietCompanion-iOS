//
//  L2SleepSummary.swift
//  UmitDietCompanion
//
//  Typed read model for persisted L2 sleep metrics.
//  This type contains no calculation logic.
//

import Foundation

enum L2SleepSourcePreference {
    case appleHealthFirst
    case garminFirst
}

struct L2SleepSummary {
    let date: Date
    let source: String
    let calculationVersion: String
    let sleepStart: Date
    let sleepEnd: Date
    let sessionBoundsAvailable: Bool

    let totalSleepSeconds: Double
    let deepSleepSeconds: Double?
    let coreSleepSeconds: Double?
    let lightSleepSeconds: Double?
    let remSleepSeconds: Double?
    let awakeSeconds: Double?
    let unspecifiedSleepSeconds: Double?
    let timeInBedSeconds: Double?
    let primeSleepSeconds: Double?

    let deepPercentage: Double?
    let corePercentage: Double?
    let lightPercentage: Double?
    let unspecifiedPercentage: Double?
    let remPercentage: Double?
    let sleepEfficiencyPercent: Double?

    var hasData: Bool { totalSleepSeconds > 0 }
}
