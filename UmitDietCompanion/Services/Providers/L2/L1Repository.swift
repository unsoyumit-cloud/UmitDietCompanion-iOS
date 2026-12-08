//
//  L1Repository.swift
//  UmitDietCompanion
//
//  Repository boundary for persisted L1 source records.
//  This layer performs no collection, normalization, or metric calculation.
//

import Foundation

/// A read-only view of persisted Apple Health L1 records for a time window.
/// Values are raw persisted records; no normalization or metric calculation occurs here.
struct L1AppleHealthRecords {
    let samples: [ActivityRawSample]
    let workouts: [ActivityRawWorkout]
    let routePoints: [ActivityRawRoutePoint]
}


/// Persisted Garmin L1 records for one metric/data type and date window.
/// Both collections retain the source payload as raw JSON; this model does not decode it.
struct L1GarminRecords {
    let responses: [(
        dataType: String,
        endpoint: String,
        calendarDate: String,
        fetchedAt: Date,
        rawJSON: String
    )]
    let dailyRecords: [(
        dataType: String,
        endpoint: String,
        calendarDate: String,
        fetchedAt: Date,
        sourceCalendarDate: String,
        rawJSON: String
    )]
}

/// Read result spanning the currently supported Apple Health and Garmin L1 stores.
/// Source-specific raw representations are deliberately preserved.
struct L1PersistedRecords {
    let appleHealth: L1AppleHealthRecords
    let garmin: L1GarminRecords
}

struct L1MealIntake {
    let id: String
    let calories: Double
    let protein: Double
    let carbohydrates: Double
    let fat: Double
    let fiber: Double
}

struct L1SleepSyncState {
    let anchor: String?
    let dirtyFrom: Date?
}

/// Persistent query outcome states used by the L1 coverage audit.
enum L1QueryOutcomeStatus: String {
    case successWithData = "SUCCESS_WITH_DATA"
    case successEmpty = "SUCCESS_EMPTY"
    case queryFailed = "QUERY_FAILED"
    case unsupported = "UNSUPPORTED"
    case notImplemented = "NOT_IMPLEMENTED"
    case notQueried = "NOT_QUERIED"
    case unknown = "UNKNOWN"
}

struct L1QueryOutcome {
    let id: String
    let source: String
    let dataType: String
    let endpoint: String
    let rangeStart: String
    let rangeEnd: String
    let status: L1QueryOutcomeStatus
    let returnedCount: Int?
    let errorDomain: String?
    let errorCode: Int?
    let errorMessage: String?
    let fetchedAt: Date
    let persistenceStatus: String
    let persistedCount: Int?

    init(
        id: String = UUID().uuidString,
        source: String,
        dataType: String,
        endpoint: String,
        rangeStart: String,
        rangeEnd: String,
        status: L1QueryOutcomeStatus,
        returnedCount: Int? = nil,
        errorDomain: String? = nil,
        errorCode: Int? = nil,
        errorMessage: String? = nil,
        fetchedAt: Date = Date(),
        persistenceStatus: String = "NOT_VERIFIED",
        persistedCount: Int? = nil
    ) {
        self.id = id
        self.source = source
        self.dataType = dataType
        self.endpoint = endpoint
        self.rangeStart = rangeStart
        self.rangeEnd = rangeEnd
        self.status = status
        self.returnedCount = returnedCount
        self.errorDomain = errorDomain
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.fetchedAt = fetchedAt
        self.persistenceStatus = persistenceStatus
        self.persistedCount = persistedCount
    }
}

struct L1Repository {

    func loadMealIntake(from start: Date, to end: Date) -> [L1MealIntake]? {
        PersistenceService.loadMealIntake(from: start, to: end)
    }

    func loadWaterIntake(for date: Date) -> Double {
        PersistenceService.loadWater(for: date)
    }

    // MARK: - Query coverage / negative outcomes

    func saveQueryOutcome(_ outcome: L1QueryOutcome) {
        PersistenceService.saveL1QueryOutcome(
            id: outcome.id,
            source: outcome.source,
            dataType: outcome.dataType,
            endpoint: outcome.endpoint,
            rangeStart: outcome.rangeStart,
            rangeEnd: outcome.rangeEnd,
            status: outcome.status.rawValue,
            returnedCount: outcome.returnedCount,
            errorDomain: outcome.errorDomain,
            errorCode: outcome.errorCode,
            errorMessage: outcome.errorMessage,
            fetchedAt: outcome.fetchedAt,
            persistenceStatus: outcome.persistenceStatus,
            persistedCount: outcome.persistedCount
        )
    }

    func loadQueryOutcomes(
        source: String? = nil,
        dataType: String? = nil,
        limit: Int = 500
    ) -> [[String: String]] {
        PersistenceService.loadL1QueryOutcomes(
            source: source,
            dataType: dataType,
            limit: limit
        )
    }

