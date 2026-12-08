//

//  HealthStore.swift

//  UmitDietCompanion

//

import Foundation

import Observation

@Observable

final class HealthStore {

    // MARK: - Singleton

    static let shared =

        HealthStore()

    // MARK: - Providers

    private let appleHealthProvider =

        AppleHealthProvider()

    private let l1Repository =

        L1Repository()

    // MARK: - Profile

    private(set) var profile:

        UserProfile

    private(set) var currentProfileVersionID:

        UUID

    private(set) var profileHistory:

        [UserProfileHistory]

    // MARK: - Initialization

    private init() {

        let savedWater =

            L2IntakeEngine().todayWater()

        if savedWater > 0 {

            waterAmount =

                savedWater

        }

        // MARK: - Profile

        if let existingProfileHistory =

            PersistenceService

                .loadCurrentProfileHistory() {

            self.profile =

                existingProfileHistory.profile

            self.currentProfileVersionID =

                existingProfileHistory.id

            self.profileHistory =

                [

                    existingProfileHistory

                ]

            print(

                "👤 Existing profile version loaded:"

            )

            print(

                existingProfileHistory.id

            )

        } else {
            // This transient value cannot create a user profile or start setup.
            // The first-run gate persists only information explicitly entered by the user.
            self.profile = UserProfile(
                name: "", birthDate: Date(), gender: .male,
                height: 0, startWeight: 0, targetWeight: 0,
                activityLevel: .sedentary, eatingStyle: .standard,
                calorieGoal: 0, waterGoal: 0, stepGoal: 0, sleepGoal: 0
            )
            self.currentProfileVersionID = UUID()
            self.profileHistory = []
        }
    }

    func acceptInitialProfile(_ history: UserProfileHistory) {
        profile = history.profile
        currentProfileVersionID = history.id
        profileHistory = [history]
        weight = history.profile.startWeight
    }

    /// Explicit historical L1 import. Call manually during development or from

    /// a dedicated settings action; it is intentionally not part of dashboard refresh.

    /// Explicit historical L1 import. Call manually during development or from
    /// a dedicated settings action; it is intentionally not part of dashboard refresh.
    func backfillAppleHealthHistory(days: Int = 28) async throws {
        guard days > 0 else { return }

        let calendar = Calendar.current
        let end = Date()
        guard let start = calendar.date(byAdding: .day, value: -days, to: end) else {
            return
        }

        // The app previously ran this backfill on every launch. If L1 already
        // contains sleep-stage samples for nearly the full requested window,
        // avoid downloading and persisting the same history again.
        let existingSleepDays = Set(
            l1Repository
                .loadAppleHealthSamples(from: start, to: end)
                .filter { $0.metricType == "HKCategoryTypeIdentifierSleepAnalysis" }
                .map { calendar.startOfDay(for: $0.startDate) }
        )
        if existingSleepDays.count >= max(days - 2, 1) {
            print("ℹ️ Apple Health L1 history already covers \(existingSleepDays.count) sleep days in the requested window; skipping duplicate backfill.")
            return
        }

        let result = try await appleHealthProvider.fetchHistoricalRawData(
            from: start,
            to: end
        )

        // Persist every returned L1 family first. Validation before this call
        // falsely reported missing IDs because the records had not been inserted yet.
        l1Repository.saveAppleHealth(
            samples: result.samples,
            workouts: result.workouts,
            routePoints: result.routePoints
        )

        // Readback validation must run after persistence and compare source UUIDs.
        PersistenceService.validateRawSamplePersistence(result.samples)
        PersistenceService.printDatabaseStatus()
        PersistenceService.printAppleHealthCoverageReport(
            fetchedSamples: result.samples
        )

        print("🍎 Apple Health historical L1 import finished")
        print("Range: \(result.queriedFrom) → \(result.queriedTo)")
        print("Raw samples returned: \(result.samples.count)")
        print("Raw workouts returned: \(result.workouts.count)")
        print("Raw route points returned: \(result.routePoints.count)")
        print("Fetched at: \(result.fetchedAt)")
    }

    var bodyBatteryLevel: Int? = PreferredHealthDevice.current == .appleWatch
        ? nil : L2BodyBatteryEngine().level(for: Date())

    // MARK: - Current Values

    var waterAmount:

        Double = 0

    // MARK: - Activity

    var steps: Int = 0

    var activeEnergy: Int = 0

    var restingEnergy: Int = 0

    private(set) var activitiesData:

        ActivitiesData = .empty

    private(set) var stepsSourceLabel = "Apple Health"
    private(set) var distanceSourceLabel = "Apple Health"
    private(set) var activeEnergySourceLabel = "Apple Health"
    private(set) var restingEnergySourceLabel = "Apple Health"

    private(set) var workoutHistoryData:

        [ActivityWorkout] = []

    var activities:

        [ActivityWorkout] {

        activitiesData.workouts

    }

    var workoutCalories:

        Int {

        activitiesData.workoutCalories

    }

    var dailyMovementCalories:

        Int {

        activitiesData.dailyMovementCalories

    }

    var walkingRunningDistanceKm:

        Double {

        activitiesData.walkingRunningDistanceKm

    }

    var activityHistory:

        [DailyActivityData] {

        activitiesData.history

    }

