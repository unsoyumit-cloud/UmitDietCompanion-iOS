//
//  AppleHealthProvider.swift
//  UmitDietCompanion
//

import Foundation
import HealthKit
import CoreLocation

/// Reads health data from Apple Health (HealthKit)
/// and converts it into normalized application models.
final class AppleHealthProvider: HealthDataProvider {

    private let healthKit =
        HealthKitService()

    // MARK: - Daily Metrics

    func fetchDailyMetrics(
        for date: Date
    ) async throws -> DailyHealthMetrics {

        // MARK: - Authorization

        try await healthKit.requestAuthorization()

        // MARK: - Night Metrics Diagnostic

        await healthKit.diagnoseNightMetrics(
            for:
                date
        )

        // MARK: - Seven Day Metrics Diagnostic

        await healthKit.diagnoseSevenDayNightMetrics(
            endingAt:
                date
        )

        // MARK: - Basic Health Data

        let steps =
            try await
            healthKit.getStepCount(
                for:
                    date
            )

        // Sleep is calculated from persisted L1 by L2Engine. This provider
        // intentionally does not query or calculate sleep metrics.

        let activeEnergy =
            try await
            healthKit.getActiveEnergy(
                for:
                    date
            )

        let restingEnergy =
            try await
            healthKit.getRestingEnergy(
                for:
                    date
            )

        let restingHeartRate =
            try await
            healthKit.getRestingHeartRate()

        let weight =
            try await
            healthKit.getLatestWeight()

        // MARK: - Night Metrics

        let nightMetrics =
            try await
            healthKit.getLastNightMetrics(
                for:
                    date
            )

        // MARK: - Debug

        print(
            "==================================="
        )

        print(
            "🍎 Apple Health Provider"
        )

        print(
            "==================================="
        )

        print(
            "Date:",
            date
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
            "Resting Heart Rate:",
            restingHeartRate,
            "bpm"
        )

        print(
            "Night Average HR:",
            nightMetrics.averageHeartRate,
            "bpm"
        )

        print(
            "Night Average HRV:",
            nightMetrics.averageHRV,
            "ms"
        )

        print(
            "7-Day Average HRV:",
            nightMetrics.sevenDayAverageHRV,
            "ms"
        )

        print(
            "Average SpO2:",
            nightMetrics.averageSpO2,
            "%"
        )

        print(
            "Minimum SpO2:",
            nightMetrics.minimumSpO2,
            "%"
        )

        print(
            "Average Respiratory Rate:",
            nightMetrics.averageRespiratoryRate,
            "breaths/min"
        )

        print(
            "Minimum Respiratory Rate:",
            nightMetrics.minimumRespiratoryRate,
            "breaths/min"
        )

        print(
            "Sleeping Wrist Temperature:",
            nightMetrics.sleepingWristTemperature
                ?? 0,
            "°C"
        )

        print(
            "Breathing Disturbances:",
            nightMetrics.breathingDisturbancesElevated
                as Any
        )

        print(
            "Weight:",
            weight,
            "kg"
        )

        print(
            "==================================="
        )

        // MARK: - Normalized Metrics

        return DailyHealthMetrics(

            // MARK: Identity

            date:
                date,

            // MARK: Activity & Nutrition

            steps:
                steps,

            waterIntake:
                0,

            calorieIntake:
                0,

            activeCaloriesBurned:
                activeEnergy,

            restingCaloriesBurned:
                restingEnergy,

            // MARK: Sleep

            sleepHours:
                0,

            primeSleepHours:
                0,

            deepSleep:
                0,

            coreSleep:
                0,

            remSleep:
                0,

            awakeTime:
                0,

            timeInBed:
                0,

            deepSleepPercentage:
                0,

            coreSleepPercentage:
                0,

            remSleepPercentage:
                0,

            sleepEfficiency:
                0,

            // MARK: Heart

            restingHeartRate:
                restingHeartRate,

            nightAverageHeartRate:
                nightMetrics.averageHeartRate,

            // MARK: HRV

            hrv:
                nightMetrics.averageHRV,

            hasHRVData:
                nightMetrics.hasHRVData,

            sevenDayAverageHRV:
                nightMetrics.sevenDayAverageHRV,

            // MARK: SpO2

            spo2:
                nightMetrics.averageSpO2,

            hasSpO2Data:
                nightMetrics.hasSpO2Data,

            minimumSpO2:
                nightMetrics.minimumSpO2,

            // MARK: Respiratory

            respiratoryRate:
                nightMetrics.averageRespiratoryRate,

            hasRespiratoryRateData:
                nightMetrics.hasRespiratoryRateData,

            minimumRespiratoryRate:
                nightMetrics.minimumRespiratoryRate,

            // MARK: Extensions

            sleepingWristTemperature:
                nightMetrics.sleepingWristTemperature,

            breathingDisturbancesElevated:
                nightMetrics.breathingDisturbancesElevated,

            // MARK: Body

            weight:
                weight
        )
    }