    /// Marks one query's persistence verification using the exact outcome UUID.
    /// Never chooses an outcome by source/type alone.
    func markQueryPersistence(
        outcomeID: String,
        persistenceStatus: String,
        persistedCount: Int
    ) {
        PersistenceService.markL1QueryPersistence(
            outcomeID: outcomeID,
            persistenceStatus: persistenceStatus,
            persistedCount: persistedCount
        )
    }

    // MARK: - Apple Health L1

    func loadSleepSyncState() -> L1SleepSyncState? {
        PersistenceService.loadSleepSyncState()
    }

    func applySleepChanges(
        samples: [ActivityRawSample], deletedIDs: Set<UUID>,
        expectedAnchor: String?, nextAnchor: String
    ) -> Bool {
        PersistenceService.applySleepChanges(
            samples: samples, deletedIDs: deletedIDs,
            expectedAnchor: expectedAnchor, nextAnchor: nextAnchor
        )
    }

    func completeSleepRebuild(anchor: String) {
        PersistenceService.completeSleepRebuild(anchor: anchor)
    }

    func saveAppleHealth(
        samples: [ActivityRawSample],
        workouts: [ActivityRawWorkout],
        routePoints: [ActivityRawRoutePoint]
    ) {
        // Keep the existing SQLite tables and persistence implementation.
        PersistenceService.saveRawSamples(samples)
        PersistenceService.saveActivityRawWorkouts(workouts)
        PersistenceService.saveActivityRawRoutePoints(routePoints)

        // Verify each sample batch against SQLite and update only its exact query outcome.
        // Samples without an outcomeID (legacy/non-query-scoped callers) are still persisted,
        // but must never update an unrelated outcome row.
        let correlatedGroups = Dictionary(grouping: samples.filter { $0.outcomeID != nil }) {
            "\($0.outcomeID!)|\($0.metricType)"
        }
        for (_, metricSamples) in correlatedGroups {
            guard let first = metricSamples.first,
                  let outcomeID = first.outcomeID,
                  let start = metricSamples.map(\.startDate).min(),
                  let end = metricSamples.map(\.endDate).max() else { continue }
            let readBack = PersistenceService.loadRawSamples(
                from: start.addingTimeInterval(-1), to: end.addingTimeInterval(1)
            )
            let expectedIDs = Set(metricSamples.map(\.id))
            let readBackIDs = Set(readBack.filter { $0.metricType == first.metricType }.map(\.id))
            let verifiedCount = expectedIDs.intersection(readBackIDs).count
            let status = verifiedCount == expectedIDs.count ? "VERIFIED" : "READBACK_MISMATCH"
            markQueryPersistence(
                outcomeID: outcomeID,
                persistenceStatus: status,
                persistedCount: verifiedCount
            )
            print("🔎 L1 sample readback: outcomeID=\(outcomeID), metric=\(first.metricType), status=\(status), verified=\(verifiedCount)/\(expectedIDs.count)")
        }
        let uncorrelatedCount = samples.filter { $0.outcomeID == nil }.count
        if uncorrelatedCount > 0 {
            print("ℹ️ L1 readback: \(uncorrelatedCount) samples persisted without query outcome correlation; no outcome row updated.")
        }

        // Workout and route records are also L1 raw data. Verify every returned
        // identifier/timestamp against SQLite rather than assuming the INSERT worked.
        if !workouts.isEmpty {
            let start = workouts.map(\.startDate).min()!.addingTimeInterval(-1)
            let end = workouts.map(\.endDate).max()!.addingTimeInterval(1)
            let persisted = PersistenceService.loadActivityRawWorkouts(from: start, to: end)
            let persistedIDs = Set(persisted.map(\.id))
            let expectedIDs = Set(workouts.map(\.id))
            let count = expectedIDs.intersection(persistedIDs).count
            print("🔎 L1 workout readback: status=\(count == expectedIDs.count ? "VERIFIED" : "READBACK_MISMATCH"), verified=\(count)/\(expectedIDs.count). Outcome not updated: exact query ID was not supplied to saveAppleHealth.")
        }
        if !routePoints.isEmpty {
            let start = routePoints.map(\.timestamp).min()!.addingTimeInterval(-1)
            let end = routePoints.map(\.timestamp).max()!.addingTimeInterval(1)
            let persisted = PersistenceService.loadActivityRawRoutePoints(from: start, to: end)
            let persistedKeys = Set(persisted.map { "\($0.workoutID.uuidString)|\($0.timestamp.timeIntervalSince1970)" })
            let expectedKeys = Set(routePoints.map { "\($0.workoutID.uuidString)|\($0.timestamp.timeIntervalSince1970)" })
            let count = expectedKeys.intersection(persistedKeys).count
            print("🔎 L1 route readback: status=\(count == expectedKeys.count ? "VERIFIED" : "READBACK_MISMATCH"), verified=\(count)/\(expectedKeys.count). Outcome not updated: exact query ID was not supplied to saveAppleHealth.")
        }
    }