    var workoutHistory:

        [ActivityWorkout] {

        workoutHistoryData

    }

    // MARK: - Sleep

    var sleepHours: Double = 0

    var primeSleepHours:

        Double = 0

    var deepSleep:

        TimeInterval = 0

    var coreSleep:

        TimeInterval = 0

    /// Legacy compatibility only. Apple Core is included in Light Sleep; no Core UI is shown.
    var hasCoreSleepData: Bool = false

    /// Light sleep is source-specific; nil means the selected source did not provide it.
    var lightSleep: TimeInterval? = nil

    var lightSleepPercentage: Double? = nil

    var remSleep:

        TimeInterval = 0

    var awakeTime:

        TimeInterval = 0

    var timeInBed:

        TimeInterval = 0

    var deepSleepPercentage:

        Double = 0

    var coreSleepPercentage:

        Double = 0

    var remSleepPercentage:

        Double = 0

    var sleepEfficiency:

        Double = 0

    // MARK: - Heart

    var restingHeartRate: Int = 0

    // MARK: - Night Metrics

    var nightAverageHeartRate: Double = 0

    var hasNightAverageHeartRateData: Bool = false

    var nightAverageHeartRateSource: String = "No Data"

    var hrv:

        Double = 0

    var hasHRVData:

        Bool = false

    var hrvSource: String = "No Data"

    var spo2:

        Double = 0

    var hasSpO2Data:

        Bool = false

    var spo2Source: String = "No Data"

    var respiratoryRateSource: String = "No Data"

    var sleepSource: String = "No Data"

    var respiratoryRate:

        Double = 0

    var hasRespiratoryRateData:

        Bool = false

    // MARK: - Body

    var weight: Double = 0

    // MARK: - Targets

    var waterTarget: Double {

        Double(

            profile.waterGoal

        ) / 1000.0

    }

    var stepsTarget: Int { profile.stepGoal }
    var energyTarget: Int { profile.calorieGoal }
    var sleepTarget: Double { profile.sleepGoal }
    var weightTarget: Double { profile.targetWeight }

    // MARK: - Profile Update

    func updateProfile(

        _ newProfile: UserProfile

    ) {
        defer { ReminderService.mealsChanged() }


        let now =

            Date()

        // Close the current profile version.

        let closedProfileHistory =

            UserProfileHistory(

                id:

                    currentProfileVersionID,

                validFrom:

                    profileHistory

                        .last?

                        .validFrom

                        ?? now,

                validTo:

                    now,

                profile:

                    profile

            )

        PersistenceService

            .saveProfileHistory(

                closedProfileHistory

            )

        // Create a new profile version.

        let newProfileVersionID =

            UUID()

        let newProfileHistory =

            UserProfileHistory(

                id:

                    newProfileVersionID,

                validFrom:

                    now,

                validTo:

                    nil,

                profile:

                    newProfile

            )

        // Update in-memory state.

        profile =

            newProfile

        currentProfileVersionID =

            newProfileVersionID

        profileHistory.append(

            closedProfileHistory

        )

        profileHistory.append(

            newProfileHistory

        )

        // Persist the new current version.

        PersistenceService

            .saveProfileHistory(

                newProfileHistory

            )

        print(

            "👤 Profile updated"

        )

        print(

            "Previous profile version:",

            closedProfileHistory.id

        )

        print(

            "New profile version:",

            newProfileVersionID

        )

    }

    // MARK: - Water

    func updateWater(

        by amount: Double

    ) {

        waterAmount =

            max(

                0,

                PersistenceService.loadWater() + amount

            )

        PersistenceService.saveWater(waterAmount)
        waterAmount = L2IntakeEngine().todayWater()

    }

    // MARK: - Refresh

    @MainActor