    /// Runs one independent L1 collection family without allowing its failure to
    /// cancel successful sibling families. The failed query should also record its
    /// own QUERY_FAILED outcome at the query boundary whenever that query supports it.
    private func collectL1Family<T>(
        label: String,
        fallback: T,
        operation: () async throws -> T
    ) async -> T {
        do {
            return try await operation()
        } catch {
            print("❌ Apple Health L1 family failed (other families will be retained): \(label): \(error)")
            return fallback
        }
    }

    // MARK: - Historical L1 Collection

    /// Collects all currently supported HealthKit L1 raw data for [startDate, endDate).
    /// Quantity/category samples keep their HealthKit UUID, timestamps, source and metadata.
    /// Workout routes are persisted to the existing route table because the historical
    /// result model intentionally contains only samples and workout summaries.
    func fetchHistoricalRawData(
        from startDate: Date,
        to endDate: Date
    ) async throws -> AppleHealthHistoricalRawData {

        guard startDate < endDate else {
            return AppleHealthHistoricalRawData(
                samples: [], workouts: [], routePoints: [],
                queriedFrom: startDate, queriedTo: endDate,
                fetchedAt: Date()
            )
        }

        try await healthKit.requestAuthorization()

        // Each L1 family is isolated. A failure in (for example) workout-route
        // collection must not discard successful activity, heart, sleep, or quantity
        // samples that were collected in parallel.
        async let activitySamples = collectL1Family(
            label: "activity samples", fallback: [ActivityRawSample]()
        ) {
            try await healthKit.getActivityRawSamples(from: startDate, to: endDate)
        }
        async let heartSamples = collectL1Family(
            label: "heart samples", fallback: [ActivityRawSample]()
        ) {
            try await healthKit.getHeartRawSamples(from: startDate, to: endDate)
        }
        async let workouts = collectL1Family(
            label: "workouts", fallback: [ActivityRawWorkout]()
        ) {
            try await healthKit.getRawWorkouts(from: startDate, to: endDate)
        }
        async let additionalSamples = collectL1Family(
            label: "additional quantity samples", fallback: [ActivityRawSample]()
        ) {
            try await fetchAdditionalQuantitySamples(from: startDate, to: endDate)
        }
        async let sleepSamples = collectL1Family(
            label: "sleep samples", fallback: [ActivityRawSample]()
        ) {
            try await fetchRawSleepSamples(from: startDate, to: endDate)
        }
        async let routePoints = collectL1Family(
            label: "workout route points", fallback: [ActivityRawRoutePoint]()
        ) {
            try await fetchHistoricalWorkoutRoutePoints(from: startDate, to: endDate)
        }

        let (activity, heart, rawWorkouts, additional, sleep, routes) = await (
            activitySamples, heartSamples, workouts,
            additionalSamples, sleepSamples, routePoints
        )

        var byID: [UUID: ActivityRawSample] = [:]
        for sample in activity + heart + additional + sleep {
            byID[sample.id] = sample
        }

        // Collection only: the caller owns persistence of all returned L1 records.
        print("🍎 Historical L1 collected: additional quantity samples=\(additional.count), sleep samples=\(sleep.count), workout route points=\(routes.count)")

        return AppleHealthHistoricalRawData(
            samples: byID.values.sorted { $0.startDate < $1.startDate },
            workouts: rawWorkouts,
            routePoints: routes,
            queriedFrom: startDate,
            queriedTo: endDate,
            fetchedAt: Date()
        )
    }

