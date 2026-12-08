//
//  DatabaseManager.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 15.08.2026.
//

import Foundation
import SQLite3

final class DatabaseManager {

    // MARK: - Singleton

    static let shared =
        DatabaseManager()

    // MARK: - Constants

    private let databaseFileName =
        "UmitDietCompanion.sqlite"

    private let currentSchemaVersion =
        16

    // MARK: - Database

    private var database:
        OpaquePointer?

    /// Serializes access to the shared SQLite connection across async callers.
    /// Recursive locking allows database helpers to be called safely from a locked operation.
    private let databaseLock = NSRecursiveLock()

    // MARK: - Initialization

    private init() {

        openDatabase()

        enableForeignKeys()

        createSchema()
    }

    deinit {

        closeDatabase()
    }

    // MARK: - Database Path

    private var databaseURL:
        URL {

        let fileManager =
            FileManager.default

        let applicationSupportURL =
            fileManager.urls(
                for:
                    .applicationSupportDirectory,
                in:
                    .userDomainMask
            )[0]

        let appDirectoryURL =
            applicationSupportURL
                .appendingPathComponent(
                    "UmitDietCompanion",
                    isDirectory:
                        true
                )

        if !fileManager.fileExists(
            atPath:
                appDirectoryURL.path
        ) {

            do {

                try fileManager.createDirectory(
                    at:
                        appDirectoryURL,
                    withIntermediateDirectories:
                        true
                )

            } catch {

                print(
                    "❌ Failed to create application directory:",
                    error
                )
            }
        }

        return
            appDirectoryURL
                .appendingPathComponent(
                    databaseFileName
                )
    }

    // MARK: - Open Database

    private func openDatabase() {

        let path =
            databaseURL.path

        let result =
            sqlite3_open(
                path,
                &database
            )

        if result != SQLITE_OK {

            print(
                "❌ Failed to open SQLite database."
            )

            if let database {

                print(
                    "SQLite error:",
                    String(
                        cString:
                            sqlite3_errmsg(
                                database
                            )
                    )
                )
            }

            sqlite3_close(
                database
            )

            database = nil

            return
        }

        print(
            "✅ SQLite database opened:"
        )

        print(
            path
        )
    }

    // MARK: - Close Database

    private func closeDatabase() {

        guard let database else {
            return
        }

        sqlite3_close(
            database
        )

        self.database =
            nil

        print(
            "✅ SQLite database closed"
        )
    }

    // MARK: - Foreign Keys

    private func enableForeignKeys() {

        execute(
            """
            PRAGMA foreign_keys = ON;
            """
        )
    }

    // MARK: - Schema

    private func createSchema() {

        guard database != nil else {

            print(
                "❌ Cannot create schema. Database is not open."
            )

            return
        }

        createUserProfileHistoryTable()

        createDailyHealthSnapshotsTable()

        createDailyHealthMetricsTable()

        createActivitiesTable()

        createActivityRawSamplesTable()

        createActivityRawWorkoutsTable()

        createActivityRawRoutePointsTable()

        createMealsTable()

        createMealAnalysisTable()
        createL2MetricRecordsTable()

        if migrateSchema() {

            setSchemaVersion()

            print(
                "✅ SQLite schema ready"
            )

        } else {

            print(
                "❌ SQLite schema migration failed. Schema version was not advanced."
            )
        }
    }

    // MARK: - User Profile History