    func refresh(includeGarminDailySummary: Bool = false) async {
        guard AccountService.shared.canUseLocalData, !profileHistory.isEmpty else { return }

        // Keep HealthKit's merged snapshot for Automatic mode. An explicitly
        // selected watch is published only after its L2 readback is ready.
        var providerActivitiesSnapshot: ActivitiesData?

        let diagnosticID = String(UUID().uuidString.prefix(6))

        let diagnosticStart = Date()

        print("""

        🧪 [HEALTHSTORE \(diagnosticID)] REFRESH ENTER

        cancelled=\(Task.isCancelled)

        time=\(diagnosticStart)

        """)

        waterAmount =

            L2IntakeEngine().todayWater()

        // Run Garmin NightMetrics independently of this refresh task. SwiftUI may

        // cancel/restart a .task while another refresh is running; a structured

        // async-let would then cancel the URLSession request and lose SpO₂/respiration.

        async let garminDailySummary: Void = refreshGarminDailySummary(
            enabled: includeGarminDailySummary || activityDevice == .garminWatch,
            date: diagnosticStart
        )

        let garminNightMetricsTask = Task {

            await GarminHealthClient.shared.fetchNightMetrics(for: Date())

        }

        // =================================================

        // MARK: - Activities

        // =================================================

        //

        // Activities are now loaded entirely from Apple Health.

        //

        // HealthKit

        //     ↓

        // AppleHealthProvider

        //     ↓

        // activitiesData

        //

        do {

            let providerSnapshot: ActivitiesData
            let allWorkouts: [ActivityWorkout]
            if PreferredHealthDevice.current == .automatic {
                async let todayActivities = appleHealthProvider.fetchTodayActivities()
                async let sevenDayHistory = appleHealthProvider.fetchSevenDayActivityHistory()
                async let sevenDayWorkouts = appleHealthProvider.fetchSevenDayWorkouts()
                let (today, history, fetchedWorkouts) = try await (
                    todayActivities,
                    sevenDayHistory,
                    sevenDayWorkouts
                )
                allWorkouts = fetchedWorkouts
                providerSnapshot = ActivitiesData(
                    steps: today.steps,
                    stepsGoal: today.stepsGoal,
                    walkingRunningDistanceKm: today.walkingRunningDistanceKm,
                    activeCalories: today.activeCalories,
                    workoutCalories: today.workoutCalories,
                    dailyMovementCalories: today.dailyMovementCalories,
                    restingCalories: today.restingCalories,
                    workouts: today.workouts,
                    history: history
                )
            } else {
                // L2 supplies these metrics for an explicitly selected watch.
                // Avoid fetching HealthKit's merged activity and seven-day
                // history aggregates when they will be discarded immediately.
                async let todayActivities = appleHealthProvider.fetchTodayActivities()
                async let sevenDayWorkouts = appleHealthProvider.fetchSevenDayWorkouts()
                let (today, fetchedWorkouts) = try await (todayActivities, sevenDayWorkouts)
                allWorkouts = fetchedWorkouts

                let calendar = Calendar.current
                let todayStart = calendar.startOfDay(for: Date())
                let history = (0..<7).compactMap { offset -> DailyActivityData? in
                    guard let date = calendar.date(byAdding: .day, value: -offset, to: todayStart) else {
                        return nil
                    }
                    let dayWorkouts = fetchedWorkouts.filter { calendar.isDate($0.startDate, inSameDayAs: date) }
                    return DailyActivityData(
                        id: date,
                        date: date,
                        steps: 0,
                        activeCalories: 0,
                        restingCalories: 0,
                        walkingRunningDistanceKm: 0,
                        workoutCalories: dayWorkouts.reduce(0) { $0 + $1.calories },
                        workoutCount: dayWorkouts.count
                    )
                }
                let todayWorkouts = fetchedWorkouts.filter { calendar.isDate($0.startDate, inSameDayAs: Date()) }
                providerSnapshot = ActivitiesData(
                    steps: 0,
                    stepsGoal: activitiesData.stepsGoal,
                    walkingRunningDistanceKm: 0,
                    activeCalories: 0,
                    workoutCalories: today.workoutCalories,
                    dailyMovementCalories: today.dailyMovementCalories,
                    restingCalories: 0,
                    workouts: todayWorkouts,
                    history: history
                )
            }

            let activityRawSamples =

                try await

                appleHealthProvider

                    .fetchTodayActivityRawSamples()

            l1Repository.saveAppleHealth(

                samples: activityRawSamples,

                workouts: [],

                routePoints: []

            )

            let heartRawSamples =

                try await

                appleHealthProvider

                    .fetchTodayHeartRawSamples()

            l1Repository.saveAppleHealth(

                samples: heartRawSamples,

                workouts: [],

                routePoints: []

            )

            let rawWorkouts =

                try await

                appleHealthProvider

                    .fetchTodayRawWorkouts()

            l1Repository.saveAppleHealth(

                samples: [],

                workouts: rawWorkouts,

                routePoints: []

            )

            let rawRoutePoints =

                try await

                appleHealthProvider

                    .fetchTodayRawWorkoutRoutePoints()

            print(

                "🗺️ Raw Workout Route Points:",

                rawRoutePoints.count

            )

            l1Repository.saveAppleHealth(

                samples: [],

                workouts: [],

                routePoints: rawRoutePoints

            )

            workoutHistoryData =

                allWorkouts

            providerActivitiesSnapshot = providerSnapshot
            if PreferredHealthDevice.current == .automatic {
                activitiesData = providerSnapshot
                // Automatic mode keeps HealthKit's existing combined result.
                steps = providerSnapshot.steps
                activeEnergy = providerSnapshot.activeCalories
                restingEnergy = providerSnapshot.restingCalories
            }

            // Persist today's workouts.

            let todayStart = Calendar.current.startOfDay(for: Date())
            for activity in allWorkouts where Calendar.current.startOfDay(for: activity.startDate) == todayStart {

                PersistenceService

                    .saveActivity(

                        activity

                    )

            }

            // =================================================

            // MARK: - Activity Diagnostics

            // =================================================

            print(

                "==================================="

            )

            print(

                "🍎 APPLE HEALTH ACTIVITIES"

            )

            print(

                "==================================="

            )

            print(

                "Today's Steps:",

                providerSnapshot.steps

            )

            print(

                "Today's Workouts:",

                activities.count

            )

            print(

                "Workout Calories:",

                workoutCalories,

                "kcal"

            )

            print(

                "Active Energy:",

                activeEnergy,

                "kcal"

            )

            print(

                "Daily Movement:",

                dailyMovementCalories,

                "kcal"

            )

            print(

                "Walking / Running:",

                walkingRunningDistanceKm,

                "km"

            )

            print(

                "7-Day Activity History:",

                activityHistory.count,

                "days"

            )

            print(

                "7-Day Workout History:",

                workoutHistoryData.count,

                "workouts"

            )

            for activity in activities {

                print(

                    "•",

                    activity.activityName,

                    "|",

                    activity.formattedDuration,

                    "|",

                    activity.formattedCalories,

                    "|",

                    activity.startDate

                )

            }

            print(

                "==================================="

            )

        } catch {

            // Activity data is now HealthKit-backed.

            // Keep the last known activity values if the

            // current refresh fails.

            print(

                "⚠️ Apple Health Activity refresh failed:"

            )

            print(

                error

            )

            print(

                "ℹ️ Keeping last known Activity data."

            )

        }

        // =================================================

        // MARK: - Apple Health Daily Metrics

        // =================================================

        //

        // Sleep, heart, body and the remaining daily metrics

        // are loaded independently from Activities.

        //

        do {

            let metrics =

                try await

                appleHealthProvider

                    .fetchDailyMetrics(

                        for:

                            Date()

                    )

            // MARK: - Resting Energy

            if PreferredHealthDevice.current == .automatic {
                restingEnergy = metrics.restingCaloriesBurned
            }

            // Active Energy remains sourced from Activities.

            // Sleep is owned by persisted L2 records below. The provider no longer

            // runs its legacy HealthKit sleep calculator in the daily metrics path.

            // MARK: - Heart

            restingHeartRate =

                metrics.restingHeartRate

            // MARK: - Body

            weight =

                metrics.weight

            // MARK: - Night Metrics

            hrv =

                metrics.hrv

            hasHRVData =

                metrics.hasHRVData

            hrvSource = hasHRVData ? "Apple Health" : "No Data"

            // Reset the source labels before applying Garmin fallbacks.

            nightAverageHeartRateSource = hasNightAverageHeartRateData

                ? "Apple Health"

                : "No Data"

            spo2 =

                metrics.spo2

            hasSpO2Data =

                metrics.hasSpO2Data

            spo2Source = hasSpO2Data ? "Apple Health" : "No Data"

            respiratoryRate =

                metrics.respiratoryRate

            hasRespiratoryRateData =

                metrics.hasRespiratoryRateData

            respiratoryRateSource = hasRespiratoryRateData

                ? "Apple Health"

                : "No Data"

            // Garmin fallback: Apple Health commonly has no Apple Watch source

            // for these metrics. Never replace a valid HealthKit value.

            if let garminMetrics = await garminNightMetricsTask.value {

                if !hasHRVData, let value = garminMetrics.averageHRV {

                    hrv = value

                    hasHRVData = true

                    hrvSource = "Garmin Connect"

                    print("🌙 NightMetrics HRV source: Garmin Connect (\(value) ms)")

                }

                if !hasNightAverageHeartRateData, let value = garminMetrics.averageHeartRate {

                    nightAverageHeartRate = value

                    hasNightAverageHeartRateData = true

                    nightAverageHeartRateSource = "Garmin Connect"

                    print("🌙 NightMetrics night-average heart rate source: Garmin Connect (\(value) bpm)")

                }

                if !hasSpO2Data, let value = garminMetrics.averageSpO2 {

                    spo2 = value

                    hasSpO2Data = true

                    spo2Source = "Garmin Connect"

                    print("🌙 NightMetrics SpO₂ source: Garmin Connect (\(value)%)")

                }

                if !hasRespiratoryRateData, let value = garminMetrics.averageRespiratoryRate {

                    respiratoryRate = value

                    hasRespiratoryRateData = true

                    respiratoryRateSource = "Garmin Connect"

                    print("🌙 NightMetrics respiratory-rate source: Garmin Connect (\(value)/min)")

                }

            }

            // Read the explicit HealthKit additions/deletions before calculating L2.
            // A failed query leaves the local checkpoint available for retry.
            if let state = l1Repository.loadSleepSyncState() {
                do {
                    let changes = try await appleHealthProvider.fetchSleepChanges(
                        anchor: state.anchor,
                        initialImportStart: Date().addingTimeInterval(-30 * 86_400)
                    )
                    try Task.checkCancellation()
                    let committed = l1Repository.applySleepChanges(
                        samples: changes.samples, deletedIDs: changes.deletedIDs,
                        expectedAnchor: state.anchor, nextAnchor: changes.nextAnchor
                    )
                    print("🌙 L1 sleep changes: added=\(changes.samples.count), deleted=\(changes.deletedIDs.count), committed=\(committed)")
                } catch {
                    print("⚠️ L1 sleep change query failed: \(error)")
                }
            }
            await garminDailySummary
            let sleepSync = l1Repository.loadSleepSyncState()

            let l2EndDate = Date()

            let l2StartDate = Calendar.current.date(byAdding: .day, value: -28, to: l2EndDate) ?? l2EndDate

            let l2DateFormatter = DateFormatter()

            l2DateFormatter.locale = Locale(identifier: "en_US_POSIX")

            l2DateFormatter.calendar = Calendar(identifier: .gregorian)

            l2DateFormatter.timeZone = Calendar.current.timeZone

            l2DateFormatter.dateFormat = "yyyy-MM-dd"

            let l2Request = L2ProcessingRequest(

                startDate: l2StartDate,

                endDate: l2EndDate,

                garminDataType: "",

                garminStartDate: l2DateFormatter.string(from: l2StartDate),

                garminEndDate: l2DateFormatter.string(from: l2EndDate)

            )

            // MARK: - L2 Processing

            // Historical sleep summaries are already persisted in L2. Backfill
            // the full window only when no sleep-v2 records exist yet; on normal
            // refreshes recalculate a recent window that includes overnight
            // sessions and late HealthKit/Garmin syncs.
            let existingSleepRecords = L2Repository()
                .load(from: l2StartDate, to: l2EndDate)
                .filter { $0.calculationVersion == "sleep-v2" }
            let recentSleepStart = Calendar.current.date(
                byAdding: .day,
                value: -3,
                to: l2EndDate
            ) ?? l2StartDate
            // Repair previously persisted duplicate/flattened-DTO results once,
            // using local L1 only. Subsequent refreshes keep the recent window.
            let sleepRepairKey = "l2SleepDuplicateAndDTORepair.v1.completed"
            let needsSleepRepair = !UserDefaults.standard.bool(forKey: sleepRepairKey)
            let normalSleepStart = existingSleepRecords.isEmpty || needsSleepRepair
                ? l2StartDate
                : max(l2StartDate, recentSleepStart)
            let sleepStartDate = min(normalSleepStart, sleepSync?.dirtyFrom ?? normalSleepStart)
            let sleepRequest = L2ProcessingRequest(
                startDate: sleepStartDate,
                endDate: l2EndDate,
                garminDataType: "",
                garminStartDate: l2DateFormatter.string(from: min(l2StartDate, sleepStartDate)),
                garminEndDate: l2DateFormatter.string(from: l2EndDate)
            )

            let sleepResults = L2Engine().processSleepBatch(
                for: sleepRequest, garminHistoryStart: l2StartDate
            )
            if needsSleepRepair, let sleepResults, !sleepResults.isEmpty {
                UserDefaults.standard.set(true, forKey: sleepRepairKey)
                print("✅ L2 sleep repair completed from persisted L1 (28-day window; no historical network fetch).")
            }

            // 2. Diğer desteklenen günlük metrikleri L1'den okuyup L2'ye yaz.

            _ = L2DailyMetricsEngine().process(

                from: l2StartDate,

                to: l2EndDate

            )

            // Activity screens read from L2 using the user's preferred watch.
            applyUnambiguousL2ActivityReadback(
                from: l2StartDate,
                to: l2EndDate,
                providerSnapshot: providerActivitiesSnapshot
            )

            // Night vitals are calculated from persisted Apple/Garmin L1 records.
            // Timestamped samples remain hourly; source summaries stay nightly.
            let existingNightMetrics = L2Repository()
                .load(from: l2StartDate, to: l2EndDate)
                .contains { $0.calculationVersion == L2NightMetricsEngine.calculationVersion }
            let normalNightStart = existingNightMetrics ? sleepStartDate : min(l2StartDate, sleepStartDate)
            let nightContextStart = sleepSync?.dirtyFrom.flatMap {
                Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: $0))
            }
            let nightResults = L2NightMetricsEngine().processBatch(
                from: min(normalNightStart, nightContextStart ?? normalNightStart),
                to: l2EndDate
            )
            if sleepResults != nil, nightResults != nil,
               sleepSync?.dirtyFrom != nil, let anchor = sleepSync?.anchor {
                l1Repository.completeSleepRebuild(anchor: anchor)
            }