    // MARK: - Additional Historical Quantity Samples

    private func fetchAdditionalQuantitySamples(
        from startDate: Date,
        to endDate: Date
    ) async throws -> [ActivityRawSample] {
        let store = HKHealthStore()
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate, end: endDate, options: .strictStartDate
        )

        var identifiers: [HKQuantityTypeIdentifier] = [
            .oxygenSaturation,
            .respiratoryRate,
            .bodyMass,
            .bodyFatPercentage,
            .leanBodyMass,
            .waistCircumference
        ]
        if #available(iOS 16.0, *) {
            identifiers.append(.appleSleepingWristTemperature)
        }

        var result: [ActivityRawSample] = []
        let outcomeRepository = L1Repository()
        let dateFormatter = ISO8601DateFormatter()

        for identifier in identifiers {
            let outcomeID = UUID().uuidString

            guard let type = HKObjectType.quantityType(forIdentifier: identifier) else {
                outcomeRepository.saveQueryOutcome(L1QueryOutcome(
                    id: outcomeID,
                    source: "APPLE_HEALTH", dataType: identifier.rawValue,
                    endpoint: "HealthKit HKSampleQuery", rangeStart: dateFormatter.string(from: startDate),
                    rangeEnd: dateFormatter.string(from: endDate), status: .unsupported,
                    returnedCount: nil, fetchedAt: Date(), persistenceStatus: "NOT_APPLICABLE"
                ))
                continue
            }

            let unit: HKUnit
            switch identifier {
            case .oxygenSaturation, .bodyFatPercentage:
                unit = .percent()
            case .respiratoryRate:
                unit = .count().unitDivided(by: .minute())
            case .bodyMass, .leanBodyMass:
                unit = .gramUnit(with: .kilo)
            case .waistCircumference:
                unit = .meterUnit(with: .centi)
            default:
                if #available(iOS 16.0, *), identifier == .appleSleepingWristTemperature {
                    unit = .degreeCelsius()
                } else {
                    continue
                }
            }

            let samples: [HKQuantitySample]
            do {
                samples = try await withCheckedThrowingContinuation { continuation in
                    let query = HKSampleQuery(
                        sampleType: type, predicate: predicate,
                        limit: HKObjectQueryNoLimit,
                        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
                    ) { _, samples, error in
                        if let error {
                            let nsError = error as NSError
                            if nsError.domain == HKError.errorDomain && nsError.code == HKError.Code.errorNoData.rawValue {
                                continuation.resume(returning: [])
                            } else {
                                continuation.resume(throwing: error)
                            }
                            return
                        }
                        continuation.resume(returning: samples as? [HKQuantitySample] ?? [])
                    }
                    store.execute(query)
                }

                outcomeRepository.saveQueryOutcome(L1QueryOutcome(
                    id: outcomeID,
                    source: "APPLE_HEALTH", dataType: identifier.rawValue,
                    endpoint: "HealthKit HKSampleQuery", rangeStart: dateFormatter.string(from: startDate),
                    rangeEnd: dateFormatter.string(from: endDate),
                    status: samples.isEmpty ? .successEmpty : .successWithData,
                    returnedCount: samples.count, fetchedAt: Date(),
                    persistenceStatus: samples.isEmpty ? "VERIFIED_EMPTY" : "NOT_VERIFIED",
                    persistedCount: samples.isEmpty ? 0 : nil
                ))
            } catch {
                let nsError = error as NSError
                outcomeRepository.saveQueryOutcome(L1QueryOutcome(
                    id: outcomeID,
                    source: "APPLE_HEALTH", dataType: identifier.rawValue,
                    endpoint: "HealthKit HKSampleQuery", rangeStart: dateFormatter.string(from: startDate),
                    rangeEnd: dateFormatter.string(from: endDate), status: .queryFailed,
                    errorDomain: nsError.domain, errorCode: nsError.code,
                    errorMessage: String(describing: error), fetchedAt: Date(),
                    persistenceStatus: "NOT_APPLICABLE"
                ))
                print("❌ Apple Health L1 quantity query failed; continuing with remaining types: \(identifier.rawValue): \(error)")
                // Keep the failure recorded, but don't skip every later quantity type.
                continue
            }

            result.append(contentsOf: samples.map { sample in
                var correlated = ActivityRawSample(
                    id: sample.uuid,
                    metricType: sample.quantityType.identifier,
                    value: sample.quantity.doubleValue(for: unit),
                    unit: unit.unitString,
                    startDate: sample.startDate,
                    endDate: sample.endDate,
                    sourceName: sample.sourceRevision.source.name,
                    sourceBundleIdentifier: sample.sourceRevision.source.bundleIdentifier,
                    metadataJSON: Self.metadataJSON(sample.metadata)
                )
                correlated.outcomeID = outcomeID
                return correlated
            })
        }
        return result
    }

    // MARK: - Incremental Raw Sleep Collection

    func fetchSleepChanges(anchor: String?, initialImportStart: Date) async throws
        -> (samples: [ActivityRawSample], deletedIDs: Set<UUID>, nextAnchor: String) {
        try await healthKit.requestAuthorization()
        let previous: HKQueryAnchor?
        if let anchor {
            guard let data = Data(base64Encoded: anchor),
                  let decoded = try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data) else {
                throw CocoaError(.coderReadCorrupt)
            }
            previous = decoded
        } else {
            previous = nil
        }

        // Keep the predicate stable. Limit the initial import locally, then
        // accept incremental changes even when their dates are historical.
        let query = HKAnchoredObjectQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis))],
            anchor: previous
        )
        let result = try await query.result(for: HKHealthStore())
        let samples = result.addedSamples.filter {
            previous != nil || $0.endDate > initialImportStart
        }.map { sample in
            ActivityRawSample(
                id: sample.uuid, metricType: HKCategoryTypeIdentifier.sleepAnalysis.rawValue,
                value: Double(sample.value), unit: "HKCategoryValueSleepAnalysis",
                startDate: sample.startDate, endDate: sample.endDate,
                sourceName: sample.sourceRevision.source.name,
                sourceBundleIdentifier: sample.sourceRevision.source.bundleIdentifier,
                metadataJSON: Self.metadataJSON(sample.metadata)
            )
        }
        let next = try NSKeyedArchiver.archivedData(withRootObject: result.newAnchor, requiringSecureCoding: true)
        return (samples, Set(result.deletedObjects.map(\.uuid)), next.base64EncodedString())
    }

    // MARK: - Historical Raw Sleep Categories

    private func fetchRawSleepSamples(
        from startDate: Date,
        to endDate: Date
    ) async throws -> [ActivityRawSample] {
        let store = HKHealthStore()
        let outcomeID = UUID().uuidString
        let outcomeRepository = L1Repository()
        let dateFormatter = ISO8601DateFormatter()

        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            outcomeRepository.saveQueryOutcome(L1QueryOutcome(
                id: outcomeID,
                source: "APPLE_HEALTH",
                dataType: HKCategoryTypeIdentifier.sleepAnalysis.rawValue,
                endpoint: "HealthKit HKSampleQuery",
                rangeStart: dateFormatter.string(from: startDate),
                rangeEnd: dateFormatter.string(from: endDate),
                status: .unsupported,
                returnedCount: nil,
                fetchedAt: Date(),
                persistenceStatus: "NOT_APPLICABLE"
            ))
            return []
        }

        let predicate = HKQuery.predicateForSamples(
            withStart: startDate, end: endDate, options: .strictStartDate
        )

        let samples: [HKCategorySample]
        do {
            samples = try await withCheckedThrowingContinuation { continuation in
                let query = HKSampleQuery(
                    sampleType: type, predicate: predicate,
                    limit: HKObjectQueryNoLimit,
                    sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
                ) { _, samples, error in
                    if let error {
                        let nsError = error as NSError
                        if nsError.domain == HKError.errorDomain && nsError.code == HKError.Code.errorNoData.rawValue {
                            continuation.resume(returning: [])
                        } else {
                            continuation.resume(throwing: error)
                        }
                        return
                    }
                    continuation.resume(returning: samples as? [HKCategorySample] ?? [])
                }
                store.execute(query)
            }

            outcomeRepository.saveQueryOutcome(L1QueryOutcome(
                id: outcomeID,
                source: "APPLE_HEALTH",
                dataType: HKCategoryTypeIdentifier.sleepAnalysis.rawValue,
                endpoint: "HealthKit HKSampleQuery",
                rangeStart: dateFormatter.string(from: startDate),
                rangeEnd: dateFormatter.string(from: endDate),
                status: samples.isEmpty ? .successEmpty : .successWithData,
                returnedCount: samples.count,
                fetchedAt: Date(),
                persistenceStatus: samples.isEmpty ? "VERIFIED_EMPTY" : "NOT_VERIFIED",
                persistedCount: samples.isEmpty ? 0 : nil
            ))
        } catch {
            let nsError = error as NSError
            outcomeRepository.saveQueryOutcome(L1QueryOutcome(
                id: outcomeID,
                source: "APPLE_HEALTH",
                dataType: HKCategoryTypeIdentifier.sleepAnalysis.rawValue,
                endpoint: "HealthKit HKSampleQuery",
                rangeStart: dateFormatter.string(from: startDate),
                rangeEnd: dateFormatter.string(from: endDate),
                status: .queryFailed,
                errorDomain: nsError.domain,
                errorCode: nsError.code,
                errorMessage: String(describing: error),
                fetchedAt: Date(),
                persistenceStatus: "NOT_APPLICABLE"
            ))
            throw error
        }

        return samples.map { sample in
            var correlated = ActivityRawSample(
                id: sample.uuid,
                metricType: HKCategoryTypeIdentifier.sleepAnalysis.rawValue,
                value: Double(sample.value),
                unit: "HKCategoryValueSleepAnalysis",
                startDate: sample.startDate,
                endDate: sample.endDate,
                sourceName: sample.sourceRevision.source.name,
                sourceBundleIdentifier: sample.sourceRevision.source.bundleIdentifier,
                metadataJSON: Self.metadataJSON(sample.metadata)
            )
            correlated.outcomeID = outcomeID
            return correlated
        }
    }

    // MARK: - Historical Workout Route Points

    private func fetchHistoricalWorkoutRoutePoints(
        from startDate: Date,
        to endDate: Date
    ) async throws -> [ActivityRawRoutePoint] {
        let store = HKHealthStore()
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate, end: endDate, options: .strictStartDate
        )
        let workouts: [HKWorkout] = try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(), predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: samples as? [HKWorkout] ?? [])
            }
            store.execute(query)
        }

        var allPoints: [ActivityRawRoutePoint] = []
        for workout in workouts {
            let routePredicate = HKQuery.predicateForObjects(from: workout)
            let routes: [HKWorkoutRoute] = try await withCheckedThrowingContinuation { continuation in
                let query = HKSampleQuery(
                    sampleType: HKSeriesType.workoutRoute(), predicate: routePredicate,
                    limit: HKObjectQueryNoLimit, sortDescriptors: nil
                ) { _, samples, error in
                    if let error { continuation.resume(throwing: error); return }
                    continuation.resume(returning: samples as? [HKWorkoutRoute] ?? [])
                }
                store.execute(query)
            }

            for route in routes {
                let points: [ActivityRawRoutePoint] = try await withCheckedThrowingContinuation { continuation in
                    var collected: [ActivityRawRoutePoint] = []
                    let query = HKWorkoutRouteQuery(route: route) { query, locations, done, error in
                        if let error {
                            store.stop(query)
                            continuation.resume(throwing: error)
                            return
                        }
                        if let locations {
                            collected.append(contentsOf: locations.map { location in
                                ActivityRawRoutePoint(
                                    workoutID: workout.uuid,
                                    timestamp: location.timestamp,
                                    latitude: location.coordinate.latitude,
                                    longitude: location.coordinate.longitude,
                                    altitude: location.altitude,
                                    speed: location.speed >= 0 ? location.speed : nil,
                                    course: location.course >= 0 ? location.course : nil,
                                    horizontalAccuracy: location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil,
                                    verticalAccuracy: location.verticalAccuracy >= 0 ? location.verticalAccuracy : nil
                                )
                            })
                        }
                        if done { continuation.resume(returning: collected) }
                    }
                    store.execute(query)
                }
                allPoints.append(contentsOf: points)
            }
        }
        return allPoints
    }

    private static func metadataJSON(_ metadata: [String: Any]?) -> String? {
        guard let metadata, JSONSerialization.isValidJSONObject(metadata),
              let data = try? JSONSerialization.data(withJSONObject: metadata),
              let string = String(data: data, encoding: .utf8) else { return nil }
        return string
    }

    // MARK: - Today's Raw Activity Samples

    func fetchTodayActivityRawSamples()
        async throws -> [ActivityRawSample] {

        try await
            healthKit.requestAuthorization()

        return try await
            healthKit.getTodayActivityRawSamples()
    }
    
    // MARK: - Today's Raw Heart Samples

    func fetchTodayHeartRawSamples()
        async throws -> [ActivityRawSample] {

        try await
            healthKit.requestAuthorization()

        return try await
            healthKit.getTodayHeartRawSamples()
    }

    // MARK: - Today's Raw Workouts

    func fetchTodayRawWorkouts()
        async throws -> [ActivityRawWorkout] {

        try await
            healthKit.requestAuthorization()

        return try await
            healthKit.getTodayRawWorkouts()
    }

    // MARK: - Today's Raw Workout Route Points

    func fetchTodayRawWorkoutRoutePoints()
        async throws -> [ActivityRawRoutePoint] {

        try await
            healthKit.requestAuthorization()

        return try await
            healthKit.getTodayRawWorkoutRoutePoints()
    }
    
    // MARK: - Today's Activities

    func fetchTodayActivities()
        async throws -> ActivitiesData {

        try await
            healthKit.requestAuthorization()
            
            await healthKit.diagnoseTodayActivityRawCoverage()
            await healthKit.diagnoseTodayHeartRawCoverage()


            let activityRawSamples =
                try await
                healthKit.getTodayActivityRawSamples()

            print("")
            print("===================================")
            print("🏃 ACTIVITY RAW SAMPLE TEST")
            print("===================================")
            print(
                "Total Activity Raw Samples:",
                activityRawSamples.count
            )

            for sample in activityRawSamples.prefix(20) {

                print(
                    "•",
                    sample.metricType,
                    "|",
                    sample.value as Any,
                    "|",
                    sample.unit as Any,
                    "|",
                    sample.startDate,
                    "→",
                    sample.endDate,
                    "|",
                    sample.sourceName as Any
                )
            }

            print("===================================")
            print("🏃 END ACTIVITY RAW SAMPLE TEST")
            print("===================================")
            print("")
            
        async let steps =
            healthKit.getTodayStepCount()

        async let distance =
            healthKit.getTodayWalkingRunningDistance()

        async let activeCalories =
            healthKit.getTodayActiveEnergy()

        async let restingCalories =
            healthKit.getTodayRestingEnergy()

        async let workouts =
            healthKit.getTodayWorkouts()

        let (
            todaySteps,
            todayDistance,
            todayActiveCalories,
            todayRestingCalories,
            todayWorkouts
        ) = try await (
            steps,
            distance,
            activeCalories,
            restingCalories,
            workouts
        )

        let mappedWorkouts =
            todayWorkouts.map {
                mapWorkout(
                    $0
                )
            }

        let workoutCalories =
            mappedWorkouts.reduce(0) {
                total,
                workout in

                total +
                    workout.calories
            }

        /*
         Active Energy already includes
         workout calories.

         Therefore:

         Movement Calories =
         Active Energy - Workout Calories

         This prevents double counting.
         */

        let dailyMovementCalories =
            max(
                0,
                todayActiveCalories -
                    workoutCalories
            )

        return ActivitiesData(

            steps:
                todaySteps,

            stepsGoal:
                10_000,

            walkingRunningDistanceKm:
                todayDistance,

            activeCalories:
                todayActiveCalories,

            workoutCalories:
                workoutCalories,

            dailyMovementCalories:
                dailyMovementCalories,

            restingCalories:
                todayRestingCalories,

            workouts:
                mappedWorkouts,

            history:
                []
        )
    }

    // MARK: - Workout Mapping

    private func mapWorkout(
        _ workout:
            HealthKitWorkoutSummary
    ) -> ActivityWorkout {

        ActivityWorkout(

            id:
                workout.id,

            activityName:
                activityName(
                    for:
                        workout.activityType
                ),

            duration:
                workout.duration,

            distanceKm:
                workout.totalDistance.map {
                    $0 / 1000.0
                },

            calories:
                Int(
                    (
                        workout.totalEnergyBurned
                        ?? 0
                    ).rounded()
                ),

            startDate:
                workout.startDate
        )
    }

    // MARK: - Seven Day Workout History

    func fetchSevenDayWorkouts()
        async throws -> [ActivityWorkout] {

        try await
            healthKit.requestAuthorization()

        let calendar =
            Calendar.current

        let today =
            calendar.startOfDay(
                for:
                    Date()
            )

        var results:
            [ActivityWorkout] = []

        for offset in stride(
            from:
                6,
            through:
                0,
            by:
                -1
        ) {

            guard
                let date =
                    calendar.date(
                        byAdding:
                            .day,
                        value:
                            -offset,
                        to:
                            today
                    )
            else {
                continue
            }

            let workouts =
                try await
                healthKit.getWorkouts(
                    for:
                        date
                )

            results.append(
                contentsOf:
                    workouts.map {
                        mapWorkout(
                            $0
                        )
                    }
            )
        }

        return results.sorted {
            $0.startDate <
                $1.startDate
        }
    }

    // MARK: - Seven Day Activity History

    func fetchSevenDayActivityHistory()
        async throws -> [DailyActivityData] {

        try await
            healthKit.requestAuthorization()

        let calendar =
            Calendar.current

        let today =
            calendar.startOfDay(
                for:
                    Date()
            )

        var results:
            [DailyActivityData] = []

        // Oldest → newest

        for offset in stride(
            from:
                6,
            through:
                0,
            by:
                -1
        ) {

            guard
                let date =
                    calendar.date(
                        byAdding:
                            .day,
                        value:
                            -offset,
                        to:
                            today
                    )
            else {
                continue
            }

            let steps =
                try await
                healthKit.getStepCount(
                    for:
                        date
                )

            let activeCalories =
                try await
                healthKit.getActiveEnergy(
                    for:
                        date
                )

            let restingCalories =
                try await
                healthKit.getRestingEnergy(
                    for:
                        date
                )

            let distance =
                try await
                healthKit.getWalkingRunningDistance(
                    for:
                        date
                )

            let workouts =
                try await
                healthKit.getWorkouts(
                    for:
                        date
                )

            let workoutCalories =
                workouts.reduce(0) {
                    total,
                    workout in

                    total +
                        Int(
                            (
                                workout
                                    .totalEnergyBurned
                                ?? 0
                            ).rounded()
                        )
                }

            results.append(

                DailyActivityData(

                    id:
                        date,

                    date:
                        date,

                    steps:
                        steps,

                    activeCalories:
                        activeCalories,

                    restingCalories:
                        restingCalories,

                    walkingRunningDistanceKm:
                        distance,

                    workoutCalories:
                        workoutCalories,

                    workoutCount:
                        workouts.count
                )
            )
        }

        return results
    }

    // MARK: - Activity Name

    private func activityName(
        for type:
            HKWorkoutActivityType
    ) -> String {

        switch type {

        case .running:
            return "Running"

        case .cycling:
            return "Cycling"

        case .swimming:
            return "Swimming"

        case .walking:
            return "Walking"

        case .hiking:
            return "Hiking"

        case .rowing:
            return "Rowing"

        case .elliptical:
            return "Elliptical"

        case .traditionalStrengthTraining:
            return "Strength Training"

        case .functionalStrengthTraining:
            return "Functional Strength"

        case .highIntensityIntervalTraining:
            return "HIIT"

        case .yoga:
            return "Yoga"

        default:
            return "Workout"
        }
    }
}

