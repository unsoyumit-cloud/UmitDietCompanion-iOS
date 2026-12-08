#!/usr/bin/env python3
"""Characterize current L2 SQLite behavior using production save/load functions.

Runs on macOS with Xcode. Only a temporary in-memory SQLite database is used.
Asserts cover corrected sessions, safe empty input, transaction rollback and day bounds.
Production PersistenceService methods are extracted unchanged; app dependencies
and DatabaseManager are replaced by a minimal isolated database wrapper.
"""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[2]
s=(root/'UmitDietCompanion/Services/PersistenceService.swift').read_text()
body=s[s.index('    @discardableResult\n    static func saveL2MetricRecords('):s.index('    private static func bindInt(',s.index('    @discardableResult\n    static func saveL2MetricRecords('))]
raw_sleep = s[s.index('    static func saveRawSamples('):s.index('    // MARK: - L1 Query Coverage')]
garmin_save = s[s.index('    static func saveGarminDailyRawRecord('):s.index('    static func loadGarminDailyRawRecords(')]
meal_read = s[s.index('    static func loadMealIntake('):s.index('    // MARK: - Nutrition History')]
# Include production L1 read-model definitions; source collection is a test fixture.
l1_text = (root / 'UmitDietCompanion/Services/Providers/L2/L1Repository.swift').read_text()
l1_models = l1_text[l1_text.index('struct L1AppleHealthRecords'):l1_text.index('/// Persistent query outcome')]
garmin_text = (root / 'UmitDietCompanion/Services/Garmin/GarminHealthClient.swift').read_text()
decoder = garmin_text[garmin_text.index('    static func decodeNightMetricsObject('):garmin_text.index('    /// Fetches last-night metrics')]
health_calculator = (root / 'UmitDietCompanion/Services/HealthCalculator.swift').read_text()
balance_formula = health_calculator[health_calculator.index('    static func calorieBalance('):health_calculator.index('    // MARK: - Heart Rate')]
# Include the production save/load and text/date binding functions unchanged.
code='''import Foundation
import SQLite3
final class TestDatabase {
 var db: OpaquePointer?
 init() {
  precondition(sqlite3_open(":memory:", &db) == SQLITE_OK)
  let schema = "CREATE TABLE l2_metric_records (id TEXT PRIMARY KEY, metric_key TEXT NOT NULL, value REAL NOT NULL, unit TEXT, period_start REAL NOT NULL, period_end REAL NOT NULL, source TEXT NOT NULL, calculated_at REAL NOT NULL, input_record_ids_json TEXT NOT NULL DEFAULT '[]', calculation_version TEXT NOT NULL, metadata_json TEXT);"
  precondition(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)
  let rawSchema = "CREATE TABLE activity_raw_samples (id TEXT PRIMARY KEY, metric_type TEXT NOT NULL, value REAL, unit TEXT, start_date REAL NOT NULL, end_date REAL NOT NULL, source_name TEXT, source_bundle_identifier TEXT, metadata_json TEXT);"
  precondition(sqlite3_exec(db, rawSchema, nil, nil, nil) == SQLITE_OK)
  let garminSchema = "CREATE TABLE garmin_daily_raw_records (id TEXT PRIMARY KEY, data_type TEXT, endpoint TEXT, calendar_date TEXT, fetched_at REAL, source_calendar_date TEXT, raw_json TEXT);"
  precondition(sqlite3_exec(db, garminSchema, nil, nil, nil) == SQLITE_OK)
  let mealSchema = "CREATE TABLE meals (id TEXT PRIMARY KEY, created_at REAL); CREATE TABLE meal_analysis (meal_id TEXT PRIMARY KEY, calories REAL, protein REAL, carbohydrates REAL, fat REAL, fiber REAL);"
  precondition(sqlite3_exec(db, mealSchema, nil, nil, nil) == SQLITE_OK)
 }
 deinit { sqlite3_close(db) }
 func withDatabase<T>(_ operation: (OpaquePointer) -> T) -> T? { operation(db!) }
}
enum PersistenceService {
 static let database = TestDatabase()
 private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
'''+body+raw_sleep+garmin_save+meal_read+'''
 private static func bindDouble(_ statement: OpaquePointer?, index: Int32, value: Double) {
  sqlite3_bind_double(statement, index, value)
 }
}
'''+l1_models+'\nenum GarminDecoder {\n'+decoder+'}\n'+'''
enum L2NightMetricsEngine { static let calculationVersion = "night-metrics-v1" }

struct L1Repository {
 static var samples: [ActivityRawSample] = []
 static var garmin = L1GarminRecords(responses: [], dailyRecords: [])
 static var waterLiters: Double = 0
 func loadMealIntake(from start: Date, to end: Date) -> [L1MealIntake]? {
  PersistenceService.loadMealIntake(from: start, to: end)
 }
 func loadWaterIntake(for date: Date) -> Double { Self.waterLiters }
 func loadAppleHealthRecords(from: Date, to: Date) -> L1AppleHealthRecords {
  .init(samples: Self.samples, workouts: [], routePoints: [])
 }
 func loadGarminDailyRecords(dataType: String, startDate: String, endDate: String) -> [(dataType: String, endpoint: String, calendarDate: String, fetchedAt: Date, sourceCalendarDate: String, rawJSON: String)] {
  Self.garmin.dailyRecords
 }
 func loadPersistedSleepRecords(appleHealthFrom: Date, appleHealthTo: Date, garminStartDate: String, garminEndDate: String) -> L1PersistedRecords {
  .init(appleHealth: .init(samples: Self.samples.filter { $0.startDate < appleHealthTo && $0.endDate > appleHealthFrom }, workouts: [], routePoints: []), garmin: Self.garmin)
 }
 func loadPersistedRecords(appleHealthFrom: Date, appleHealthTo: Date, garminDataType: String, garminStartDate: String, garminEndDate: String) -> L1PersistedRecords {
  loadPersistedSleepRecords(appleHealthFrom: appleHealthFrom, appleHealthTo: appleHealthTo, garminStartDate: garminStartDate, garminEndDate: garminEndDate)
 }
}

let day = Calendar.current.startOfDay(for: Date())
let end = Calendar.current.date(byAdding: .day, value: 1, to: day)!
func record(_ value: Double, start: Date? = nil, finish: Date? = nil, source: String = "AppleHealth:watch", key: String = "activity.steps", version: String = "daily-metrics-v2") -> L2MetricRecord {
 .init(metricKey: key, value: value, unit: "count", periodStart: start ?? day, periodEnd: finish ?? end, source: source, inputRecordIDs: ["input-1"], calculationVersion: version, metadataJSON: "{\\"sampleCount\\":1}")
}
let repository = L2Repository()
let original = record(100)
repository.save([original])
let read = repository.load(from: day, to: end)
assert(read.count == 1 && read[0].id == original.id && read[0].value == 100 && read[0].inputRecordIDs == ["input-1"] && read[0].metadataJSON == original.metadataJSON)
print("PASS SQLite roundtrip: ID, value, lineage and metadata")
repository.save([record(200)])
assert(repository.load(from: day, to: end).count == 1 && repository.load(from: day, to: end)[0].value == 200)
print("PASS SQLite same-period recompute replaces prior result")
repository.save([record(300, source: "GarminConnect")])
assert(repository.load(from: day, to: end).count == 2)
print("PASS SQLite independent source retained")
repository.save([])
assert(repository.load(from: day, to: end).count == 2)
print("PASS: unverified empty input preserves prior rows")
repository.save([record(25000, start: day.addingTimeInterval(3600), finish: day.addingTimeInterval(27000), key: "sleep.total_seconds", version: "sleep-v2")])
assert(repository.replaceSleepResults([record(20000, start: day.addingTimeInterval(7200), finish: day.addingTimeInterval(27000), key: "sleep.total_seconds", version: "sleep-v2")]))
let sleepRows = repository.load(from: day, to: end).filter { $0.metricKey == "sleep.total_seconds" }
assert(sleepRows.count == 1)
print("PASS: corrected session replaces old bounds")
let summary = repository.loadSleepSummary(for: day, sourcePreference: .appleHealthFirst)!
assert(summary.totalSleepSeconds == 20000)
print("PASS: sleep readback selects corrected 20000 seconds")
let nextDay = repository.load(from: end, to: end.addingTimeInterval(86400))
assert(nextDay.isEmpty)
print("PASS: half-open range excludes preceding-day rows")
let emptyScope = L2SleepReplacementScope(source: "AppleHealth:watch", dayStart: day, dayEnd: end)
assert(repository.replaceSleepResults([], confirmedEmptyDays: [emptyScope]))
assert(repository.loadSleepSummary(for: day) == nil)
assert(repository.load(from: day, to: end).count == 2)
print("PASS: confirmed empty sleep day clears only sleep results")
repository.save([record(18000, key: "sleep.total_seconds", version: "sleep-v2")])
let failed = repository.replaceSleepResults([record(.nan, key: "sleep.total_seconds", version: "sleep-v2")])
assert(!failed)
assert(repository.loadSleepSummary(for: day)?.totalSleepSeconds == 18000)
print("PASS: failed insert rolls back deletion and retains old sleep")
repository.save([record(1000, key: "sleep.deep_seconds", version: "sleep-v2")])
assert(repository.replaceSleepResults([record(19000, key: "sleep.total_seconds", version: "sleep-v2")]))
assert(repository.loadSleepSummary(for: day)?.deepSleepSeconds == nil)
print("PASS: removed stage does not survive replacement")
assert(repository.replaceSleepResults([]))
assert(repository.loadSleepSummary(for: day)?.totalSleepSeconds == 19000)
print("PASS: unknown empty sleep input preserves valid data")
func sleepSample(_ start: Date, _ end: Date) -> ActivityRawSample {
 .init(id: UUID(), metricType: "HKCategoryTypeIdentifierSleepAnalysis", value: 3, unit: nil, startDate: start, endDate: end, sourceName: "Watch", sourceBundleIdentifier: "test-engine-watch", metadataJSON: nil)
}
let overnightStart = day.addingTimeInterval(-7200)
let overnightEnd = day.addingTimeInterval(21600)
L1Repository.samples = [sleepSample(overnightStart, overnightEnd)]
let request = L2ProcessingRequest(startDate: day.addingTimeInterval(10800), endDate: day.addingTimeInterval(43200), garminDataType: "", garminStartDate: "", garminEndDate: "")
let initial = L2Engine().processSleep(for: request)
assert(initial.first { $0.metricKey == "sleep.total_seconds" }?.value == 28800)
L1Repository.samples = [sleepSample(day.addingTimeInterval(-3600), overnightEnd)]
let corrected = L2Engine().processSleep(for: request)
assert(corrected.first { $0.metricKey == "sleep.total_seconds" }?.value == 25200)
let engineRows = repository.load(from: day, to: end).filter { $0.source == "AppleHealth:test-engine-watch" && $0.metricKey == "sleep.total_seconds" }
assert(engineRows.count == 1 && engineRows[0].value == 25200)
print("PASS: actual sleep engine loads overnight context and replaces corrected session")
L1Repository.samples = []
assert(L2Engine().processSleep(for: request).isEmpty)
assert(repository.load(from: day, to: end).contains { $0.id == engineRows[0].id })
print("PASS: actual sleep engine preserves results when persisted input is empty")
let otherSource = record(22000, source: "GarminConnect", key: "sleep.total_seconds", version: "sleep-v2")
let historyEnd = Calendar.current.date(byAdding: .day, value: -1, to: day)!
let historical = record(21000, start: historyEnd.addingTimeInterval(-7200), finish: historyEnd, source: "AppleHealth:test-engine-watch", key: "sleep.total_seconds", version: "sleep-v2")
repository.save([otherSource, historical])
L1Repository.samples = [sleepSample(day.addingTimeInterval(-3600), overnightEnd)]
_ = L2Engine().processSleep(for: request)
let currentRows = repository.load(from: day, to: end)
assert(currentRows.contains { $0.id == otherSource.id })
assert(repository.load(from: historyEnd.addingTimeInterval(-86400), to: day).contains { $0.id == historical.id })
print("PASS: replacement preserves other sources and out-of-scope historical days")
let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: day)!
func night(_ value: Double, _ start: Date, _ end: Date, key: String = "night.hrv.average", source: String = "AppleHealth:watch") -> L2MetricRecord {
 .init(metricKey: key, value: value, periodStart: start, periodEnd: end, source: source, calculationVersion: L2NightMetricsEngine.calculationVersion)
}
repository.save([night(37, yesterday.addingTimeInterval(3600), yesterday.addingTimeInterval(21600))])
assert(repository.loadNightMetricSummary(metricKey: "hrv", for: day) == nil)
assert(repository.loadNightMetricSummary(metricKey: "hrv", for: yesterday)?.average == 37)
print("PASS: no previous-night fallback; history remains available")
let noon = day.addingTimeInterval(43200)
assert(NightMetricChartDataProvider.load(metricKey: "hrv", daily: true, now: noon).isEmpty)
print("PASS: daily chart does not borrow yesterday's session")
repository.save([night(42, day.addingTimeInterval(-3600), day.addingTimeInterval(21600)), night(40, day.addingTimeInterval(3600), day.addingTimeInterval(7200), key: "night.hrv.hourly.average")])
assert(repository.loadNightMetricSummary(metricKey: "hrv", for: day)?.average == 42)
let points = NightMetricChartDataProvider.load(metricKey: "hrv", daily: true, now: noon)
assert(points.count == 1 && points[0].average == 40)
print("PASS: today's overnight summary and hourly chart agree on wake day")
repository.save([night(33, yesterday, day, key: "night.spo2.minimum", source: "GarminConnect")])
assert(NightMetricChartDataProvider.latestGarminMinimum(metricKey: "spo2", now: noon) == nil)
repository.save([night(95, day, end, key: "night.spo2.minimum", source: "GarminConnect")])
assert(NightMetricChartDataProvider.latestGarminMinimum(metricKey: "spo2", now: noon) == 95)
print("PASS: Garmin minimum respects exact requested day")
let history = NightMetricChartDataProvider.load(metricKey: "hrv", daily: false, dayCount: 2, now: noon)
assert(history.count == 2 && history[0].average == 37 && history[1].average == 42)
print("PASS: multi-day chart preserves each night's own date")
let emptyJSON = try GarminDecoder.decodeNightMetricsObject(from: Data())
assert(emptyJSON == nil)
print("PASS: empty Garmin HTTP body is a no-data outcome")
let validJSON = try GarminDecoder.decodeNightMetricsObject(from: Data("{\\"hrvSummary\\":{\\"lastNightAvg\\":42}}".utf8))
assert((validJSON?["hrvSummary"] as? [String: Any])?["lastNightAvg"] as? Int == 42)
print("PASS: valid Garmin HRV body still decodes")
var invalidThrew = false
 do { _ = try GarminDecoder.decodeNightMetricsObject(from: Data("invalid JSON".utf8)) } catch { invalidThrew = true }
assert(invalidThrew)
print("PASS: malformed nonempty Garmin body still reports an error")
L1Repository.samples = [sleepSample(overnightStart, overnightEnd), sleepSample(overnightStart, overnightEnd)]
let deduplicated = L2Engine().processSleep(for: request)
let dedupTotal = deduplicated.first { $0.metricKey == "sleep.total_seconds" }!
assert(dedupTotal.value == 28800 && dedupTotal.inputRecordIDs.count == 2)
print("PASS: duplicate HealthKit intervals count once while retaining both UUIDs")
let otherWatch = ActivityRawSample(id: UUID(), metricType: "HKCategoryTypeIdentifierSleepAnalysis", value: 3, unit: nil, startDate: overnightStart, endDate: overnightEnd, sourceName: "Other Watch", sourceBundleIdentifier: "other-watch", metadataJSON: nil)
L1Repository.samples.append(otherWatch)
let separateSources = L2Engine().processSleep(for: request).filter { $0.metricKey == "sleep.total_seconds" }
assert(separateSources.count == 2 && separateSources.allSatisfy { $0.value == 28800 })
print("PASS: interval deduplication never merges independent sources")
L1Repository.samples = []
let dateFormat = DateFormatter(); dateFormat.dateFormat = "yyyy-MM-dd"; dateFormat.locale = Locale(identifier: "en_US_POSIX")
let dayString = dateFormat.string(from: day)
let previousString = dateFormat.string(from: yesterday)
let sampleDTO: [String: Any] = ["calendarDate": dayString, "sleepTimeSeconds": 22080, "deepSleepSeconds": 5640, "lightSleepSeconds": 14460, "remSleepSeconds": 1980, "awakeSleepSeconds": 180]
func json(_ object: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: object), encoding: .utf8)! }
func daily(_ object: [String: Any], date: String? = nil, fetchedAt: Date = day) -> L1GarminRecords {
 .init(responses: [], dailyRecords: [(dataType: "sleep", endpoint: "/dailySleepData/test", calendarDate: date ?? dayString, fetchedAt: fetchedAt, sourceCalendarDate: date ?? dayString, rawJSON: json(object))])
}
L1Repository.garmin = daily(sampleDTO)
let flat = L2Engine().processSleep(for: request)
assert(flat.first { $0.metricKey == "sleep.total_seconds" }?.value == 22080)
assert(repository.loadSleepSummary(for: day)?.source == "GarminConnect")
print("PASS: flattened Garmin DTO produces directly selected Garmin sleep")
L1Repository.garmin = daily(["dailySleepDTO": sampleDTO])
assert(L2Engine().processSleep(for: request).first { $0.metricKey == "sleep.total_seconds" }?.value == 22080)
print("PASS: wrapped Garmin DTO still supported")
L1Repository.garmin = daily(["dailySleepDTO": [sampleDTO]])
assert(L2Engine().processSleep(for: request).first { $0.metricKey == "sleep.total_seconds" }?.value == 22080)
print("PASS: array-wrapped Garmin DTO supported")
var timedDTO = sampleDTO
timedDTO["sleepStartTimestampGMT"] = yesterday.timeIntervalSince1970 * 1000
timedDTO["sleepEndTimestampGMT"] = end.timeIntervalSince1970 * 1000
let gmt = ISO8601DateFormatter()
gmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
func level(_ start: Double, _ end: Double, _ kind: Double) -> [String: Any] {
 ["startGMT": gmt.string(from: day.addingTimeInterval(start)),
  "endGMT": gmt.string(from: day.addingTimeInterval(end)), "activityLevel": kind]
}
let stages: [[String: Any]] = [level(0, 3600, 0), level(3600, 4200, 3),
 level(4200, 10800, 2), level(4200, 10800, 2)]
let fullTimed = daily(["dailySleepDTO": timedDTO, "sleepLevels": stages])
let flatTimed = daily(timedDTO, fetchedAt: day.addingTimeInterval(10))
L1Repository.garmin = .init(responses: [], dailyRecords: fullTimed.dailyRecords + flatTimed.dailyRecords)
let prime = L2Engine().processSleep(for: request)
assert(prime.first { $0.metricKey == "sleep.prime_seconds" }?.value == 10200)
assert(repository.loadSleepSummary(for: day)?.primeSleepSeconds == 10200)
print("PASS: Garmin prime window excludes awake intervals, merges duplicates and survives a newer flattened DTO")
var revisedTimed = timedDTO
revisedTimed["sleepEndTimestampGMT"] = day.addingTimeInterval(5000).timeIntervalSince1970 * 1000
L1Repository.garmin = .init(responses: [], dailyRecords: fullTimed.dailyRecords + daily(revisedTimed, fetchedAt: day.addingTimeInterval(20)).dailyRecords)
assert(!L2Engine().processSleep(for: request).contains { $0.metricKey == "sleep.prime_seconds" })
print("PASS: changed Garmin session bounds cannot reuse obsolete prime stages")
let coaching = daily(["calendarDate": dayString, "actual": 480])
L1Repository.garmin = .init(responses: [(dataType: "sleep", endpoint: "/dailySleepData/test", calendarDate: dayString, fetchedAt: day, rawJSON: json(["dailySleepDTO": sampleDTO]))], dailyRecords: coaching.dailyRecords)
assert(L2Engine().processSleep(for: request).first { $0.metricKey == "sleep.total_seconds" }?.value == 22080)
print("PASS: coaching-only index does not suppress valid endpoint response")
var shorterDTO = sampleDTO; shorterDTO["sleepTimeSeconds"] = 20000
let old = daily(sampleDTO); let newer = daily(shorterDTO, fetchedAt: day.addingTimeInterval(10))
L1Repository.garmin = .init(responses: [], dailyRecords: old.dailyRecords + newer.dailyRecords)
let newest = L2Engine().processSleep(for: request).filter { $0.metricKey == "sleep.total_seconds" }
assert(newest.count == 1 && newest[0].value == 20000)
print("PASS: newest valid Garmin revision wins without summing same-day DTOs")
L1Repository.garmin = daily(sampleDTO, date: previousString)
assert(L2Engine().processSleep(for: request).first { $0.metricKey == "sleep.total_seconds" }?.periodStart == day)
print("PASS: Garmin DTO calendarDate takes precedence over request/index date")
L1Repository.garmin = .init(responses: [], dailyRecords: [])

let summaryPath = "/usersummary-service/usersummary/daily"
func activitySummary(_ fields: [String: Any], offset: Double) -> (dataType: String, endpoint: String, calendarDate: String, fetchedAt: Date, sourceCalendarDate: String, rawJSON: String) {
 let payload = fields.merging(["calendarDate": dayString]) { existing, _ in existing }
 return (summaryPath, summaryPath, dayString, day.addingTimeInterval(offset), dayString, json(payload))
}
L1Repository.samples = []
let olderSummary = activitySummary(["totalSteps": 4000], offset: 1)
let latestSummary = activitySummary(["totalSteps": 7000, "activeKilocalories": 350, "bmrKilocalories": 1500], offset: 2)
let emptySummary = activitySummary(["totalSteps": NSNull(), "activeKilocalories": true], offset: 3)
let wrongDay = activitySummary(["calendarDate": previousString, "totalSteps": 9999], offset: 4)
L1Repository.garmin = .init(responses: [], dailyRecords: [olderSummary, latestSummary, emptySummary, wrongDay])
let activity = L2DailyMetricsEngine().process(from: day, to: end)
assert(activity.count == 3)
assert(activity.first { $0.metricKey == "activity.steps" }?.value == 7000)
assert(activity.first { $0.metricKey == "energy.active" }?.value == 350)
assert(activity.first { $0.metricKey == "energy.resting" }?.value == 1500)
assert(repository.load(from: day, to: end).filter { $0.source == L2DailyMetricsEngine.garminDailySource && $0.metricKey == "activity.steps" }.map(\\.value) == [7000])
print("PASS: persisted Garmin summary supplies 7000 steps without HealthKit samples or cumulative double counting")
let zeroSummary = activitySummary(["totalSteps": 0], offset: 5)
L1Repository.garmin = .init(responses: [], dailyRecords: [latestSummary, zeroSummary])
assert(L2DailyMetricsEngine().process(from: day, to: end).first { $0.metricKey == "activity.steps" }?.value == 0)
print("PASS: explicit Garmin zero replaces an earlier daily step count")

let deletedSleep = sleepSample(overnightStart, overnightEnd)
let correctedSleep = sleepSample(overnightStart.addingTimeInterval(3600), overnightEnd)
let affectedSource = "AppleHealth:test-engine-watch"
func rawExists(_ id: UUID) -> Bool {
 PersistenceService.database.withDatabase { db in
  var statement: OpaquePointer?
  precondition(sqlite3_prepare_v2(db, "SELECT 1 FROM activity_raw_samples WHERE id = ?", -1, &statement, nil) == SQLITE_OK)
  defer { sqlite3_finalize(statement) }
  sqlite3_bind_text(statement, 1, id.uuidString, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
  return sqlite3_step(statement) == SQLITE_ROW
 }!
}
assert(PersistenceService.loadSleepSyncState()?.anchor == nil)
PersistenceService.saveRawSamples([deletedSleep])
repository.save([
 record(123, start: overnightStart, finish: overnightEnd, source: affectedSource, key: "sleep.total_seconds", version: "sleep-v2"),
 record(44, start: overnightStart, finish: overnightEnd, source: affectedSource, key: "night.hrv.average", version: "night-metrics-v1"),
 record(55, start: overnightStart, finish: overnightEnd, source: "GarminConnect", key: "night.hrv.average", version: "night-metrics-v1")
])
assert(PersistenceService.applySleepChanges(samples: [], deletedIDs: [], expectedAnchor: nil, nextAnchor: "initial"))
assert(rawExists(deletedSleep.id))
assert(repository.load(from: day, to: end).contains { $0.source == affectedSource && $0.metricKey == "sleep.total_seconds" && $0.value == 123 })
print("PASS: empty HealthKit change feed retains L1 and L2")
let db = PersistenceService.database.db
assert(sqlite3_exec(db, "CREATE TRIGGER force_checkpoint_failure BEFORE UPDATE ON apple_sleep_sync BEGIN SELECT RAISE(ABORT, 'test'); END", nil, nil, nil) == SQLITE_OK)
assert(!PersistenceService.applySleepChanges(samples: [correctedSleep], deletedIDs: [deletedSleep.id], expectedAnchor: "initial", nextAnchor: "corrected"))
assert(rawExists(deletedSleep.id) && !rawExists(correctedSleep.id))
assert(PersistenceService.loadSleepSyncState()?.anchor == "initial")
assert(repository.load(from: day, to: end).contains { $0.source == affectedSource && $0.metricKey == "sleep.total_seconds" && $0.value == 123 })
assert(sqlite3_exec(db, "DROP TRIGGER force_checkpoint_failure", nil, nil, nil) == SQLITE_OK)
print("PASS: failed sleep checkpoint rolls back deletion, addition and L2 invalidation")
assert(PersistenceService.applySleepChanges(samples: [correctedSleep], deletedIDs: [deletedSleep.id], expectedAnchor: "initial", nextAnchor: "corrected"))
assert(!rawExists(deletedSleep.id) && rawExists(correctedSleep.id))
let afterCorrection = repository.load(from: day, to: end)
assert(!afterCorrection.contains { $0.source == affectedSource && ($0.metricKey.hasPrefix("sleep.") || $0.metricKey.hasPrefix("night.")) })
assert(afterCorrection.contains { $0.source == "GarminConnect" && $0.metricKey == "night.hrv.average" })
assert(PersistenceService.loadSleepSyncState()?.dirtyFrom != nil)
assert(!PersistenceService.applySleepChanges(samples: [deletedSleep], deletedIDs: [], expectedAnchor: "initial", nextAnchor: "stale"))
PersistenceService.saveRawSamples([deletedSleep])
assert(!rawExists(deletedSleep.id))
PersistenceService.completeSleepRebuild(anchor: "initial")
assert(PersistenceService.loadSleepSyncState()?.dirtyFrom != nil)
PersistenceService.completeSleepRebuild(anchor: "corrected")
assert(PersistenceService.loadSleepSyncState()?.dirtyFrom == nil)
print("PASS: explicit HealthKit correction updates L1, invalidates affected L2 only and survives stale replay")

L1Repository.samples = [correctedSleep]
L1Repository.garmin = .init(responses: [], dailyRecords: [])
assert(L2Engine().processSleepBatch(for: request)?.first { $0.metricKey == "sleep.total_seconds" }?.value == 25200)
assert(PersistenceService.applySleepChanges(samples: [], deletedIDs: [correctedSleep.id], expectedAnchor: "corrected", nextAnchor: "last-deletion"))
L1Repository.samples = []
assert(L2Engine().processSleepBatch(for: request)?.isEmpty == true)
assert(!repository.load(from: day, to: end).contains { $0.source == affectedSource && $0.metricKey.hasPrefix("sleep.") })
assert(repository.load(from: day, to: end).contains { $0.source == "GarminConnect" && $0.metricKey == "night.hrv.average" })
print("PASS: corrected interval rebuilds and deleting the last interval leaves no stale Apple sleep summary")

let oldNight = Calendar.current.date(byAdding: .day, value: -12, to: day)!
let oldNightString = dateFormat.string(from: oldNight)
let oldGarmin = daily(["calendarDate": oldNightString, "sleepTimeSeconds": 27000, "remSleepSeconds": 2200], date: oldNightString, fetchedAt: day)
let revisedGarmin = daily(["calendarDate": oldNightString, "sleepTimeSeconds": 21600], date: oldNightString, fetchedAt: day.addingTimeInterval(10))
let placeholderGarmin = daily(["calendarDate": oldNightString, "sleepTimeSeconds": 0], date: oldNightString, fetchedAt: day.addingTimeInterval(20))
let shortRequest = L2ProcessingRequest(startDate: day, endDate: noon, garminDataType: "", garminStartDate: oldNightString, garminEndDate: dayString)
L1Repository.garmin = oldGarmin
assert(L2Engine().processSleepBatch(for: shortRequest, garminHistoryStart: oldNight)?.contains { $0.metricKey == "sleep.total_seconds" && $0.value == 27000 } == true)
let oldSummary = repository.loadSleepSummary(for: oldNight)
assert(oldSummary?.remSleepSeconds == 2200)
L1Repository.garmin = .init(responses: [], dailyRecords: oldGarmin.dailyRecords + revisedGarmin.dailyRecords + placeholderGarmin.dailyRecords)
assert(L2Engine().processSleepBatch(for: shortRequest, garminHistoryStart: oldNight)?.contains { $0.metricKey == "sleep.total_seconds" && $0.value == 21600 } == true)
assert(repository.loadSleepSummary(for: oldNight)?.totalSleepSeconds == 21600)
assert(repository.loadSleepSummary(for: oldNight)?.remSleepSeconds == nil)
assert(L2Engine().processSleepBatch(for: shortRequest, garminHistoryStart: oldNight)?.isEmpty == true)
print("PASS: Garmin revision outside the short window updates only changed historical results and removes obsolete stages")

let sleepEndpoint = "/wellness-service/wellness/dailySleepData/test"
for (index, seconds) in [27000, 21600, 27000, 27000].enumerated() {
 PersistenceService.saveGarminDailyRawRecord(
  dataType: sleepEndpoint, endpoint: sleepEndpoint, calendarDate: oldNightString,
  sourceCalendarDate: oldNightString, rawJSON: json(["calendarDate": oldNightString, "sleepTimeSeconds": seconds]),
  fetchedAt: day.addingTimeInterval(Double(index))
 )
}
var revisionQuery: OpaquePointer?
assert(sqlite3_prepare_v2(db, "SELECT json_extract(raw_json, '$.sleepTimeSeconds') FROM garmin_daily_raw_records ORDER BY fetched_at", -1, &revisionQuery, nil) == SQLITE_OK)
var savedRevisions: [Int] = []
while sqlite3_step(revisionQuery) == SQLITE_ROW { savedRevisions.append(Int(sqlite3_column_int(revisionQuery, 0))) }
sqlite3_finalize(revisionQuery)
assert(savedRevisions == [27000, 21600, 27000])
print("PASS: Garmin can revert to a previous revision while identical consecutive downloads are skipped")

let intake = L2IntakeEngine()
func sql(_ statement: String) {
 assert(sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK)
}
sql("INSERT INTO meals VALUES ('intake-meal', \\(noon.timeIntervalSince1970)), ('pending-analysis', \\(day.timeIntervalSince1970)), ('tomorrow-meal', \\(end.timeIntervalSince1970));")
sql("INSERT INTO meal_analysis VALUES ('intake-meal', 550.75, 40.5, 60, 20, 8), ('tomorrow-meal', 900, 20, 60, 20, 10);")
let nutrition = intake.nutrition(for: day)
assert(nutrition.mealCount == 2 && nutrition.calories == 550.75 && nutrition.protein == 40.5)
assert(nutrition.carbohydrates == 60 && nutrition.fat == 20 && nutrition.fiber == 8)
assert(intake.nutrition(for: end).calories == 900)
print("PASS: L2 nutrition preserves legacy meal counts, macros and local-day boundary")
let baselineIntake = repository.loadVersionedRecords(from: day, to: end, source: "LocalMeals", version: "daily-intake-v1")
assert(baselineIntake.count == 6 && baselineIntake.allSatisfy { $0.inputRecordIDs == ["intake-meal", "pending-analysis"] })
_ = intake.nutrition(for: day)
assert(Set(repository.loadVersionedRecords(from: day, to: end, source: "LocalMeals", version: "daily-intake-v1").map(\\.id)) == Set(baselineIntake.map(\\.id)))
sql("UPDATE meal_analysis SET calories = 410, protein = 28 WHERE meal_id = 'intake-meal';")
assert(intake.nutrition(for: day).calories == 410 && intake.nutrition(for: day).protein == 28)
sql("DELETE FROM meals WHERE id IN ('intake-meal', 'pending-analysis');")
assert(intake.nutrition(for: day).mealCount == 0 && intake.nutrition(for: day).calories == 0)
assert(intake.nutrition(for: end).calories == 900)
print("PASS: meal edit and final deletion replace the persisted L2 totals without touching another day")
let coffee = LiquidConsumption(date: noon, category: .coffee, beverage: "test",
 nutrition: .init(calories: 24, protein: 2, carbohydrates: 4, fat: 1, sugar: 3, caffeine: 90))
let tomorrowCoffee = LiquidConsumption(date: end, category: .coffee, beverage: "test",
 nutrition: .init(calories: 200, caffeine: 80))
let drinks = intake.liquids(for: day, consumptions: [coffee, tomorrowCoffee])
assert(drinks.beverageCount == 1 && drinks.nutrition == coffee.nutrition)
let edited = LiquidConsumption(id: coffee.id, date: noon, category: .coffee, beverage: "test",
 nutrition: .init(calories: 12, caffeine: 45))
assert(intake.liquids(for: day, consumptions: [edited]).nutrition.caffeine == 45)
assert(intake.liquids(for: day, consumptions: []).beverageCount == 0)
assert(repository.loadVersionedRecords(from: day, to: end, source: "LocalBeverages", version: "daily-intake-v1").allSatisfy { $0.value == 0 && $0.inputRecordIDs.isEmpty })
print("PASS: beverage add, edit and reset update L2 without combining beverage and meal calories")
L1Repository.waterLiters = 1.25
assert(intake.todayWater() == 1.25)
L1Repository.waterLiters = 0
assert(intake.todayWater() == 0)
print("PASS: water is stored independently and a reset replaces its previous value")
let scoreEngine = L2HealthScoreEngine()
let dryScore = scoreEngine.resolve(for: day, water: 0, activity: 60, sleep: 0)
assert(dryScore == L2HealthScores(water: 0, activity: 60, sleep: 0, total: 30))
let hydration = HealthScoreCalculator.liquidScore(current: 0.75, target: 2.5)
let hydratedScore = scoreEngine.resolve(for: day, water: hydration, activity: 60, sleep: 0)
assert(hydratedScore.water == 35 && hydratedScore.total == 48)
func scoreRows() -> [L2MetricRecord] {
 repository.loadVersionedRecords(from: day, to: end, source: "DailyHealthScore", version: "health-score-v2")
}
let saved = scoreRows()
assert(saved.count == 4 && saved.first { $0.metricKey == "score.total" }?.value == 48)
assert(L2HealthScoreEngine().resolve(for: day, water: hydration, activity: 60, sleep: 0) == hydratedScore)
assert(scoreRows().map(\.id) == saved.map(\.id))
_ = scoreEngine.resolve(for: end, water: 100, activity: 100, sleep: 100)
assert(scoreRows().map(\.id) == saved.map(\.id))
print("PASS: hydration updates the four daily scores; unchanged inputs reuse persisted rows after reopening the reader")
let balanceEngine = L2EnergyBalanceEngine()
let deficit = balanceEngine.resolve(for: day, intake: 1600, active: 350, resting: 1500)
assert(deficit == L2EnergyBalance(intake: 1600, burned: 1850, balance: 250))
func balanceRows() -> [L2MetricRecord] {
 repository.loadVersionedRecords(from: day, to: end, source: "DailyEnergyBalance", version: "energy-balance-v1")
}
let surplus = balanceEngine.resolve(for: day, intake: 2000, active: 350, resting: 1500)
assert(surplus == L2EnergyBalance(intake: 2000, burned: 1850, balance: -150))
let savedBalanceRows = balanceRows()
assert(savedBalanceRows.count == 3 && savedBalanceRows.first { $0.metricKey == "energy.balance" }?.value == -150)
assert(L2EnergyBalanceEngine().resolve(for: day, intake: 2000, active: 350, resting: 1500) == surplus)
_ = balanceEngine.resolve(for: end, intake: 0, active: 0, resting: 0)
assert(balanceRows().map(\.id) == savedBalanceRows.map(\.id))
print("PASS: energy balance preserves the sign and expenditure composition, replaces edits and isolates daily records")



'''
code += "enum HealthCalculator {\n" + balance_formula + "}\n"
code += r'''
assert(HealthScoreCalculator.sleepScore(sleepHours: 7, primeSleepHours: 3, remMinutes: 120, hrv: 90, hrvBaseline: 100, heartRate: 66, heartRateBaseline: 60) == 100)
assert(HealthScoreCalculator.sleepScore(sleepHours: 7, primeSleepHours: 3, remMinutes: 120, hrv: 70, hrvBaseline: 100, heartRate: 78, heartRateBaseline: 60) == 80)
assert(HealthScoreCalculator.sleepScore(sleepHours: 7, primeSleepHours: 3, remMinutes: 90, hrv: nil, hrvBaseline: nil, heartRate: nil, heartRateBaseline: nil) == 88)
assert(HealthScoreCalculator.sleepScore(sleepHours: 0, primeSleepHours: 3, remMinutes: 120, hrv: 100, hrvBaseline: 100, heartRate: 60, heartRateBaseline: 60) == 0)
print("PASS: new sleep weights, REM midpoint, tolerance edges, missing signals and no-sleep state")
let scoreCalendar = Calendar.current
let scoreDay = scoreCalendar.date(byAdding: .day, value: 40, to: day)!
let scoreEnd = scoreCalendar.date(byAdding: .day, value: 1, to: scoreDay)!
func scoreRecord(_ key: String, _ value: Double, _ offset: Int, source: String = "GarminConnect", version: String = "night-metrics-v1") -> L2MetricRecord {
 let start = scoreCalendar.date(byAdding: .day, value: offset, to: scoreDay)!
 return L2MetricRecord(metricKey: key, value: value, unit: nil,
  periodStart: start, periodEnd: key.hasPrefix("sleep.") ? scoreEnd : start.addingTimeInterval(7*3600),
  source: source, inputRecordIDs: [], calculationVersion: version)
}
assert(repository.save([
 scoreRecord("sleep.total_seconds",24984,0,version:"sleep-v2"),
 scoreRecord("sleep.prime_seconds",10080,0,version:"sleep-v2"),
 scoreRecord("sleep.rem_seconds",4020,0,version:"sleep-v2"),
 scoreRecord("night.hrv.average",34,0), scoreRecord("night.heartRate.average",68,0)
]))
for offset in -6 ... -1 {
 assert(repository.save([scoreRecord("night.hrv.average",37,offset), scoreRecord("night.heartRate.average",68,offset)]))
}
let preliminary = L2SleepScoreEngine().resolve(for: scoreDay)
assert(preliminary.hrvNights == 6 && preliminary.heartRateNights == 6 && preliminary.isPreliminary)
assert(repository.save([scoreRecord("night.hrv.average",37,-7), scoreRecord("night.heartRate.average",68,-7)]))
let ready = L2SleepScoreEngine().resolve(for: scoreDay)
assert(ready.hrvNights == 7 && ready.heartRateNights == 7 && !ready.isPreliminary && ready.score == 81)
assert(repository.save([scoreRecord("night.hrv.average",1000,-1,source:"AppleHealth:other")]))
assert(L2SleepScoreEngine().resolve(for: scoreDay).score == 81)
print("PASS: seven prior same-source nights unlock quality scoring; current day and another source cannot contaminate baseline")
let batteryPath = "/usersummary-service/usersummary/daily"
func batteryRaw(_ value: Any, dayLabel: String = dayString, fetched: Date = day) -> L1GarminRecords {
 .init(responses: [], dailyRecords: [(dataType: batteryPath, endpoint: batteryPath,
 calendarDate: dayLabel, fetchedAt: fetched, sourceCalendarDate: dayLabel,
 rawJSON: json(["bodyBatteryMostRecentValue": value]))])
}
L1Repository.garmin = batteryRaw(46)
assert(L2BodyBatteryEngine().level(for: day) == 46)
L1Repository.garmin = batteryRaw(5, fetched: day.addingTimeInterval(60))
assert(L2BodyBatteryEngine().level(for: day) == 5)
L1Repository.garmin = batteryRaw(NSNull())
assert(L2BodyBatteryEngine().level(for: day) == nil)
L1Repository.garmin = batteryRaw(120)
assert(L2BodyBatteryEngine().level(for: day) == nil)
L1Repository.garmin = batteryRaw(46, dayLabel: previousString)
assert(L2BodyBatteryEngine().level(for: day) == nil)
print("PASS: Body Battery reads and updates Garmin values; missing, out-of-range and previous-day data never become today's charge")

'''
with tempfile.TemporaryDirectory(prefix="udc-l2-sqlite-") as temp:
    work = Path(temp)
    main = work / "main.swift"
    main.write_text(code)
    sources = [root / "UmitDietCompanion/Services/Providers/L2" / name for name in (
        "L2MetricRecord.swift", "L2SleepSummary.swift", "L2Repository.swift", "L2Engine.swift", "L2NightMetricSummary.swift", "L2DailyMetricsEngine.swift", "L2IntakeEngine.swift", "L2HealthScoreEngine.swift", "L2EnergyBalanceEngine.swift", "L2SleepScoreEngine.swift", "L2BodyBatteryEngine.swift")]
    sources.append(root / "UmitDietCompanion/Services/HealthScoreCalculator.swift")
    sources.append(root / "UmitDietCompanion/Screens/Sleep/SleepMetricChartData.swift")
    sources.append(root / "UmitDietCompanion/Screens/Activities/ActivityRawData.swift")
    sources.append(root / "UmitDietCompanion/Screens/Liquids/LiquidConsumption.swift")
    binary = work / "checks"
    subprocess.run(["swiftc", "-module-cache-path", str(work / "module-cache"),
                    *map(str, sources), str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