            // Compatibility facade: publish the persisted L2 nightly summaries
            // to existing cards while their screen migration proceeds.
            let nightReadback = L2Repository()
            // Use one date for sleep and all four vitals, even across midnight.
            let summaryDate = l2EndDate
            print("🌙 L2 readback requested day: \(l2DateFormatter.string(from: summaryDate))")
            nightAverageHeartRate = 0
            hasNightAverageHeartRateData = false
            nightAverageHeartRateSource = "No Data"
            hrv = 0
            hasHRVData = false
            hrvSource = "No Data"
            spo2 = 0
            hasSpO2Data = false
            spo2Source = "No Data"
            respiratoryRate = 0
            hasRespiratoryRateData = false
            respiratoryRateSource = "No Data"
            if let summary = nightReadback.loadNightMetricSummary(metricKey: "heartRate", for: summaryDate),
               let value = summary.average {
                nightAverageHeartRate = value
                hasNightAverageHeartRateData = true
                nightAverageHeartRateSource = summary.source == "GarminConnect" ? "Garmin Connect" : "Apple Health"
            }
            if let summary = nightReadback.loadNightMetricSummary(metricKey: "hrv", for: summaryDate),
               let value = summary.average {
                hrv = value
                hasHRVData = true
                hrvSource = summary.source == "GarminConnect" ? "Garmin Connect" : "Apple Health"
            }
            if let summary = nightReadback.loadNightMetricSummary(metricKey: "spo2", for: summaryDate),
               let value = summary.average {
                spo2 = value
                hasSpO2Data = true
                spo2Source = summary.source == "GarminConnect" ? "Garmin Connect" : "Apple Health"
            }
            if let summary = nightReadback.loadNightMetricSummary(metricKey: "respiratoryRate", for: summaryDate),
               let value = summary.average {
                respiratoryRate = value
                hasRespiratoryRateData = true
                respiratoryRateSource = summary.source == "GarminConnect" ? "Garmin Connect" : "Apple Health"
            }