    private func createUserProfileHistoryTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS user_profile_history (

                id TEXT PRIMARY KEY,

                valid_from REAL NOT NULL,

                valid_to REAL,

                name TEXT NOT NULL,

                birth_date REAL NOT NULL,

                gender TEXT NOT NULL,

                height REAL NOT NULL,

                start_weight REAL NOT NULL,

                target_weight REAL NOT NULL,

                activity_level TEXT NOT NULL,

                eating_style TEXT NOT NULL,

                calorie_goal INTEGER NOT NULL,

                water_goal INTEGER NOT NULL,

                step_goal INTEGER NOT NULL,

                sleep_goal REAL NOT NULL,

                coach_personality TEXT NOT NULL,

                opportunity_coaching_enabled INTEGER NOT NULL,

                allow_habit_learning INTEGER NOT NULL

            );
            """
        )
    }

    // MARK: - Daily Health Snapshots

    private func createDailyHealthSnapshotsTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS daily_health_snapshots (

                id INTEGER PRIMARY KEY AUTOINCREMENT,

                date TEXT NOT NULL UNIQUE,

                profile_version_id TEXT NOT NULL,

                health_score INTEGER NOT NULL,

                FOREIGN KEY (
                    profile_version_id
                )
                REFERENCES user_profile_history(id)

            );
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_daily_health_snapshots_date
            ON daily_health_snapshots(date);
            """
        )
    }

    // MARK: - Daily Health Metrics

    private func createDailyHealthMetricsTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS daily_health_metrics (

                snapshot_id INTEGER PRIMARY KEY,

                steps INTEGER NOT NULL,

                water_intake INTEGER NOT NULL,

                calorie_intake INTEGER NOT NULL,

                active_calories_burned INTEGER NOT NULL,

                resting_calories_burned INTEGER NOT NULL,

                sleep_hours REAL NOT NULL,

                deep_sleep REAL NOT NULL,

                core_sleep REAL NOT NULL,

                rem_sleep REAL NOT NULL,

                awake_time REAL NOT NULL,

                time_in_bed REAL NOT NULL,

                deep_sleep_percentage REAL NOT NULL,

                core_sleep_percentage REAL NOT NULL,

                rem_sleep_percentage REAL NOT NULL,

                sleep_efficiency REAL NOT NULL,

                resting_heart_rate INTEGER NOT NULL,

                hrv REAL NOT NULL,

                has_hrv_data INTEGER NOT NULL,

                spo2 REAL NOT NULL,

                has_spo2_data INTEGER NOT NULL,

                respiratory_rate REAL NOT NULL,

                has_respiratory_rate_data INTEGER NOT NULL,

                weight REAL NOT NULL,

                FOREIGN KEY (
                    snapshot_id
                )
                REFERENCES daily_health_snapshots(id)
                ON DELETE CASCADE

            );
            """
        )
    }

    // MARK: - Activities

    private func createActivitiesTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS activities (

                id TEXT PRIMARY KEY,

                activity_name TEXT NOT NULL,

                duration REAL NOT NULL,

                distance_km REAL,

                calories REAL NOT NULL,

                start_date REAL NOT NULL

            );
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_activities_start_date
            ON activities(start_date);
            """
        )
    }

    // MARK: - Raw Activity Samples

    private func createActivityRawSamplesTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS activity_raw_samples (

                id TEXT PRIMARY KEY,

                metric_type TEXT NOT NULL,

                value REAL,

                unit TEXT,

                start_date REAL NOT NULL,

                end_date REAL NOT NULL,

                source_name TEXT,

                source_bundle_identifier TEXT,

                metadata_json TEXT

            );
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_activity_raw_samples_metric_type
            ON activity_raw_samples(metric_type);
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_activity_raw_samples_start_date
            ON activity_raw_samples(start_date);
            """
        )
    }

    // MARK: - Raw Activity Workouts

    private func createActivityRawWorkoutsTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS activity_raw_workouts (

                id TEXT PRIMARY KEY,

                activity_type TEXT NOT NULL,

                start_date REAL NOT NULL,

                end_date REAL NOT NULL,

                duration REAL NOT NULL,

                total_energy_burned REAL,

                total_distance REAL,

                source_name TEXT,

                source_bundle_identifier TEXT

            );
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_activity_raw_workouts_start_date
            ON activity_raw_workouts(start_date);
            """
        )
    }

    // MARK: - Raw Workout Route Points

    private func createActivityRawRoutePointsTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS activity_raw_route_points (

                id INTEGER PRIMARY KEY AUTOINCREMENT,

                workout_id TEXT NOT NULL,

                timestamp REAL NOT NULL,

                latitude REAL NOT NULL,

                longitude REAL NOT NULL,

                altitude REAL NOT NULL,

                speed REAL,

                course REAL,

                horizontal_accuracy REAL,

                vertical_accuracy REAL,

                FOREIGN KEY (
                    workout_id
                )
                REFERENCES activity_raw_workouts(id)
                ON DELETE CASCADE

            );
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_activity_raw_route_points_workout_id
            ON activity_raw_route_points(workout_id);
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_activity_raw_route_points_timestamp
            ON activity_raw_route_points(timestamp);
            """
        )
    }

    // MARK: - Meals

    private func createMealsTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS meals (

                id TEXT PRIMARY KEY,

                meal_type TEXT NOT NULL,

                source TEXT NOT NULL,

                food_description TEXT NOT NULL,

                created_at REAL NOT NULL

            );
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_meals_created_at
            ON meals(created_at);
            """
        )
    }

    // MARK: - Meal Analysis

    private func createMealAnalysisTable() {

        execute(
            """
            CREATE TABLE IF NOT EXISTS meal_analysis (

                meal_id TEXT PRIMARY KEY,

                calories REAL,

                protein REAL,

                carbohydrates REAL,

                fat REAL,

                fiber REAL,

                confidence TEXT NOT NULL,

                protein_score INTEGER NOT NULL,

                fiber_score INTEGER NOT NULL,

                overall_score INTEGER NOT NULL,

                detected_foods_json TEXT NOT NULL,

                FOREIGN KEY (
                    meal_id
                )
                REFERENCES meals(id)
                ON DELETE CASCADE

            );
            """
        )

        execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_meal_analysis_meal_id
            ON meal_analysis(meal_id);
            """
        )
    }

    // MARK: - L2 Metric Records

    private func createL2MetricRecordsTable() {
        execute(
            """
            CREATE TABLE IF NOT EXISTS l2_metric_records (
                id TEXT PRIMARY KEY,
                metric_key TEXT NOT NULL,
                value REAL NOT NULL,
                unit TEXT,
                period_start REAL NOT NULL,
                period_end REAL NOT NULL,
                source TEXT NOT NULL,
                calculated_at REAL NOT NULL,
                input_record_ids_json TEXT NOT NULL DEFAULT '[]',
                calculation_version TEXT NOT NULL,
                metadata_json TEXT
            );
            """
        )
    }

    // MARK: - Schema Migration

    
    private func migrateSchema() -> Bool {

        let version = currentDatabaseSchemaVersion()

        if version >= currentSchemaVersion {
            return true
        }

        if version < 4 {
            guard migrateToVersion4() else {
                return false
            }
        }

        if version < 5 {
            guard migrateToVersion5() else {
                return false
            }
        }

        if version < 6 {
            guard migrateToVersion6() else {
                return false
            }
        }

        if version < 8 {
            guard migrateToVersion8() else {
                return false
            }
        }

        if version < 9 {
            guard migrateToVersion9() else {
                return false
            }
        }

        if version < 10 {
            guard migrateToVersion10() else {
                return false
            }
        }

        if version < 11 {
            guard migrateToVersion11() else {
                return false
            }
        }

        if version < 12 {
            guard migrateToVersion12() else {
                return false
            }
        }

        if version < 13 {
            guard migrateToVersion13() else {
                return false
            }
        }

        if version < 14 && !columnExists(table: "user_profile_history", column: "monthly_weight_loss_goal") {
            guard execute("ALTER TABLE user_profile_history ADD COLUMN monthly_weight_loss_goal REAL NOT NULL DEFAULT 0;") else { return false }
        }

        if version < 15 {
            guard migrateToVersion15() else { return false }
        }
        if version < 16 {
            guard migrateToVersion16() else { return false }
        }
        return true
    }

    private func migrateToVersion16() -> Bool {
        execute("""
        CREATE TABLE IF NOT EXISTS custom_foods (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            category TEXT NOT NULL,
            calories_per100g REAL NOT NULL,
            protein_per100g REAL NOT NULL,
            carbohydrates_per100g REAL NOT NULL,
            fat_per100g REAL NOT NULL,
            fiber_per100g REAL,
            payload TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        """)
    }

    private func migrateToVersion15() -> Bool {
        // Rebuild in one transaction so absent nutrients remain SQL NULL.
        let sql = """
        BEGIN IMMEDIATE;
        CREATE TABLE meal_analysis_nullable (
            meal_id TEXT PRIMARY KEY REFERENCES meals(id) ON DELETE CASCADE,
            calories REAL, protein REAL, carbohydrates REAL, fat REAL, fiber REAL,
            confidence TEXT NOT NULL,
            protein_score INTEGER NOT NULL, fiber_score INTEGER NOT NULL, overall_score INTEGER NOT NULL,
            detected_foods_json TEXT NOT NULL, component_nutrition_json TEXT
        );
        INSERT INTO meal_analysis_nullable
        SELECT meal_id, calories, protein, carbohydrates, fat, fiber, confidence,
               protein_score, fiber_score, overall_score, detected_foods_json, component_nutrition_json
        FROM meal_analysis;
        DROP TABLE meal_analysis;
        ALTER TABLE meal_analysis_nullable RENAME TO meal_analysis;
        CREATE INDEX idx_meal_analysis_meal_id ON meal_analysis(meal_id);
        COMMIT;
        """
        guard execute(sql) else {
            _ = execute("ROLLBACK;")
            return false
        }
        return true
    }

    // MARK: - Migration 4

    private func migrateToVersion4() -> Bool {

        guard !columnExists(
            table: "meal_analysis",
            column: "component_nutrition_json"
        ) else {

            print(
                "ℹ️ meal_analysis.component_nutrition_json already exists"
            )

            return true
        }

        let success =
            execute(
                """
                ALTER TABLE meal_analysis
                ADD COLUMN component_nutrition_json TEXT;
                """
            )

        if success {

            print(
                "✅ SQLite schema migrated to version 4"
            )

        } else {

            print(
                "❌ Failed to migrate SQLite schema to version 4"
            )
        }

        return success
    }

    // MARK: - Migration 5

    private func migrateToVersion5() -> Bool {

        let personalitySuccess =
            execute(
                """
                ALTER TABLE user_profile_history
                ADD COLUMN coach_personality TEXT
                NOT NULL
                DEFAULT 'balanced';
                """
            )

        guard personalitySuccess else {
            return false
        }

        let opportunitySuccess =
            execute(
                """
                ALTER TABLE user_profile_history
                ADD COLUMN opportunity_coaching_enabled INTEGER
                NOT NULL
                DEFAULT 1;
                """
            )

        guard opportunitySuccess else {
            return false
        }

        let habitLearningSuccess =
            execute(
                """
                ALTER TABLE user_profile_history
                ADD COLUMN allow_habit_learning INTEGER
                NOT NULL
                DEFAULT 1;
                """
            )

        guard habitLearningSuccess else {
            return false
        }

        print(
            "✅ SQLite schema migrated to version 5"
        )

        return true
    }

    // MARK: - Migration 6

    private func migrateToVersion6() -> Bool {

        let success =
            execute(
                """
                UPDATE user_profile_history
                SET water_goal = water_goal * 1000;
                """
            )

        guard success else {

            print(
                "❌ Failed to migrate water_goal to milliliters."
            )

            return false
        }

        print(
            "💧 SQLite water_goal migrated from liters to milliliters"
        )

        print(
            "✅ SQLite schema migrated to version 6"
        )

        return true
    }

    // MARK: - Migration 7

    private func migrateToVersion7() -> Bool {

        print(
            "🏃 Creating raw Activity storage..."
        )

        createActivityRawSamplesTable()

        createActivityRawWorkoutsTable()

        createActivityRawRoutePointsTable()

        print(
            "✅ SQLite schema migrated to version 7"
        )

        return true
    }
    
    // MARK: - Migration 8

    private func migrateToVersion8() -> Bool {

        print(
            "🔋 Creating Garmin Body Battery raw storage..."
        )

        let success =
            execute(
                """
                CREATE TABLE IF NOT EXISTS garmin_body_battery_raw_samples (

                    id TEXT PRIMARY KEY,

                    timestamp REAL NOT NULL,

                    body_battery_level INTEGER NOT NULL,

                    event_type TEXT NOT NULL,

                    version INTEGER NOT NULL,

                    calendar_date TEXT NOT NULL

                );
                """
            )

        guard success else {

            print(
                "❌ Failed to create Garmin Body Battery raw storage."
            )

            return false
        }

        let indexSuccess =
            execute(
                """
                CREATE INDEX IF NOT EXISTS
                idx_garmin_body_battery_raw_timestamp
                ON garmin_body_battery_raw_samples(timestamp);
                """
            )

        guard indexSuccess else {

            print(
                "❌ Failed to create Garmin Body Battery timestamp index."
            )

            return false
        }

        print(
            "🔋 Garmin Body Battery raw storage created."
        )

        print(
            "✅ SQLite schema migrated to version 8"
        )

        return true
    }
    


    // MARK: - Migration 12: Persisted L2 metric records

    private func migrateToVersion12() -> Bool {
        guard execute(
            """
            CREATE TABLE IF NOT EXISTS l2_metric_records (
                id TEXT PRIMARY KEY,
                metric_key TEXT NOT NULL,
                value REAL NOT NULL,
                unit TEXT,
                period_start REAL NOT NULL,
                period_end REAL NOT NULL,
                source TEXT NOT NULL,
                calculated_at REAL NOT NULL,
                input_record_ids_json TEXT NOT NULL DEFAULT '[]',
                calculation_version TEXT NOT NULL,
                metadata_json TEXT
            );
            """
        ) else {
            print("❌ Failed to create L2 metric records table.")
            return false
        }

        guard execute(
            """
            CREATE INDEX IF NOT EXISTS idx_l2_metric_records_period
            ON l2_metric_records(period_start, period_end);
            """
        ) else {
            print("❌ Failed to create L2 metric records period index.")
            return false
        }

        guard execute(
            """
            CREATE INDEX IF NOT EXISTS idx_l2_metric_records_key_source
            ON l2_metric_records(metric_key, source);
            """
        ) else {
            print("❌ Failed to create L2 metric records key/source index.")
            return false
        }

        print("✅ SQLite schema migrated to version 12")
        return true
    }

    // MARK: - Migration 11: Night average heart rate history

    private func migrateToVersion11() -> Bool {
        if columnExists(table: "daily_health_metrics", column: "night_average_heart_rate") {
            return true
        }

        guard execute(
            "ALTER TABLE daily_health_metrics ADD COLUMN night_average_heart_rate REAL NOT NULL DEFAULT 0;"
        ) else {
            print("❌ Failed to add night_average_heart_rate history column.")
            return false
        }

        print("✅ SQLite schema migrated to version 11")
        return true
    }

    // MARK: - Migration 10: Date-indexed Garmin raw records

    private func migrateToVersion10() -> Bool {

        print("📡 Creating date-indexed Garmin raw records storage...")

        guard execute(
            """
            CREATE TABLE IF NOT EXISTS garmin_daily_raw_records (
                id TEXT PRIMARY KEY,
                data_type TEXT NOT NULL,
                endpoint TEXT NOT NULL,
                calendar_date TEXT NOT NULL,
                fetched_at REAL NOT NULL,
                source_calendar_date TEXT NOT NULL,
                raw_json TEXT NOT NULL
            );
            """
        ) else {
            print("❌ Failed to create Garmin daily raw records storage.")
            return false
        }

        guard execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_garmin_daily_raw_records_type_date
            ON garmin_daily_raw_records(data_type, calendar_date);
            """
        ) else {
            print("❌ Failed to create Garmin daily raw records date index.")
            return false
        }

        guard execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_garmin_daily_raw_records_endpoint_date
            ON garmin_daily_raw_records(endpoint, calendar_date);
            """
        ) else {
            print("❌ Failed to create Garmin daily raw records endpoint index.")
            return false
        }

        print("✅ SQLite schema migrated to version 10")
        return true
    }

    // MARK: - Migration 9

    private func migrateToVersion9() -> Bool {

        print("📡 Creating Garmin raw response storage...")

        let success = execute(
            """
            CREATE TABLE IF NOT EXISTS garmin_raw_responses (

                id TEXT PRIMARY KEY,

                data_type TEXT NOT NULL,

                endpoint TEXT NOT NULL,

                calendar_date TEXT NOT NULL,

                fetched_at REAL NOT NULL,

                raw_json TEXT NOT NULL

            );
            """
        )

        guard success else {
            print("❌ Failed to create Garmin raw response storage.")
            return false
        }

        let dataTypeIndexSuccess = execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_garmin_raw_responses_data_type_date
            ON garmin_raw_responses(data_type, calendar_date);
            """
        )

        guard dataTypeIndexSuccess else {
            print("❌ Failed to create Garmin raw response data type index.")
            return false
        }

        let fetchedAtIndexSuccess = execute(
            """
            CREATE INDEX IF NOT EXISTS
            idx_garmin_raw_responses_fetched_at
            ON garmin_raw_responses(fetched_at);
            """
        )

        guard fetchedAtIndexSuccess else {
            print("❌ Failed to create Garmin raw response timestamp index.")
            return false
        }

        print("📡 Garmin raw response storage created.")
        print("✅ SQLite schema migrated to version 9")

        return true
    }


    // MARK: - Migration 13: L1 query outcomes / negative results

    private func migrateToVersion13() -> Bool {
        guard execute(
            """
            CREATE TABLE IF NOT EXISTS l1_query_outcomes (
                id TEXT PRIMARY KEY NOT NULL,
                source TEXT NOT NULL,
                data_type TEXT NOT NULL,
                endpoint TEXT NOT NULL,
                range_start TEXT NOT NULL,
                range_end TEXT NOT NULL,
                status TEXT NOT NULL,
                returned_count INTEGER,
                error_domain TEXT,
                error_code INTEGER,
                error_message TEXT,
                fetched_at REAL NOT NULL,
                persistence_status TEXT NOT NULL DEFAULT 'NOT_VERIFIED',
                persisted_count INTEGER
            );
            """
        ) else {
            print("❌ Failed to create L1 query outcomes table.")
            return false
        }

        guard execute(
            """
            CREATE INDEX IF NOT EXISTS idx_l1_query_outcomes_lookup
            ON l1_query_outcomes(source, data_type, fetched_at);
            """
        ) else {
            print("❌ Failed to create L1 query outcomes index.")
            return false
        }

        print("✅ SQLite schema migrated to version 13 (L1 query outcomes)")
        return true
    }

    // MARK: - Current Schema Version

    private func currentDatabaseSchemaVersion() -> Int {

        guard let database else {
            return 0
        }

        var statement:
            OpaquePointer?

        guard sqlite3_prepare_v2(
            database,
            "PRAGMA user_version;",
            -1,
            &statement,
            nil
        ) == SQLITE_OK
        else {

            return 0
        }

        defer {
            sqlite3_finalize(
                statement
            )
        }

        guard sqlite3_step(
            statement
        ) == SQLITE_ROW
        else {

            return 0
        }

        return Int(
            sqlite3_column_int(
                statement,
                0
            )
        )
    }

    // MARK: - Column Exists

    private func columnExists(
        table: String,
        column: String
    ) -> Bool {

        guard let database else {
            return false
        }

        let sql =
            "PRAGMA table_info(\(table));"

        var statement:
            OpaquePointer?

        guard sqlite3_prepare_v2(
            database,
            sql,
            -1,
            &statement,
            nil
        ) == SQLITE_OK
        else {

            return false
        }

        defer {
            sqlite3_finalize(
                statement
            )
        }

        while sqlite3_step(
            statement
        ) == SQLITE_ROW {

            guard let nameCString =
                sqlite3_column_text(
                    statement,
                    1
                )
            else {
                continue
            }

            let name =
                String(
                    cString:
                        nameCString
                )

            if name == column {
                return true
            }
        }

        return false
    }

    // MARK: - Schema Version

    private func setSchemaVersion() {

        execute(
            """
            PRAGMA user_version =
            \(currentSchemaVersion);
            """
        )
    }

    // MARK: - SQL Execution

    @discardableResult
    func execute(
        _ sql: String
    ) -> Bool {

        databaseLock.lock()
        defer { databaseLock.unlock() }

        guard let database else {

            print(
                "❌ SQLite database is not available."
            )

            return false
        }

        var errorMessage:
            UnsafeMutablePointer<CChar>?

        let result =
            sqlite3_exec(
                database,
                sql,
                nil,
                nil,
                &errorMessage
            )

        if result != SQLITE_OK {

            if let errorMessage {

                print(
                    "❌ SQLite error:",
                    String(
                        cString:
                            errorMessage
                    )
                )

                sqlite3_free(
                    errorMessage
                )
            }

            print(
                "SQL:",
                sql
            )

            return false
        }

        return true
    }

    // MARK: - Database Access

    func withDatabase<T>(
        _ body:
            (
                OpaquePointer
            ) throws -> T
    ) rethrows -> T? {

        databaseLock.lock()
        defer { databaseLock.unlock() }

        guard let database else {

            print(
                "❌ SQLite database is not available."
            )

            return nil
        }

        return try body(
            database
        )
    }
}