    func loadAppleHealthSamples(from startDate: Date, to endDate: Date) -> [ActivityRawSample] {
        PersistenceService.loadRawSamples(from: startDate, to: endDate)
    }

    /// Loads all currently supported Apple Health L1 record families from SQLite.
    func loadAppleHealthRecords(from startDate: Date, to endDate: Date) -> L1AppleHealthRecords {
        L1AppleHealthRecords(
            samples: PersistenceService.loadRawSamples(from: startDate, to: endDate),
            workouts: PersistenceService.loadActivityRawWorkouts(from: startDate, to: endDate),
            routePoints: PersistenceService.loadActivityRawRoutePoints(from: startDate, to: endDate)
        )
    }

    // MARK: - Garmin L1

    func saveGarminResponse(
        dataType: String,
        endpoint: String,
        calendarDate: String,
        rawJSON: String,
        fetchedAt: Date = Date()
    ) {
        PersistenceService.saveGarminRawResponse(
            dataType: dataType,
            endpoint: endpoint,
            calendarDate: calendarDate,
            rawJSON: rawJSON,
            fetchedAt: fetchedAt
        )
    }

    func loadGarminResponses(
        dataType: String,
        startDate: String,
        endDate: String
    ) -> [(
        dataType: String,
        endpoint: String,
        calendarDate: String,
        fetchedAt: Date,
        rawJSON: String
    )] {
        PersistenceService.loadGarminRawResponses(
            dataType: dataType,
            startDate: startDate,
            endDate: endDate
        )
    }

    /// Persists the original HTTP payload bytes without String round-tripping.
    @discardableResult
    func saveGarminResponseBytes(
        dataType: String, endpoint: String, calendarDate: String,
        rawBytes: Data, fetchedAt: Date = Date()
    ) -> Bool {
        PersistenceService.saveGarminRawResponseBytes(
            dataType: dataType, endpoint: endpoint, calendarDate: calendarDate,
            rawBytes: rawBytes, fetchedAt: fetchedAt
        )
    }

    func loadGarminResponseBytes(
        dataType: String, startDate: String, endDate: String
    ) -> [(endpoint: String, calendarDate: String, fetchedAt: Date, rawBytes: Data?)] {
        PersistenceService.loadGarminRawResponseBytes(
            dataType: dataType, startDate: startDate, endDate: endDate
        )
    }

    func loadGarminDailyRecords(
        dataType: String,
        startDate: String,
        endDate: String
    ) -> [(
        dataType: String,
        endpoint: String,
        calendarDate: String,
        fetchedAt: Date,
        sourceCalendarDate: String,
        rawJSON: String
    )] {
        PersistenceService.loadGarminDailyRawRecords(
            dataType: dataType,
            startDate: startDate,
            endDate: endDate
        )
    }

    /// Loads persisted Apple sleep samples and Garmin sleep JSON without requiring
    /// the account-specific Garmin display-name path to be known by L2.
    func loadPersistedSleepRecords(
        appleHealthFrom startDate: Date,
        appleHealthTo endDate: Date,
        garminStartDate: String,
        garminEndDate: String
    ) -> L1PersistedRecords {
        let daily = PersistenceService.loadGarminSleepDailyRawRecords(
            startDate: garminStartDate,
            endDate: garminEndDate
        )
        let responses = PersistenceService.loadGarminSleepRawResponses(
            startDate: garminStartDate,
            endDate: garminEndDate
        )
        return L1PersistedRecords(
            appleHealth: loadAppleHealthRecords(from: startDate, to: endDate),
            garmin: L1GarminRecords(
                responses: responses,
                dailyRecords: daily
            )
        )
    }

    /// Loads persisted records from both sources for the requested window.
    /// Garmin date bounds remain YYYY-MM-DD strings to match its existing SQLite schema.
    func loadPersistedRecords(
        appleHealthFrom startDate: Date,
        appleHealthTo endDate: Date,
        garminDataType: String,
        garminStartDate: String,
        garminEndDate: String
    ) -> L1PersistedRecords {
        let apple = loadAppleHealthRecords(from: startDate, to: endDate)
        let garmin = L1GarminRecords(
            responses: loadGarminResponses(
                dataType: garminDataType,
                startDate: garminStartDate,
                endDate: garminEndDate
            ),
            dailyRecords: loadGarminDailyRecords(
                dataType: garminDataType,
                startDate: garminStartDate,
                endDate: garminEndDate
            )
        )

        return L1PersistedRecords(appleHealth: apple, garmin: garmin)
    }
}