            print(

                "🍎 Apple Health Provider loaded successfully"

            )

            // L2 is the sole source for sleep metrics. Do not fall back to

            // provider-derived sleep values if the persisted summary is unavailable.

            if let l2Sleep = L2Repository().loadSleepSummary(for: summaryDate),

               l2Sleep.hasData {

                sleepHours = l2Sleep.totalSleepSeconds / 3600

                sleepSource = l2Sleep.source.hasPrefix("Garmin")

                    ? "Garmin Connect"

                    : "Apple Health"

                primeSleepHours = (l2Sleep.primeSleepSeconds ?? 0) / 3600

                deepSleep = l2Sleep.deepSleepSeconds ?? 0

                // Core is folded into the app's shared Light Sleep metric by L2.
                // Keep legacy storage fields empty so stale Core rows cannot surface.
                coreSleep = 0

                hasCoreSleepData = false

                lightSleep = l2Sleep.lightSleepSeconds

                lightSleepPercentage = l2Sleep.lightPercentage

                remSleep = l2Sleep.remSleepSeconds ?? 0

                awakeTime = l2Sleep.awakeSeconds ?? 0

                timeInBed = l2Sleep.timeInBedSeconds ?? 0

                deepSleepPercentage = l2Sleep.deepPercentage ?? 0

                coreSleepPercentage = 0

                remSleepPercentage = l2Sleep.remPercentage ?? 0

                sleepEfficiency = l2Sleep.sleepEfficiencyPercent ?? 0

                // L2 summary is now the sole source for all HealthStore sleep fields.

            } else {

                sleepHours = 0

                sleepSource = "No Data"

                primeSleepHours = 0

                deepSleep = 0

                coreSleep = 0

                hasCoreSleepData = false

                lightSleep = nil

                lightSleepPercentage = nil

                remSleep = 0

                awakeTime = 0

                timeInBed = 0

                deepSleepPercentage = 0

                coreSleepPercentage = 0

                remSleepPercentage = 0

                sleepEfficiency = 0

                print("⚠️ L2 sleep summary unavailable/empty; sleep metrics set to No Data.")

            }

            print(

                "🍎 Apple Health Provider loaded successfully"

            )

            // =================================================

            // MARK: - Night Metrics Diagnostics

            // =================================================

            print(

                "==================================="

            )

            print(

                "❤️ HealthStore Night Metrics"

            )

            print(

                "==================================="

            )

            print(

                "HRV:",

                hrv,

                "ms"

            )

            print(

                "HRV Data:",

                hasHRVData

            )

            print(

                "SpO2:",

                spo2,

                "%"

            )

            print(

                "SpO2 Data:",

                hasSpO2Data

            )

            print(

                "Respiratory Rate:",

                respiratoryRate,

                "breaths/min"

            )

            print(

                "Respiratory Rate Data:",

                hasRespiratoryRateData

            )

            print(

                "==================================="

            )

            // =================================================

            // MARK: - General Diagnostics

            // =================================================

            print(

                "==================================="

            )

            print(

                "✅ HealthStore refreshed"

            )

            print(

                "Steps:",

                steps

            )

            print(

                "Active Energy:",

                activeEnergy,

                "kcal"

            )

            print(

                "Resting Energy:",

                restingEnergy,

                "kcal"

            )

            print(

                "Sleep:",

                sleepHours

            )

            print(

                "Prime Sleep (00:00–03:00):",

                primeSleepHours,

                "h"

            )

            print(

                "Deep Sleep:",

                deepSleep / 60,

                "min"

            )

            print(

                "Light Sleep:",

                (lightSleep ?? 0) / 60,

                "min"

            )

            print(

                "REM Sleep:",

                remSleep / 60,

                "min"

            )

            print(

                "Awake Time:",

                awakeTime / 60,

                "min"

            )

            print(

                "Time in Bed:",

                timeInBed / 3600,

                "h"

            )

            print(

                "Sleep Efficiency:",

                sleepEfficiency,

                "%"

            )

            print(

                "Resting Heart Rate:",

                restingHeartRate

            )

            print(

                "Weight:",

                weight

            )

            print(

                "Water:",

                waterAmount,

                "L"

            )

        } catch {

            // An Apple Health daily-metrics failure must NOT

            // destroy valid Activity data.

            //

            // Keep the last known Apple Health values.

            print(

                "⚠️ Apple Health daily metrics refresh failed:"

            )

            print(

                error

            )

            print(

                "ℹ️ Activity data remains available from Apple Health."

            )

        }

        // =================================================

        // MARK: - Persistence

        // =================================================

        let snapshot =

            dailySnapshot

        PersistenceService

            .saveDailySnapshot(

                snapshot

            )

        print(

            "💾 Daily snapshot saved to SQLite"

        )

        // =================================================

        // MARK: - Debug Database Verification

        // =================================================

        PersistenceService

            .printDatabaseStatus()

        print("""

        🧪 [HEALTHSTORE \(diagnosticID)] REFRESH EXIT

        cancelled=\(Task.isCancelled)

        elapsed=\(String(format: "%.2f", Date().timeIntervalSince(diagnosticStart)))s

        """)

    }

    // MARK: - Daily Metrics

    var dailyMetrics: DailyHealthMetrics {
        dailyMetrics(for: Date())
    }

    private func dailyMetrics(for date: Date) -> DailyHealthMetrics {

        DailyHealthMetrics(

            date:

                date,

            // MARK: Activity & Nutrition

            steps:

                steps,

            waterIntake:

                Int(

                    waterAmount * 1000

                ),

            calorieIntake:

                calorieIntake(for: date),

            activeCaloriesBurned:

                activeEnergy,

            restingCaloriesBurned:

                restingEnergy,

            // MARK: Sleep

            sleepHours:

                sleepHours,

            primeSleepHours:

                primeSleepHours,

            deepSleep:

                deepSleep,

            coreSleep:

                coreSleep,

            lightSleep:

                lightSleep,

            lightSleepPercentage:

                lightSleepPercentage,

            remSleep:

                remSleep,

            awakeTime:

                awakeTime,

            timeInBed:

                timeInBed,

            deepSleepPercentage:

                deepSleepPercentage,

            coreSleepPercentage:

                coreSleepPercentage,

            remSleepPercentage:

                remSleepPercentage,

            sleepEfficiency:

                sleepEfficiency,

            // MARK: Heart

            restingHeartRate:

                restingHeartRate,

            nightAverageHeartRate:

                nightAverageHeartRate,

            // MARK: Night Metrics

            hrv:

                hrv,

            hasHRVData:

                hasHRVData,

            spo2:

                spo2,

            hasSpO2Data:

                hasSpO2Data,

            respiratoryRate:

                respiratoryRate,

            hasRespiratoryRateData:

                hasRespiratoryRateData,

            // MARK: Body

            weight:

                weight

        )

    }

    // MARK: - Daily Score

    var dailyScores: L2HealthScores {
        dailyScores(for: Date())
    }

    private func dailyScores(for date: Date) -> L2HealthScores {
        let water = HealthScoreCalculator.liquidScore(current: waterAmount, target: waterTarget)
        let activity = HealthScoreCalculator.activitiesScore(currentSteps: steps, targetSteps: stepsTarget)
        let sleep = sleepScore(for: date).score
        return L2HealthScoreEngine().resolve(for: date, water: water, activity: activity, sleep: sleep)
    }

    var sleepScoreSummary: L2SleepScoreSummary {
        // Reading the published values keeps the score presentation observing refreshes.
        _ = sleepHours
        _ = hrv
        _ = nightAverageHeartRate
        return sleepScore(for: Date())
    }

    private func sleepScore(for date: Date) -> L2SleepScoreSummary {
        L2SleepScoreEngine().resolve(for: date)
    }

    var dailyEnergyBalance: L2EnergyBalance {
        _ = MealLogState.shared.revision
        let date = Date()
        return energyBalance(
            for: date,
            intake: calorieIntake(for: date),
            active: activeEnergy,
            resting: restingEnergy
        )
    }

    private func calorieIntake(for date: Date) -> Int {
        Int(L2IntakeEngine().nutrition(for: date).calories)
    }

    private func energyBalance(for date: Date, intake: Int, active: Int, resting: Int) -> L2EnergyBalance {
        L2EnergyBalanceEngine().resolve(for: date, intake: intake, active: active, resting: resting)
    }

    // MARK: - Daily Snapshot

    var dailySnapshot: DailyHealthSnapshot {
        let date = Date()
        let metrics = dailyMetrics(for: date)
        return DailyHealthSnapshot(
            date: date,
            profile: profile,
            profileVersionID: currentProfileVersionID,
            metrics: metrics,
            energyBalance: energyBalance(
                for: date, intake: metrics.calorieIntake,
                active: metrics.activeCaloriesBurned, resting: metrics.restingCaloriesBurned
            ),
            healthScore: dailyScores(for: date).total
        )
    }

    private func refreshGarminDailySummary(enabled: Bool, date: Date) async {
        bodyBatteryLevel = PreferredHealthDevice.current == .appleWatch
            ? nil : L2BodyBatteryEngine().level(for: date)
        guard enabled else { return }
        do {
            _ = try await GarminHealthClient.shared.fetchDailySummary(date: date)
            bodyBatteryLevel = PreferredHealthDevice.current == .appleWatch
                ? nil : L2BodyBatteryEngine().level(for: date)
        } catch {
            print("⚠️ Garmin daily summary refresh failed: \(error)")
        }
    }

    private var activityDevice: PreferredHealthDevice {
        if !AppHealthSync.isEnabled && PreferredHealthDevice.current == .automatic {
            return .garminWatch
        }
        return PreferredHealthDevice.current
    }

    private func applyUnambiguousL2ActivityReadback(
        from startDate: Date,
        to endDate: Date,
        providerSnapshot: ActivitiesData?
    ) {
        guard activityDevice != .automatic else {
            // Keep HealthKit's existing combined result until the user selects
            // a preferred wearable explicitly.
            return
        }
        var calendar = Calendar.autoupdatingCurrent
        calendar.timeZone = .current
        let records = L2Repository().load(from: startDate, to: endDate).filter {
            $0.calculationVersion == L2DailyMetricsEngine.version &&
            [
                "activity.steps", "activity.distance_walking_running", "energy.active", "energy.resting",
                "heart.rate.resting", "body.weight"
            ].contains($0.metricKey)
        }
        let grouped = Dictionary(grouping: records) { record in
            "\(calendar.startOfDay(for: record.periodStart).timeIntervalSince1970)|\(record.metricKey)"
        }
        let selectedByDayAndMetric: [String: L2MetricRecord] = grouped.reduce(into: [:]) { result, entry in
            guard !entry.value.isEmpty else { return }
            let preferred = activityDevice
            let matching = entry.value.filter { record in
                switch preferred {
                case .automatic:
                    return false
                case .garminWatch:
                    return sourceIsGarmin(record)
                case .appleWatch:
                    return sourceIsAppleWatch(record)
                }
            }
            // An explicit device selection is strict: do not silently substitute
            // the other watch or a phone/unknown source. Never add sources.
            guard let selected = matching.max(by: { lhs, rhs in
                let lhsDirect = lhs.source == L2DailyMetricsEngine.garminDailySource
                let rhsDirect = rhs.source == L2DailyMetricsEngine.garminDailySource
                if lhsDirect != rhsDirect { return rhsDirect }
                return lhs.calculatedAt < rhs.calculatedAt
            }) else { return }
            result[entry.key] = selected
        }
        func record(_ key: String, on date: Date) -> L2MetricRecord? {
            let day = calendar.startOfDay(for: date).timeIntervalSince1970
            return selectedByDayAndMetric["\(day)|\(key)"]
        }
        func value(_ key: String, on date: Date) -> Double? {
            record(key, on: date)?.value
        }
        func label(for record: L2MetricRecord?) -> String {
            guard let record else { return "No selected watch data" }
            if sourceIsGarmin(record) { return "Garmin Connect" }
            if sourceIsAppleWatch(record) { return "Apple Watch" }
            return "Apple Health"
        }

        let base = providerSnapshot ?? activitiesData
        let today = Date()
        var history = base.history
        if activityDevice == .garminWatch {
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: today)),
                      record("activity.steps", on: day) != nil,
                      !history.contains(where: { calendar.isDate($0.date, inSameDayAs: day) }) else { continue }
                history.append(DailyActivityData(
                    id: day, date: day, steps: 0, activeCalories: 0, restingCalories: 0,
                    walkingRunningDistanceKm: 0, workoutCalories: 0, workoutCount: 0
                ))
            }
            history.sort { $0.date < $1.date }
        }
        let updatedHistory = history.map { day -> DailyActivityData in
            DailyActivityData(
                id: day.id,
                date: day.date,
                steps: value("activity.steps", on: day.date).map { Int($0.rounded()) } ?? 0,
                activeCalories: value("energy.active", on: day.date).map { Int($0.rounded()) } ?? 0,
                restingCalories: value("energy.resting", on: day.date).map { Int($0.rounded()) } ?? 0,
                walkingRunningDistanceKm: value("activity.distance_walking_running", on: day.date).map { $0 / 1000 } ?? 0,
                workoutCalories: day.workoutCalories,
                workoutCount: day.workoutCount
            )
        }
        activitiesData = ActivitiesData(
            steps: value("activity.steps", on: today).map { Int($0.rounded()) } ?? 0,
            stepsGoal: base.stepsGoal,
            walkingRunningDistanceKm: value("activity.distance_walking_running", on: today).map { $0 / 1000 } ?? 0,
            activeCalories: value("energy.active", on: today).map { Int($0.rounded()) } ?? 0,
            workoutCalories: base.workoutCalories,
            dailyMovementCalories: base.dailyMovementCalories,
            restingCalories: value("energy.resting", on: today).map { Int($0.rounded()) } ?? 0,
            workouts: base.workouts,
            history: updatedHistory
        )
        steps = activitiesData.steps
        activeEnergy = activitiesData.activeCalories
        restingEnergy = activitiesData.restingCalories
        stepsSourceLabel = label(for: record("activity.steps", on: today))
        distanceSourceLabel = label(for: record("activity.distance_walking_running", on: today))
        activeEnergySourceLabel = label(for: record("energy.active", on: today))
        restingEnergySourceLabel = label(for: record("energy.resting", on: today))
        if let value = value("heart.rate.resting", on: today), value.isFinite {
            restingHeartRate = Int(value.rounded())
        }
        if let value = value("body.weight", on: today), value.isFinite {
            weight = value
        }
        print("🧮 L2 daily readback: applied \(selectedByDayAndMetric.count) preferred-source day/metric values; preferred=\(activityDevice.displayName); values are never summed across sources.")
    }

    private func sourceIsGarmin(_ record: L2MetricRecord) -> Bool {
        let source = record.source.lowercased()
        let name = sourceName(from: record)?.lowercased() ?? ""
        return source.contains("garmin") || name.contains("garmin")
    }

    private func sourceIsAppleWatch(_ record: L2MetricRecord) -> Bool {
        let name = sourceName(from: record)?.lowercased() ?? ""
        return name.contains("apple watch") || name == "watch"
    }

    private func sourceName(from record: L2MetricRecord) -> String? {
        guard let data = record.metadataJSON?.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object["sourceName"] as? String
    }

}
