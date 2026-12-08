//
//  PersistenceService.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 15.08.2026.
//

import Foundation
import SQLite3

struct PersistenceService {

    // MARK: - Dependencies

    private static let database =
        DatabaseManager.shared

    // MARK: - SQLite

    private static let sqliteTransient =
        unsafeBitCast(
            -1,
            to: sqlite3_destructor_type.self
        )

    // MARK: - Water

    // MARK: - User-created food library

    static func loadCustomFoods() throws -> [CatalogFood] {
        guard let foods = try database.withDatabase({ db -> [CatalogFood] in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT payload FROM custom_foods ORDER BY created_at, id", -1, &statement, nil) == SQLITE_OK else {
                throw FoodCatalogError.customSaveFailed
            }
            defer { sqlite3_finalize(statement) }
            var foods: [CatalogFood] = []
            var result = sqlite3_step(statement)
            while result == SQLITE_ROW {
                guard let text = sqlite3_column_text(statement, 0),
                      let data = String(cString: text).data(using: .utf8) else { throw FoodCatalogError.invalidCatalog }
                let food = try JSONDecoder().decode(CatalogFood.self, from: data)
                guard food.isValid, food.sourceName == "Custom food" else { throw FoodCatalogError.invalidCatalog }
                foods.append(food)
                result = sqlite3_step(statement)
            }
            guard result == SQLITE_DONE else { throw FoodCatalogError.customSaveFailed }
            return foods
        }) else { throw FoodCatalogError.customSaveFailed }
        return foods
    }

    /// Import is atomic and idempotent. A legacy preference cannot overwrite a newer row.
    static func saveCustomFoods(_ foods: [CatalogFood], ignoringExisting: Bool = false) throws {
        guard foods.allSatisfy({ $0.isValid && $0.sourceName == "Custom food" }),
              Set(foods.map(\.id)).count == foods.count else { throw FoodCatalogError.invalidCatalog }
        guard let _ = try database.withDatabase({ db -> Bool in
            guard sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { throw FoodCatalogError.customSaveFailed }
            var committed = false
            defer { if !committed { sqlite3_exec(db, "ROLLBACK", nil, nil, nil) } }
            let sql = """
            INSERT INTO custom_foods
            (id, name, category, calories_per100g, protein_per100g, carbohydrates_per100g, fat_per100g, fiber_per100g, payload, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """ + (ignoringExisting ? " ON CONFLICT(id) DO NOTHING" : "")
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw FoodCatalogError.customSaveFailed }
            defer { sqlite3_finalize(statement) }
            for original in foods {
                var food = original
                food.method = "user_provided"
                food.referenceNotes = "User-entered nutrition per 100 g. Not an independently measured reference."
                let data = try JSONEncoder().encode(food)
                guard let payload = String(data: data, encoding: .utf8) else { throw FoodCatalogError.invalidCatalog }
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bindText(statement, index: 1, value: food.id)
                bindText(statement, index: 2, value: food.name)
                bindText(statement, index: 3, value: food.category.rawValue)
                bindDouble(statement, index: 4, value: food.caloriesPer100g)
                bindDouble(statement, index: 5, value: food.proteinPer100g)
                bindDouble(statement, index: 6, value: food.carbohydratesPer100g)
                bindDouble(statement, index: 7, value: food.fatPer100g)
                if let fiber = food.fiberPer100g { bindDouble(statement, index: 8, value: fiber) }
                else { sqlite3_bind_null(statement, 8) }
                bindText(statement, index: 9, value: payload)
                bindDate(statement, index: 10, date: Date())
                guard sqlite3_step(statement) == SQLITE_DONE else { throw FoodCatalogError.customSaveFailed }
            }
            guard sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else { throw FoodCatalogError.customSaveFailed }
            committed = true
            return true
        }) else { throw FoodCatalogError.customSaveFailed }
    }

    private static let waterKey =
        "waterAmount"

    private static let waterDateKey =
        "waterDate"

    static func saveWater(
        _ amount: Double
    ) {

        let defaults =
            UserDefaults.standard

        defaults.set(
            amount,
            forKey:
                waterKey
        )

        defaults.set(
            calendarDateString(
                Date()
            ),
            forKey:
                waterDateKey
        )
    }

    static func loadWater(for date: Date = Date()) -> Double {

        let defaults =
            UserDefaults.standard

        guard
            let savedDate =
                defaults.string(
                    forKey:
                        waterDateKey
                )
        else {

            return 0
        }

        let today =
            calendarDateString(
                date
            )

        guard
            savedDate == today
        else {

            return 0
        }

        return defaults.double(
            forKey:
                waterKey
        )
    }

    // MARK: - Meals

    /// Save both records atomically; a partial save never appears as a completed catalog meal.
    static func saveCatalogMeal(_ meal: Meal, analysis: MealAnalysis) -> Bool {
        defer { ReminderService.mealsChanged() }
        return database.withDatabase { db in
            guard analysis.nutrition != nil,
                  sqlite3_exec(db, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK else { return false }
            var committed = false
            defer { if !committed { sqlite3_exec(db, "ROLLBACK;", nil, nil, nil) } }
            saveMeal(meal)
            guard sqlite3_changes(db) == 1 else { return false }
            saveMealAnalysis(analysis, for: meal.id)
            guard loadMealAnalysis(for: meal.id) != nil,
                  sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK else { return false }
            committed = true
            return true
        } ?? false
    }

    /// A single transaction replaces the contents of an existing meal, never its identity/date.
    static func updateCatalogMeal(_ meal: Meal, analysis: MealAnalysis) -> Bool {
        defer { ReminderService.mealsChanged() }
        return database.withDatabase { db in
            guard analysis.nutrition != nil,
                  sqlite3_exec(db, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK else { return false }
            var committed = false
            defer { if !committed { sqlite3_exec(db, "ROLLBACK;", nil, nil, nil) } }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "UPDATE meals SET meal_type = ?, food_description = ? WHERE id = ?;", -1, &statement, nil) == SQLITE_OK else { return false }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: meal.type.rawValue)
            bindText(statement, index: 2, value: meal.foodDescription)
            bindText(statement, index: 3, value: meal.id.uuidString)
            guard sqlite3_step(statement) == SQLITE_DONE, sqlite3_changes(db) == 1 else { return false }
            saveMealAnalysis(analysis, for: meal.id)
            guard sqlite3_changes(db) == 1,
                  sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK else { return false }
            committed = true
            return true
        } ?? false
    }

    /// Update only the grouping; retain the meal identity, timestamp and nutrition analysis.
    static func updateMealType(id: UUID, type: MealType) -> Bool {
        defer { ReminderService.mealsChanged() }
        return database.withDatabase { db in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "UPDATE meals SET meal_type = ? WHERE id = ?;", -1, &statement, nil) == SQLITE_OK else { return false }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: type.rawValue)
            bindText(statement, index: 2, value: id.uuidString)
            return sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(db) == 1
        } ?? false
    }

    static func saveMeal(
        _ meal: Meal
    ) {
        defer { ReminderService.mealsChanged() }

        let sql =
            """
            INSERT OR REPLACE INTO meals (

                id,
                meal_type,
                source,
                food_description,
                created_at

            )
            VALUES (?, ?, ?, ?, ?);
            """

        database.withDatabase { database in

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

                print(
                    "❌ Failed to prepare meal INSERT."
                )

                return
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindText(
                statement,
                index: 1,
                value:
                    meal.id.uuidString
            )

            bindText(
                statement,
                index: 2,
                value:
                    meal.type.rawValue
            )

            bindText(
                statement,
                index: 3,
                value:
                    meal.source.rawValue
            )

            bindText(
                statement,
                index: 4,
                value:
                    meal.foodDescription
            )

            bindDate(
                statement,
                index: 5,
                date:
                    meal.createdAt
            )

            let result =
                sqlite3_step(
                    statement
                )

            if result != SQLITE_DONE {

                print(
                    "❌ Failed to save meal:",
                    result
                )
            }
        }
    }

    // MARK: - Load Meals

    static func loadMeals() -> [Meal] {

        let sql =
            """
            SELECT
                id,
                meal_type,
                source,
                food_description,
                created_at
            FROM meals
            ORDER BY created_at ASC;
            """

        return database.withDatabase {
            database -> [Meal] in

            var meals:
                [Meal] = []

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

                print(
                    "❌ Failed to prepare meal query."
                )

                return []
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            while sqlite3_step(
                statement
            ) == SQLITE_ROW {

                guard
                    let idCString =
                        sqlite3_column_text(
                            statement,
                            0
                        ),
                    let mealTypeCString =
                        sqlite3_column_text(
                            statement,
                            1
                        ),
                    let sourceCString =
                        sqlite3_column_text(
                            statement,
                            2
                        ),
                    let descriptionCString =
                        sqlite3_column_text(
                            statement,
                            3
                        )
                else {

                    print(
                        "⚠️ Skipping invalid meal row."
                    )

                    continue
                }

                let idString =
                    String(
                        cString:
                            idCString
                    )

                let mealTypeRawValue =
                    String(
                        cString:
                            mealTypeCString
                    )

                let sourceRawValue =
                    String(
                        cString:
                            sourceCString
                    )

                let foodDescription =
                    String(
                        cString:
                            descriptionCString
                    )

                guard
                    let id =
                        UUID(
                            uuidString:
                                idString
                        ),
                    let mealType =
                        MealType(
                            rawValue:
                                mealTypeRawValue
                        ),
                    let source =
                        MealSource(
                            rawValue:
                                sourceRawValue
                        )
                else {

                    print(
                        "⚠️ Failed to reconstruct meal."
                    )

                    continue
                }

                let createdAt =
                    Date(
                        timeIntervalSince1970:
                            sqlite3_column_double(
                                statement,
                                4
                            )
                    )

                meals.append(
                    Meal(
                        id:
                            id,
                        type:
                            mealType,
                        source:
                            source,
                        foodDescription:
                            foodDescription,
                        createdAt:
                            createdAt
                    )
                )
            }

            return meals

        } ?? []
    }

    // MARK: - Load Meals For Date

    static func loadMeals(
        for date: Date
    ) -> [Meal] {

        let sql =
            """
            SELECT
                id,
                meal_type,
                source,
                food_description,
                created_at
            FROM meals
            WHERE created_at >= ?
              AND created_at < ?
            ORDER BY created_at ASC;
            """

        let calendar =
            Calendar.current

        let startOfDay =
            calendar.startOfDay(
                for:
                    date
            )

        guard
            let endOfDay =
                calendar.date(
                    byAdding:
                        .day,
                    value:
                        1,
                    to:
                        startOfDay
                )
        else {

            return []
        }

        return database.withDatabase {
            database -> [Meal] in

            var meals:
                [Meal] = []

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

                print(
                    "❌ Failed to prepare daily meal query."
                )

                return []
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindDate(
                statement,
                index: 1,
                date:
                    startOfDay
            )

            bindDate(
                statement,
                index: 2,
                date:
                    endOfDay
            )

            while sqlite3_step(
                statement
            ) == SQLITE_ROW {

                guard
                    let idCString =
                        sqlite3_column_text(
                            statement,
                            0
                        ),
                    let mealTypeCString =
                        sqlite3_column_text(
                            statement,
                            1
                        ),
                    let sourceCString =
                        sqlite3_column_text(
                            statement,
                            2
                        ),
                    let descriptionCString =
                        sqlite3_column_text(
                            statement,
                            3
                        )
                else {

                    print(
                        "⚠️ Skipping invalid daily meal row."
                    )

                    continue
                }

                let idString =
                    String(
                        cString:
                            idCString
                    )

                let mealTypeRawValue =
                    String(
                        cString:
                            mealTypeCString
                    )

                let sourceRawValue =
                    String(
                        cString:
                            sourceCString
                    )

                let foodDescription =
                    String(
                        cString:
                            descriptionCString
                    )

                guard
                    let id =
                        UUID(
                            uuidString:
                                idString
                        ),
                    let mealType =
                        MealType(
                            rawValue:
                                mealTypeRawValue
                        ),
                    let source =
                        MealSource(
                            rawValue:
                                sourceRawValue
                        )
                else {

                    print(
                        "⚠️ Failed to reconstruct daily meal."
                    )

                    continue
                }

                let createdAt =
                    Date(
                        timeIntervalSince1970:
                            sqlite3_column_double(
                                statement,
                                4
                            )
                    )

                meals.append(
                    Meal(
                        id:
                            id,
                        type:
                            mealType,
                        source:
                            source,
                        foodDescription:
                            foodDescription,
                        createdAt:
                            createdAt
                    )
                )
            }

            return meals

        } ?? []
    }

    // MARK: - Meal inputs for daily L2 totals

    static func loadMealIntake(from start: Date, to end: Date) -> [L1MealIntake]? {
        let sql = """
            SELECT m.id, a.calories, a.protein, a.carbohydrates, a.fat, a.fiber
            FROM meals m LEFT JOIN meal_analysis a ON a.meal_id = m.id
            WHERE m.created_at >= ? AND m.created_at < ?
            ORDER BY m.id;
            """
        return database.withDatabase { db -> [L1MealIntake]? in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(statement) }
            bindDate(statement, index: 1, date: start)
            bindDate(statement, index: 2, date: end)
            var meals: [L1MealIntake] = []
            var result = sqlite3_step(statement)
            while result == SQLITE_ROW {
                guard let id = sqlite3_column_text(statement, 0) else { return nil }
                meals.append(L1MealIntake(
                    id: String(cString: id), calories: sqlite3_column_double(statement, 1),
                    protein: sqlite3_column_double(statement, 2),
                    carbohydrates: sqlite3_column_double(statement, 3),
                    fat: sqlite3_column_double(statement, 4), fiber: sqlite3_column_double(statement, 5)
                ))
                result = sqlite3_step(statement)
            }
            return result == SQLITE_DONE ? meals : nil
        } ?? nil
    }

    // MARK: - Nutrition History

    static func loadNutritionHistory(
        from startDate: Date,
        to endDate: Date
    ) -> [NutritionHistoryPoint] {

        let sql =
            """
            SELECT
                DATE(m.created_at, 'unixepoch', 'localtime') AS meal_date,

                COUNT(DISTINCT m.id) AS meal_count,

                COALESCE(SUM(a.calories), 0) AS calories,
                COALESCE(SUM(a.protein), 0) AS protein,
                COALESCE(SUM(a.carbohydrates), 0) AS carbohydrates,
                COALESCE(SUM(a.fat), 0) AS fat,
                COALESCE(SUM(a.fiber), 0) AS fiber,

                COALESCE(
                    AVG(a.overall_score),
                    0
                ) AS meal_quality

            FROM meals m

            LEFT JOIN meal_analysis a
                ON a.meal_id = m.id

            WHERE m.created_at >= ?
              AND m.created_at < ?

            GROUP BY meal_date

            ORDER BY meal_date ASC;
            """

        return database.withDatabase {
            database -> [NutritionHistoryPoint] in

            var results:
                [NutritionHistoryPoint] = []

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

                print(
                    "❌ Failed to prepare nutrition history query."
                )

                return []
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindDate(
                statement,
                index: 1,
                date:
                    startDate
            )

            bindDate(
                statement,
                index: 2,
                date:
                    endDate
            )

            while sqlite3_step(
                statement
            ) == SQLITE_ROW {

                guard
                    let dateCString =
                        sqlite3_column_text(
                            statement,
                            0
                        )
                else {
                    continue
                }

                let dateString =
                    String(
                        cString:
                            dateCString
                    )

                let formatter =
                    DateFormatter()

                formatter.calendar =
                    Calendar.current

                formatter.locale =
                    Locale(identifier: "en_US_POSIX")

                formatter.dateFormat =
                    "yyyy-MM-dd"

                guard
                    let date =
                        formatter.date(
                            from:
                                dateString
                        )
                else {
                    continue
                }

                let mealCount =
                    Int(
                        sqlite3_column_int(
                            statement,
                            1
                        )
                    )

                let calories =
                    sqlite3_column_double(
                        statement,
                        2
                    )

                let protein =
                    sqlite3_column_double(
                        statement,
                        3
                    )

                let carbohydrates =
                    sqlite3_column_double(
                        statement,
                        4
                    )

                let fat =
                    sqlite3_column_double(
                        statement,
                        5
                    )

                let fiber =
                    sqlite3_column_double(
                        statement,
                        6
                    )

                let mealQuality =
                    sqlite3_column_double(
                        statement,
                        7
                    )

                let point =
                    NutritionHistoryPoint(

                        date:
                            date,

                        mealCount:
                            mealCount,

                        calories:
                            calories,

                        protein:
                            protein,

                        carbohydrates:
                            carbohydrates,

                        fat:
                            fat,

                        fiber:
                            fiber,

                        mealQuality:
                            mealQuality,

                        nutritionScore:
                            mealQuality,

                        weight:
                            nil,

                        weightChange:
                            nil
                    )

                results.append(
                    point
                )
            }

            return results

        } ?? []
    }
    
    // MARK: - Delete Meal

    static func deleteMeal(
        _ meal: Meal
    ) {
        defer { ReminderService.mealsChanged() }

        // First delete the related nutrition analysis.
        let analysisSQL =
            """
            DELETE FROM meal_analysis
            WHERE meal_id = ?;
            """

        database.withDatabase { database in

            var statement:
                OpaquePointer?

            guard sqlite3_prepare_v2(
                database,
                analysisSQL,
                -1,
                &statement,
                nil
            ) == SQLITE_OK
            else {

                print(
                    "❌ Failed to prepare meal analysis DELETE."
                )

                return
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindText(
                statement,
                index: 1,
                value:
                    meal.id.uuidString
            )

            let result =
                sqlite3_step(
                    statement
                )

            if result != SQLITE_DONE {

                print(
                    "❌ Failed to delete meal analysis:",
                    result
                )

                return
            }
        }

        // Then delete the meal itself.
        let mealSQL =
            """
            DELETE FROM meals
            WHERE id = ?;
            """

        database.withDatabase { database in

            var statement:
                OpaquePointer?

            guard sqlite3_prepare_v2(
                database,
                mealSQL,
                -1,
                &statement,
                nil
            ) == SQLITE_OK
            else {

                print(
                    "❌ Failed to prepare meal DELETE."
                )

                return
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindText(
                statement,
                index: 1,
                value:
                    meal.id.uuidString
            )

            let result =
                sqlite3_step(
                    statement
                )

            if result != SQLITE_DONE {

                print(
                    "❌ Failed to delete meal:",
                    result
                )

            } else {

                MealLogState.shared.didChange()
                print(
                    "🗑️ Meal deleted:",
                    meal.id.uuidString
                )
            }
        }
    }

    // MARK: - Delete All Meals

    static func deleteAllMeals() {
        defer { ReminderService.mealsChanged() }

        database.withDatabase { database in

            let analysisSQL =
                """
                DELETE FROM meal_analysis;
                """

            var analysisStatement:
                OpaquePointer?

            if sqlite3_prepare_v2(
                database,
                analysisSQL,
                -1,
                &analysisStatement,
                nil
            ) == SQLITE_OK {

                sqlite3_step(
                    analysisStatement
                )

                sqlite3_finalize(
                    analysisStatement
                )
            }

            let mealSQL =
                """
                DELETE FROM meals;
                """

            var mealStatement:
                OpaquePointer?

            if sqlite3_prepare_v2(
                database,
                mealSQL,
                -1,
                &mealStatement,
                nil
            ) == SQLITE_OK {

                sqlite3_step(
                    mealStatement
                )

                sqlite3_finalize(
                    mealStatement
                )
            }

            print("🗑️ All meal data cleared.")
        }
    }
    // MARK: - Meal Analysis

    static func saveMealAnalysis(
        _ analysis: MealAnalysis,
        for mealID: UUID
    ) {

        guard
            let nutrition =
                analysis.nutrition
        else {

            print(
                "⚠️ Meal analysis has no nutrition data. Nothing saved."
            )

            return
        }

        guard
            let detectedFoodsData =
                try? JSONEncoder().encode(
                    nutrition.detectedFoods
                ),
            let detectedFoodsJSON =
                String(
                    data:
                        detectedFoodsData,
                    encoding:
                        .utf8
                )
        else {

            print(
                "❌ Failed to encode detected foods JSON."
            )

            return
        }

        let componentNutritionJSON: String?

        if let componentNutrition =
            nutrition.componentNutrition,
           let componentNutritionData =
                try? JSONEncoder().encode(
                    componentNutrition
                ) {

            componentNutritionJSON =
                String(
                    data:
                        componentNutritionData,
                    encoding:
                        .utf8
                )

        } else {

            componentNutritionJSON =
                nil
        }

        let quality =
            analysis.quality

        let sql =
            """
            INSERT OR REPLACE INTO meal_analysis (

                meal_id,

                calories,
                protein,
                carbohydrates,
                fat,
                fiber,

                confidence,

                protein_score,
                fiber_score,
                overall_score,

                detected_foods_json,
                component_nutrition_json

            )
            VALUES (
                ?, ?, ?, ?, ?, ?,
                ?, ?, ?, ?, ?, ?
            );
            """

        database.withDatabase { database in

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

                print(
                    "❌ Failed to prepare meal analysis INSERT."
                )

                return
            }

            defer {

                sqlite3_finalize(
                    statement
                )
            }

            bindText(
                statement,
                index: 1,
                value:
                    mealID.uuidString
            )

            let nutrients = [nutrition.calories, nutrition.protein, nutrition.carbohydrates, nutrition.fat, nutrition.fiber]
            for (offset, value) in nutrients.enumerated() {
                if let value {
                    bindDouble(statement, index: Int32(offset + 2), value: value)
                } else {
                    sqlite3_bind_null(statement, Int32(offset + 2))
                }
            }

            bindText(
                statement,
                index: 7,
                value:
                    nutrition.confidence.rawValue
            )

            bindInt(
                statement,
                index: 8,
                value:
                    quality?.proteinScore
                    ?? 0
            )

            bindInt(
                statement,
                index: 9,
                value:
                    quality?.fiberScore
                    ?? 0
            )

            bindInt(
                statement,
                index: 10,
                value:
                    quality?.overallScore
                    ?? 0
            )

            bindText(
                statement,
                index: 11,
                value:
                    detectedFoodsJSON
            )

            if let componentNutritionJSON {

                bindText(
                    statement,
                    index: 12,
                    value:
                        componentNutritionJSON
                )

            } else {

                sqlite3_bind_null(
                    statement,
                    12
                )
            }

            let result =
                sqlite3_step(
                    statement
                )

            if result != SQLITE_DONE {

                print(
                    "❌ Failed to save meal analysis:",
                    result
                )

            } else {

                print(
                    "💾 Meal analysis saved to SQLite"
                )

                print(
                    "Meal ID:",
                    mealID.uuidString
                )
            }
        }
    }
    
    // MARK: - Load Meal Analysis

    static func loadMealAnalysis(
        for mealID: UUID
    ) -> MealAnalysis? {

        let sql =
            """
            SELECT

                calories,
                protein,
                carbohydrates,
                fat,
                fiber,

                confidence,

                protein_score,
                fiber_score,
                overall_score,

                detected_foods_json,
                component_nutrition_json

            FROM meal_analysis

            WHERE meal_id = ?

            LIMIT 1;
            """

        return database.withDatabase {
            database -> MealAnalysis? in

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

                print(
                    "❌ Failed to prepare meal analysis query."
                )

                return nil
            }

            defer {

                sqlite3_finalize(
                    statement
                )
            }

            bindText(
                statement,
                index: 1,
                value:
                    mealID.uuidString
            )

            guard sqlite3_step(
                statement
            ) == SQLITE_ROW
            else {

                return nil
            }

            func optionalNutrient(_ index: Int32) -> Double? {
                sqlite3_column_type(statement, index) == SQLITE_NULL ? nil : sqlite3_column_double(statement, index)
            }
            let calories = optionalNutrient(0)
            let protein = optionalNutrient(1)
            let carbohydrates = optionalNutrient(2)
            let fat = optionalNutrient(3)
            let fiber = optionalNutrient(4)

            guard
                let confidenceCString =
                    sqlite3_column_text(
                        statement,
                        5
                    ),
                let detectedFoodsCString =
                    sqlite3_column_text(
                        statement,
                        9
                    )
            else {

                print(
                    "❌ Invalid meal analysis data."
                )

                return nil
            }

            let confidenceRawValue =
                String(
                    cString:
                        confidenceCString
                )

            let detectedFoodsJSON =
                String(
                    cString:
                        detectedFoodsCString
                )

            let componentNutritionJSON: String?

            if sqlite3_column_type(
                statement,
                10
            ) == SQLITE_NULL {

                componentNutritionJSON =
                    nil

            } else if let componentCString =
                        sqlite3_column_text(
                            statement,
                            10
                        ) {

                componentNutritionJSON =
                    String(
                        cString:
                            componentCString
                    )

            } else {

                componentNutritionJSON =
                    nil
            }

            guard
                let confidence =
                    NutritionConfidence(
                        rawValue:
                            confidenceRawValue
                    )
            else {

                print(
                    "❌ Invalid nutrition confidence."
                )

                return nil
            }

            guard
                let detectedFoodsData =
                    detectedFoodsJSON.data(
                        using:
                            .utf8
                    ),
                let detectedFoods =
                    try? JSONDecoder().decode(
                        [DetectedFood].self,
                        from:
                            detectedFoodsData
                    )
            else {

                print(
                    "❌ Failed to decode detected foods JSON."
                )

                return nil
            }

            let proteinScoreValue =
                Int(
                    sqlite3_column_int(
                        statement,
                        6
                    )
                )

            let fiberScoreValue =
                Int(
                    sqlite3_column_int(
                        statement,
                        7
                    )
                )

            let overallScoreValue =
                Int(
                    sqlite3_column_int(
                        statement,
                        8
                    )
                )

            let componentNutrition:
                [MealFoodNutritionBreakdown]?

            if let componentNutritionJSON,
               let componentNutritionData =
                    componentNutritionJSON.data(
                        using:
                            .utf8
                    ) {

                componentNutrition =
                    try? JSONDecoder().decode(
                        [MealFoodNutritionBreakdown].self,
                        from:
                            componentNutritionData
                    )

            } else {

                componentNutrition =
                    nil
            }


            let nutrition =
                MealNutritionAnalysis(

                    detectedFoods:
                        detectedFoods,

                    componentNutrition:
                        componentNutrition,

                    calories:
                        calories,

                    protein:
                        protein,

                    carbohydrates:
                        carbohydrates,

                    fat:
                        fat,

                    fiber:
                        fiber,

                    confidence:
                        confidence
                )

            let quality =
                MealQualityResult(

                    overallScore:
                        overallScoreValue == 0
                        ? nil
                        : overallScoreValue,

                    proteinScore:
                        proteinScoreValue == 0
                        ? nil
                        : proteinScoreValue,

                    fiberScore:
                        fiberScoreValue == 0
                        ? nil
                        : fiberScoreValue,

                    carbQualityScore:
                        nil,

                    healthyFatScore:
                        nil,

                    vegetableScore:
                        nil,

                    portionScore:
                        nil
                )

            return MealAnalysis(

                status:
                    .analyzed,

                nutrition:
                    nutrition,

                detectedFoods:
                    detectedFoods,

                quality:
                    quality,

                insights:
                    []
            )

        } ?? nil
    }

    // MARK: - User Profile History

    @discardableResult
    static func saveProfileHistory(
        _ history: UserProfileHistory
    ) -> Bool {

        let sql =
            """
            INSERT OR REPLACE INTO user_profile_history (

                id,
                valid_from,
                valid_to,
                name,
                birth_date,
                gender,
                height,
                start_weight,
                target_weight,
                activity_level,
                eating_style,
                calorie_goal,
                water_goal,
                step_goal,
                sleep_goal,
                coach_personality,
                opportunity_coaching_enabled,
                allow_habit_learning,
                monthly_weight_loss_goal

            )
            VALUES (
                ?, ?, ?, ?, ?, ?, ?, ?, ?,
                ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
            );
            """

        return database.withDatabase { database -> Bool in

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

                print(
                    "❌ Failed to prepare profile history INSERT."
                )

                return false
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindText(
                statement,
                index: 1,
                value:
                    history.id.uuidString
            )

            bindDate(
                statement,
                index: 2,
                date:
                    history.validFrom
            )

            if let validTo =
                history.validTo {

                bindDate(
                    statement,
                    index: 3,
                    date:
                        validTo
                )

            } else {

                sqlite3_bind_null(
                    statement,
                    3
                )
            }

            let profile =
                history.profile

            bindText(
                statement,
                index: 4,
                value:
                    profile.name
            )

            bindDate(
                statement,
                index: 5,
                date:
                    profile.birthDate
            )

            bindText(
                statement,
                index: 6,
                value:
                    profile.gender.rawValue
            )

            bindDouble(
                statement,
                index: 7,
                value:
                    profile.height
            )

            bindDouble(
                statement,
                index: 8,
                value:
                    profile.startWeight
            )

            bindDouble(
                statement,
                index: 9,
                value:
                    profile.targetWeight
            )

            bindText(
                statement,
                index: 10,
                value:
                    profile.activityLevel.rawValue
            )

            bindText(
                statement,
                index: 11,
                value:
                    profile.eatingStyle.rawValue
            )

            bindInt(
                statement,
                index: 12,
                value:
                    profile.calorieGoal
            )

            bindInt(
                statement,
                index: 13,
                value:
                    profile.waterGoal
            )

            bindInt(
                statement,
                index: 14,
                value:
                    profile.stepGoal
            )

            bindDouble(
                statement,
                index: 15,
                value:
                    profile.sleepGoal
            )

            bindText(
                statement,
                index: 16,
                value:
                    profile.coaching
                        .coachPersonality
                        .rawValue
            )

            bindBool(
                statement,
                index: 17,
                value:
                    profile.coaching
                        .opportunityCoachingEnabled
            )

            bindBool(
                statement,
                index: 18,
                value:
                    profile.coaching
                        .allowHabitLearning
            )

            bindDouble(statement, index: 19, value: profile.monthlyWeightLossGoal)

            let result =
                sqlite3_step(
                    statement
                )

            if result != SQLITE_DONE {

                print(
                    "❌ Failed to save profile history:",
                    result
                )

            } else {

                print(
                    "💾 Profile history saved:",
                    history.id.uuidString
                )
            }
            return result == SQLITE_DONE
        } ?? false
    }
    /// A retried or concurrent setup cannot overwrite a previously saved profile.
    static func createInitialProfile(_ profile: UserProfile) throws -> UserProfileHistory {
        guard let history = try database.withDatabase({ db -> UserProfileHistory in
            guard sqlite3_exec(db, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK else {
                throw CocoaError(.fileWriteUnknown)
            }
            var committed = false
            defer { if !committed { sqlite3_exec(db, "ROLLBACK;", nil, nil, nil) } }
            let history: UserProfileHistory
            if let existing = loadCurrentProfileHistory() {
                history = existing
            } else {
                history = UserProfileHistory(id: UUID(), validFrom: Date(), validTo: nil, profile: profile)
                guard saveProfileHistory(history) else { throw CocoaError(.fileWriteUnknown) }
            }
            guard sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK else {
                throw CocoaError(.fileWriteUnknown)
            }
            committed = true
            return history
        }) else { throw CocoaError(.fileWriteUnknown) }
        return history
    }

    // MARK: - Load Current Profile History

    static func loadCurrentProfileHistory()
        -> UserProfileHistory? {

        let sql =
            """
            SELECT
                id,
                valid_from,
                valid_to,
                name,
                birth_date,
                gender,
                height,
                start_weight,
                target_weight,
                activity_level,
                eating_style,
                calorie_goal,
                water_goal,
                step_goal,
                sleep_goal,
                coach_personality,
                opportunity_coaching_enabled,
                allow_habit_learning,
                monthly_weight_loss_goal

            FROM user_profile_history

            WHERE valid_to IS NULL

            ORDER BY valid_from DESC

            LIMIT 1;
            """

        return database.withDatabase {
            database -> UserProfileHistory? in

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

                print(
                    "❌ Failed to prepare current profile query."
                )

                return nil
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

                return nil
            }

            guard
                let idCString =
                    sqlite3_column_text(
                        statement,
                        0
                    ),

                let nameCString =
                    sqlite3_column_text(
                        statement,
                        3
                    ),

                let genderCString =
                    sqlite3_column_text(
                        statement,
                        5
                    ),

                let activityLevelCString =
                    sqlite3_column_text(
                        statement,
                        9
                    ),

                let eatingStyleCString =
                    sqlite3_column_text(
                        statement,
                        10
                    ),

                let coachPersonalityCString =
                    sqlite3_column_text(
                        statement,
                        15
                    )

            else {

                print(
                    "❌ Current profile contains invalid text data."
                )

                return nil
            }

            let idString =
                String(
                    cString:
                        idCString
                )

            let name =
                String(
                    cString:
                        nameCString
                )

            let genderRawValue =
                String(
                    cString:
                        genderCString
                )

            let activityLevelRawValue =
                String(
                    cString:
                        activityLevelCString
                )

            let eatingStyleRawValue =
                String(
                    cString:
                        eatingStyleCString
                )

            let coachPersonalityRawValue =
                String(
                    cString:
                        coachPersonalityCString
                )

            guard
                let id =
                    UUID(
                        uuidString:
                            idString
                    ),

                let gender =
                    Gender(
                        rawValue:
                            genderRawValue
                    ),

                let activityLevel =
                    ActivityLevel(
                        rawValue:
                            activityLevelRawValue
                    ),

                let eatingStyle =
                    EatingStyle(
                        rawValue:
                            eatingStyleRawValue
                    ),

                let coachPersonality =
                    CoachPersonality(
                        rawValue:
                            coachPersonalityRawValue
                    )

            else {

                print(
                    "❌ Failed to reconstruct current UserProfile."
                )

                return nil
            }

            let validFrom =
                Date(
                    timeIntervalSince1970:
                        sqlite3_column_double(
                            statement,
                            1
                        )
                )

            let validTo:
                Date?

            if sqlite3_column_type(
                statement,
                2
            ) == SQLITE_NULL {

                validTo = nil

            } else {

                validTo =
                    Date(
                        timeIntervalSince1970:
                            sqlite3_column_double(
                                statement,
                                2
                            )
                    )
            }

            let birthDate =
                Date(
                    timeIntervalSince1970:
                        sqlite3_column_double(
                            statement,
                            4
                        )
                )

            let height =
                sqlite3_column_double(
                    statement,
                    6
                )

            let startWeight =
                sqlite3_column_double(
                    statement,
                    7
                )

            let targetWeight =
                sqlite3_column_double(
                    statement,
                    8
                )

            let calorieGoal =
                Int(
                    sqlite3_column_int(
                        statement,
                        11
                    )
                )

            let waterGoal =
                Int(
                    sqlite3_column_int(
                        statement,
                        12
                    )
                )

            let stepGoal =
                Int(
                    sqlite3_column_int(
                        statement,
                        13
                    )
                )

            let sleepGoal =
                sqlite3_column_double(
                    statement,
                    14
                )

            let opportunityCoachingEnabled =
                sqlite3_column_int(
                    statement,
                    16
                ) != 0

            let allowHabitLearning =
                sqlite3_column_int(
                    statement,
                    17
                ) != 0

            var coaching =
                CoachingProfile()

            coaching.coachPersonality =
                coachPersonality

            coaching.opportunityCoachingEnabled =
                opportunityCoachingEnabled

            coaching.allowHabitLearning =
                allowHabitLearning

            var profile =
                UserProfile(

                    name:
                        name,

                    birthDate:
                        birthDate,

                    gender:
                        gender,

                    height:
                        height,

                    startWeight:
                        startWeight,

                    targetWeight:
                        targetWeight,

                    activityLevel:
                        activityLevel,

                    eatingStyle:
                        eatingStyle,

                    calorieGoal:
                        calorieGoal,

                    waterGoal:
                        waterGoal,

                    stepGoal:
                        stepGoal,

                    sleepGoal:
                        sleepGoal
                )

            profile.monthlyWeightLossGoal = sqlite3_column_double(statement, 18)
            profile.coaching =
                coaching

            return UserProfileHistory(

                id:
                    id,

                validFrom:
                    validFrom,

                validTo:
                    validTo,

                profile:
                    profile
            )

        } ?? nil
    }
    /// The source-selected expenditure saved by each normal daily refresh.
    static func loadEnergyExpenditureHistory(from start: Date, to end: Date) -> [(date: Date, active: Int, resting: Int)] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let sql = """
            SELECT s.date, m.active_calories_burned, m.resting_calories_burned
            FROM daily_health_snapshots s
            JOIN daily_health_metrics m ON m.snapshot_id = s.id
            WHERE s.date >= ? AND s.date <= ? ORDER BY s.date;
            """
        return database.withDatabase { db in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: formatter.string(from: start))
            bindText(statement, index: 2, value: formatter.string(from: end))
            var result: [(date: Date, active: Int, resting: Int)] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let text = sqlite3_column_text(statement, 0),
                      let date = formatter.date(from: String(cString: text)) else { continue }
                result.append((date, Int(sqlite3_column_int(statement, 1)), Int(sqlite3_column_int(statement, 2))))
            }
            return result
        } ?? []
    }

    // MARK: - Daily Snapshot

    static func saveDailySnapshot(
        _ snapshot: DailyHealthSnapshot
    ) {

        let snapshotSQL =
            """
            INSERT OR REPLACE INTO daily_health_snapshots (

                date,
                profile_version_id,
                health_score

            )
            VALUES (?, ?, ?);
            """

        database.withDatabase { database in

            var statement:
                OpaquePointer?

            guard sqlite3_prepare_v2(
                database,
                snapshotSQL,
                -1,
                &statement,
                nil
            ) == SQLITE_OK
            else {

                print(
                    "❌ Failed to prepare snapshot INSERT."
                )

                return
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindText(
                statement,
                index: 1,
                value:
                    calendarDateString(
                        snapshot.date
                    )
            )

            bindText(
                statement,
                index: 2,
                value:
                    snapshot
                        .profileVersionID
                        .uuidString
            )

            bindInt(
                statement,
                index: 3,
                value:
                    snapshot.healthScore
            )

            let result =
                sqlite3_step(
                    statement
                )

            if result != SQLITE_DONE {

                print(
                    "❌ Failed to save daily snapshot:",
                    result
                )

                return
            }
        }

        saveDailyMetrics(
            snapshot.metrics,
            for:
                snapshot.date
        )
    }

    // MARK: - Daily Metrics

    private static func saveDailyMetrics(
        _ metrics: DailyHealthMetrics,
        for date: Date
    ) {

        guard
            let snapshotID =
                snapshotID(
                    for:
                        date
                )
        else {

            print(
                "❌ Could not find snapshot ID for metrics."
            )

            return
        }

        let sql =
            """
            INSERT OR REPLACE INTO daily_health_metrics (

                snapshot_id,

                steps,
                water_intake,
                calorie_intake,
                active_calories_burned,
                resting_calories_burned,

                sleep_hours,
                deep_sleep,
                core_sleep,
                rem_sleep,
                awake_time,
                time_in_bed,

                deep_sleep_percentage,
                core_sleep_percentage,
                rem_sleep_percentage,
                sleep_efficiency,

                resting_heart_rate,
                night_average_heart_rate,

                hrv,
                has_hrv_data,

                spo2,
                has_spo2_data,

                respiratory_rate,
                has_respiratory_rate_data,

                weight

            )
            VALUES (
                ?, ?, ?, ?, ?, ?,
                ?, ?, ?, ?, ?, ?,
                ?, ?, ?, ?,
                ?, ?,
                ?, ?,
                ?, ?,
                ?, ?,
                ?
            );
            """

        database.withDatabase { database in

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

                print(
                    "❌ Failed to prepare metrics INSERT."
                )

                return
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindInt(
                statement,
                index: 1,
                value:
                    snapshotID
            )

            bindInt(
                statement,
                index: 2,
                value:
                    metrics.steps
            )

            bindInt(
                statement,
                index: 3,
                value:
                    metrics.waterIntake
            )

            bindInt(
                statement,
                index: 4,
                value:
                    metrics.calorieIntake
            )

            bindInt(
                statement,
                index: 5,
                value:
                    metrics.activeCaloriesBurned
            )

            bindInt(
                statement,
                index: 6,
                value:
                    metrics.restingCaloriesBurned
            )

            bindDouble(
                statement,
                index: 7,
                value:
                    metrics.sleepHours
            )

            bindDouble(
                statement,
                index: 8,
                value:
                    metrics.deepSleep
            )

            bindDouble(
                statement,
                index: 9,
                value:
                    metrics.coreSleep
            )

            bindDouble(
                statement,
                index: 10,
                value:
                    metrics.remSleep
            )

            bindDouble(
                statement,
                index: 11,
                value:
                    metrics.awakeTime
            )

            bindDouble(
                statement,
                index: 12,
                value:
                    metrics.timeInBed
            )

            bindDouble(
                statement,
                index: 13,
                value:
                    metrics.deepSleepPercentage
            )

            bindDouble(
                statement,
                index: 14,
                value:
                    metrics.coreSleepPercentage
            )

            bindDouble(
                statement,
                index: 15,
                value:
                    metrics.remSleepPercentage
            )

            bindDouble(
                statement,
                index: 16,
                value:
                    metrics.sleepEfficiency
            )

            bindInt(
                statement,
                index: 17,
                value:
                    metrics.restingHeartRate
            )

            bindDouble(
                statement,
                index: 18,
                value:
                    metrics.nightAverageHeartRate
            )

            bindDouble(
                statement,
                index: 19,
                value:
                    metrics.hrv
            )

            bindBool(
                statement,
                index: 20,
                value:
                    metrics.hasHRVData
            )

            bindDouble(
                statement,
                index: 21,
                value:
                    metrics.spo2
            )

            bindBool(
                statement,
                index: 22,
                value:
                    metrics.hasSpO2Data
            )

            bindDouble(
                statement,
                index: 23,
                value:
                    metrics.respiratoryRate
            )

            bindBool(
                statement,
                index: 24,
                value:
                    metrics.hasRespiratoryRateData
            )

            bindDouble(
                statement,
                index: 25,
                value:
                    metrics.weight
            )

            let result =
                sqlite3_step(
                    statement
                )

            if result != SQLITE_DONE {

                print(
                    "❌ Failed to save daily metrics:",
                    result
                )
            }
        }
    }

    // MARK: - Sleep / Night Metric History

    /// Loads only persisted, non-zero nightly values for charting. Missing nights
    /// remain absent instead of being converted to zero-valued chart points.
    static func loadSleepMetricHistory(
        metricKey: String,
        startDate: String,
        endDate: String
    ) -> [(date: Date, value: Double)] {
        let column: String
        let availabilityPredicate: String

        switch metricKey {
        case "totalSleep":
            column = "m.sleep_hours"
            availabilityPredicate = "m.sleep_hours > 0"
        case "deepSleep":
            column = "m.deep_sleep"
            availabilityPredicate = "m.deep_sleep > 0"
        case "coreSleep":
            column = "m.core_sleep"
            availabilityPredicate = "m.core_sleep > 0"
        case "remSleep":
            column = "m.rem_sleep"
            availabilityPredicate = "m.rem_sleep > 0"
        case "awake":
            column = "m.awake_time"
            availabilityPredicate = "m.awake_time > 0"
        case "heartRate":
            column = "m.night_average_heart_rate"
            availabilityPredicate = "m.night_average_heart_rate > 0"
        case "hrv":
            column = "m.hrv"
            availabilityPredicate = "m.has_hrv_data = 1 AND m.hrv > 0"
        case "spo2":
            column = "m.spo2"
            availabilityPredicate = "m.has_spo2_data = 1 AND m.spo2 > 0"
        case "respiratoryRate":
            column = "m.respiratory_rate"
            availabilityPredicate = "m.has_respiratory_rate_data = 1 AND m.respiratory_rate > 0"
        default:
            print("⚠️ Unsupported sleep history metric key:", metricKey)
            return []
        }

        let sql = """
            SELECT s.date, \(column)
            FROM daily_health_snapshots s
            JOIN daily_health_metrics m ON m.snapshot_id = s.id
            WHERE s.date BETWEEN ? AND ?
              AND \(availabilityPredicate)
            ORDER BY s.date ASC;
            """

        return database.withDatabase { database in
            var rows: [(date: Date, value: Double)] = []
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare sleep metric history query:", metricKey)
                return rows
            }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: startDate)
            bindText(statement, index: 2, value: endDate)

            let formatter = DateFormatter()
            formatter.calendar = Calendar.current
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = Calendar.current.timeZone
            formatter.dateFormat = "yyyy-MM-dd"

            while sqlite3_step(statement) == SQLITE_ROW {
                guard let dateTextPointer = sqlite3_column_text(statement, 0),
                      let date = formatter.date(from: String(cString: dateTextPointer)) else {
                    continue
                }
                let value = sqlite3_column_double(statement, 1)
                guard value.isFinite, value > 0 else { continue }
                rows.append((date: date, value: value))
            }
            return rows
        } ?? []
    }

    // MARK: - Raw Samples

    static func saveRawSamples(_ samples: [ActivityRawSample]) {
        guard !samples.isEmpty else { return }
        let saved = database.withDatabase { db in
            guard sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { return false }
            if writeRawSamples(samples, in: db),
               sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK { return true }
            sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            return false
        } ?? false
        if !saved { print("❌ Raw sample batch rolled back.") }
    }

    private static func writeRawSamples(_ samples: [ActivityRawSample], in db: OpaquePointer) -> Bool {
        guard !samples.isEmpty else { return true }
        guard sqlite3_exec(db, sleepTombstoneSchema, nil, nil, nil) == SQLITE_OK else { return false }
        let sql = """
            INSERT OR REPLACE INTO activity_raw_samples
            (id, metric_type, value, unit, start_date, end_date, source_name, source_bundle_identifier, metadata_json)
            SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9
            WHERE ?2 != 'HKCategoryTypeIdentifierSleepAnalysis'
               OR NOT EXISTS (SELECT 1 FROM apple_sleep_deleted_samples WHERE id = ?1);
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        for sample in samples {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            bindText(statement, index: 1, value: sample.id.uuidString)
            bindText(statement, index: 2, value: sample.metricType)
            if let value = sample.value { bindDouble(statement, index: 3, value: value) }
            bindDate(statement, index: 5, date: sample.startDate)
            bindDate(statement, index: 6, date: sample.endDate)
            for (index, value) in [(4, sample.unit), (7, sample.sourceName),
                                   (8, sample.sourceBundleIdentifier), (9, sample.metadataJSON)] {
                if let value { bindText(statement, index: Int32(index), value: value) }
            }
            guard sqlite3_step(statement) == SQLITE_DONE else { return false }
        }
        return true
    }

    // A historical import can finish after the incremental query. Remember
    // explicit deletions so that an older in-flight batch cannot revive them.
    private static let sleepTombstoneSchema = """
        CREATE TABLE IF NOT EXISTS apple_sleep_deleted_samples (id TEXT PRIMARY KEY NOT NULL);
        """
    private static let sleepCategory = "HKCategoryTypeIdentifierSleepAnalysis"

    static func loadSleepSyncState() -> L1SleepSyncState? {
        database.withDatabase { db in
            let schema = """
                CREATE TABLE IF NOT EXISTS apple_sleep_sync (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    anchor TEXT,
                    dirty_from REAL
                );
                INSERT OR IGNORE INTO apple_sleep_sync(id) VALUES (1);
                """
            guard sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK,
                  sqlite3_exec(db, sleepTombstoneSchema, nil, nil, nil) == SQLITE_OK else { return nil }
            return readSleepSyncState(in: db)
        } ?? nil
    }

    private static func readSleepSyncState(in db: OpaquePointer) -> L1SleepSyncState? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT anchor, dirty_from FROM apple_sleep_sync WHERE id = 1", -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        let anchor = sqlite3_column_text(statement, 0).map { String(cString: $0) }
        let dirtyFrom = sqlite3_column_type(statement, 1) == SQLITE_NULL
            ? nil : Date(timeIntervalSince1970: sqlite3_column_double(statement, 1))
        return L1SleepSyncState(anchor: anchor, dirtyFrom: dirtyFrom)
    }

    /// Commit the change feed, invalidation and checkpoint together.
    static func applySleepChanges(
        samples: [ActivityRawSample], deletedIDs: Set<UUID>,
        expectedAnchor: String?, nextAnchor: String
    ) -> Bool {
        database.withDatabase { db in
            guard sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { return false }
            var committed = false
            defer { if !committed { sqlite3_exec(db, "ROLLBACK", nil, nil, nil) } }
            guard let state = readSleepSyncState(in: db), state.anchor == expectedAnchor else { return false }

            let lookupSQL = """
                SELECT start_date, end_date, COALESCE(source_bundle_identifier, source_name, 'unknown')
                FROM activity_raw_samples WHERE id = ?1 AND metric_type = ?2;
                """
            let invalidateSQL = """
                DELETE FROM l2_metric_records
                WHERE source = ? AND calculation_version IN ('sleep-v2', 'night-metrics-v1')
                  AND period_start < ? AND period_end > ?;
                """
            var lookup: OpaquePointer?
            var invalidate: OpaquePointer?
            var delete: OpaquePointer?
            var tombstone: OpaquePointer?
            var checkpoint: OpaquePointer?
            defer {
                sqlite3_finalize(lookup)
                sqlite3_finalize(invalidate)
                sqlite3_finalize(delete)
                sqlite3_finalize(tombstone)
                sqlite3_finalize(checkpoint)
            }
            guard sqlite3_prepare_v2(db, lookupSQL, -1, &lookup, nil) == SQLITE_OK,
                  sqlite3_prepare_v2(db, invalidateSQL, -1, &invalidate, nil) == SQLITE_OK,
                  sqlite3_prepare_v2(db, "DELETE FROM activity_raw_samples WHERE id = ? AND metric_type = ?", -1, &delete, nil) == SQLITE_OK,
                  sqlite3_prepare_v2(db, "INSERT OR IGNORE INTO apple_sleep_deleted_samples(id) VALUES (?)", -1, &tombstone, nil) == SQLITE_OK,
                  sqlite3_prepare_v2(db, "UPDATE apple_sleep_sync SET anchor = ?, dirty_from = ? WHERE id = 1", -1, &checkpoint, nil) == SQLITE_OK else { return false }

            var dirtyFrom = state.dirtyFrom
            func invalidateSleep(start: Date, end: Date, source: String) -> Bool {
                // Sleep sessions join intervals across gaps up to four hours.
                // One more hour covers hourly vital buckets at the boundary.
                let lower = start.addingTimeInterval(-5 * 3600)
                let upper = end.addingTimeInterval(5 * 3600)
                dirtyFrom = min(dirtyFrom ?? lower, lower)
                sqlite3_reset(invalidate)
                bindText(invalidate, index: 1, value: "AppleHealth:\(source)")
                bindDate(invalidate, index: 2, date: upper)
                bindDate(invalidate, index: 3, date: lower)
                return sqlite3_step(invalidate) == SQLITE_DONE
            }
            func lookupSleep(_ id: UUID) -> Int32 {
                sqlite3_reset(lookup)
                bindText(lookup, index: 1, value: id.uuidString)
                bindText(lookup, index: 2, value: sleepCategory)
                return sqlite3_step(lookup)
            }

            for id in deletedIDs {
                sqlite3_reset(tombstone)
                bindText(tombstone, index: 1, value: id.uuidString)
                guard sqlite3_step(tombstone) == SQLITE_DONE else { return false }
                let result = lookupSleep(id)
                guard result == SQLITE_ROW || result == SQLITE_DONE else { return false }
                if result == SQLITE_ROW {
                    let start = Date(timeIntervalSince1970: sqlite3_column_double(lookup, 0))
                    let end = Date(timeIntervalSince1970: sqlite3_column_double(lookup, 1))
                    let source = String(cString: sqlite3_column_text(lookup, 2))
                    sqlite3_reset(lookup)
                    guard invalidateSleep(start: start, end: end, source: source) else { return false }
                }
                sqlite3_reset(delete)
                bindText(delete, index: 1, value: id.uuidString)
                bindText(delete, index: 2, value: sleepCategory)
                guard sqlite3_step(delete) == SQLITE_DONE else { return false }
            }

            var additions: [ActivityRawSample] = []
            for sample in samples where sample.metricType == sleepCategory && !deletedIDs.contains(sample.id) {
                let result = lookupSleep(sample.id)
                sqlite3_reset(lookup)
                guard result == SQLITE_ROW || result == SQLITE_DONE else { return false }
                // HealthKit samples are immutable. Edits arrive as a new UUID.
                guard result == SQLITE_DONE else { continue }
                let source = sample.sourceBundleIdentifier ?? sample.sourceName ?? "unknown"
                guard invalidateSleep(start: sample.startDate, end: sample.endDate, source: source) else { return false }
                additions.append(sample)
            }
            guard writeRawSamples(additions, in: db) else { return false }
            bindText(checkpoint, index: 1, value: nextAnchor)
            if let dirtyFrom { bindDate(checkpoint, index: 2, date: dirtyFrom) }
            guard sqlite3_step(checkpoint) == SQLITE_DONE,
                  sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else { return false }
            committed = true
            return true
        } ?? false
    }

    static func completeSleepRebuild(anchor: String) {
        database.withDatabase { db in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "UPDATE apple_sleep_sync SET dirty_from = NULL WHERE id = 1 AND anchor = ?", -1, &statement, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: anchor)
            if sqlite3_step(statement) != SQLITE_DONE {
                print("⚠️ Could not clear the pending Apple Health sleep rebuild.")
            }
        }
    }

    // MARK: - L1 Query Coverage / Negative Outcomes

    /// Records the result of a source query, including successful empty results.
    /// This table is additive and does not alter existing raw-data tables.
    static func saveL1QueryOutcome(
        id: String = UUID().uuidString,
        source: String,
        dataType: String,
        endpoint: String,
        rangeStart: String,
        rangeEnd: String,
        status: String,
        returnedCount: Int? = nil,
        errorDomain: String? = nil,
        errorCode: Int? = nil,
        errorMessage: String? = nil,
        fetchedAt: Date = Date(),
        persistenceStatus: String = "NOT_VERIFIED",
        persistedCount: Int? = nil
    ) {
        let createSQL = """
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
            CREATE INDEX IF NOT EXISTS idx_l1_query_outcomes_lookup
            ON l1_query_outcomes(source, data_type, fetched_at);
            """
        let insertSQL = """
            INSERT INTO l1_query_outcomes (
                id, source, data_type, endpoint, range_start, range_end,
                status, returned_count, error_domain, error_code,
                error_message, fetched_at, persistence_status, persisted_count
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """

        database.withDatabase { database in
            guard sqlite3_exec(database, createSQL, nil, nil, nil) == SQLITE_OK else {
                print("❌ Failed to create L1 query outcome table:", String(cString: sqlite3_errmsg(database)))
                return
            }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, insertSQL, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare L1 query outcome INSERT:", String(cString: sqlite3_errmsg(database)))
                return
            }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: id)
            bindText(statement, index: 2, value: source)
            bindText(statement, index: 3, value: dataType)
            bindText(statement, index: 4, value: endpoint)
            bindText(statement, index: 5, value: rangeStart)
            bindText(statement, index: 6, value: rangeEnd)
            bindText(statement, index: 7, value: status)
            if let returnedCount { sqlite3_bind_int64(statement, 8, sqlite3_int64(returnedCount)) } else { sqlite3_bind_null(statement, 8) }
            if let errorDomain { bindText(statement, index: 9, value: errorDomain) } else { sqlite3_bind_null(statement, 9) }
            if let errorCode { sqlite3_bind_int(statement, 10, Int32(errorCode)) } else { sqlite3_bind_null(statement, 10) }
            if let errorMessage { bindText(statement, index: 11, value: errorMessage) } else { sqlite3_bind_null(statement, 11) }
            bindDate(statement, index: 12, date: fetchedAt)
            bindText(statement, index: 13, value: persistenceStatus)
            if let persistedCount { sqlite3_bind_int64(statement, 14, sqlite3_int64(persistedCount)) } else { sqlite3_bind_null(statement, 14) }
            let insertResult = sqlite3_step(statement)
            guard insertResult == SQLITE_DONE else {
                print("❌ Failed to save L1 query outcome:", String(cString: sqlite3_errmsg(database)))
                return
            }

            print(
                "✅ L1 query outcome saved: source=\(source), type=\(dataType), " +
                "status=\(status), returned=\(returnedCount.map(String.init) ?? "unknown"), " +
                "rowID=\(sqlite3_last_insert_rowid(database))"
            )
        }
    }

    /// Updates persistence verification for one specific query outcome.
    /// Callers must pass the same UUID used when saving that outcome.
    static func markL1QueryPersistence(
        outcomeID: String,
        persistenceStatus: String,
        persistedCount: Int
    ) {
        let updateSQL = """
            UPDATE l1_query_outcomes
            SET persistence_status = ?, persisted_count = ?
            WHERE id = ?;
            """
        database.withDatabase { database in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, updateSQL, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare exact L1 query persistence update:", String(cString: sqlite3_errmsg(database)))
                return
            }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: persistenceStatus)
            sqlite3_bind_int64(statement, 2, sqlite3_int64(persistedCount))
            bindText(statement, index: 3, value: outcomeID)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                print("❌ Failed to update exact L1 query outcome:", String(cString: sqlite3_errmsg(database)))
                return
            }
            if sqlite3_changes(database) == 0 {
                print("⚠️ No L1 query outcome updated for id=\(outcomeID)")
            } else {
                print("✅ L1 query persistence updated by exact ID: id=\(outcomeID), status=\(persistenceStatus), persisted=\(persistedCount)")
            }
        }
    }

    static func markLatestL1QueryPersistence(
        source: String,
        dataType: String,
        persistenceStatus: String,
        persistedCount: Int
    ) {
        let createSQL = """
            CREATE TABLE IF NOT EXISTS l1_query_outcomes (
                id TEXT PRIMARY KEY NOT NULL, source TEXT NOT NULL, data_type TEXT NOT NULL,
                endpoint TEXT NOT NULL, range_start TEXT NOT NULL, range_end TEXT NOT NULL,
                status TEXT NOT NULL, returned_count INTEGER, error_domain TEXT,
                error_code INTEGER, error_message TEXT, fetched_at REAL NOT NULL,
                persistence_status TEXT NOT NULL DEFAULT 'NOT_VERIFIED', persisted_count INTEGER
            );
            CREATE INDEX IF NOT EXISTS idx_l1_query_outcomes_lookup
            ON l1_query_outcomes(source, data_type, fetched_at);
            """
        let updateSQL = """
            UPDATE l1_query_outcomes
            SET persistence_status = ?, persisted_count = ?
            WHERE id = (
                SELECT id FROM l1_query_outcomes
                WHERE source = ? AND data_type = ?
                ORDER BY fetched_at DESC LIMIT 1
            );
            """
        database.withDatabase { database in
            guard sqlite3_exec(database, createSQL, nil, nil, nil) == SQLITE_OK else { return }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, updateSQL, -1, &statement, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: persistenceStatus)
            sqlite3_bind_int64(statement, 2, sqlite3_int64(persistedCount))
            bindText(statement, index: 3, value: source)
            bindText(statement, index: 4, value: dataType)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                print("❌ Failed to update L1 query persistence status:", String(cString: sqlite3_errmsg(database)))
                return
            }
        }
    }

    static func loadL1QueryOutcomes(
        source: String? = nil,
        dataType: String? = nil,
        limit: Int = 500
    ) -> [[String: String]] {
        let createSQL = """
            CREATE TABLE IF NOT EXISTS l1_query_outcomes (
                id TEXT PRIMARY KEY NOT NULL, source TEXT NOT NULL, data_type TEXT NOT NULL,
                endpoint TEXT NOT NULL, range_start TEXT NOT NULL, range_end TEXT NOT NULL,
                status TEXT NOT NULL, returned_count INTEGER, error_domain TEXT,
                error_code INTEGER, error_message TEXT, fetched_at REAL NOT NULL,
                persistence_status TEXT NOT NULL DEFAULT 'NOT_VERIFIED', persisted_count INTEGER
            );
            CREATE INDEX IF NOT EXISTS idx_l1_query_outcomes_lookup
            ON l1_query_outcomes(source, data_type, fetched_at);
            """
        return database.withDatabase { database -> [[String: String]] in
            guard sqlite3_exec(database, createSQL, nil, nil, nil) == SQLITE_OK else { return [] }
            var sql = "SELECT source, data_type, endpoint, range_start, range_end, status, COALESCE(returned_count, -1), COALESCE(error_domain, ''), COALESCE(error_code, -1), COALESCE(error_message, ''), fetched_at, persistence_status, COALESCE(persisted_count, -1) FROM l1_query_outcomes"
            var clauses: [String] = []
            if source != nil { clauses.append("source = ?") }
            if dataType != nil { clauses.append("data_type = ?") }
            if !clauses.isEmpty { sql += " WHERE " + clauses.joined(separator: " AND ") }
            sql += " ORDER BY fetched_at DESC LIMIT ?;"
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(statement) }
            var index: Int32 = 1
            if let source { bindText(statement, index: index, value: source); index += 1 }
            if let dataType { bindText(statement, index: index, value: dataType); index += 1 }
            sqlite3_bind_int64(statement, index, sqlite3_int64(max(1, limit)))
            let keys = ["source", "data_type", "endpoint", "range_start", "range_end", "status", "returned_count", "error_domain", "error_code", "error_message", "fetched_at", "persistence_status", "persisted_count"]
            var rows: [[String: String]] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                var row: [String: String] = [:]
                for (column, key) in keys.enumerated() {
                    if let pointer = sqlite3_column_text(statement, Int32(column)) {
                        row[key] = String(cString: pointer)
                    }
                }
                rows.append(row)
            }
            return rows
        } ?? []
    }

    // MARK: - Garmin Raw Responses

    static func saveGarminRawResponse(
        dataType: String,
        endpoint: String,
        calendarDate: String,
        rawJSON: String,
        fetchedAt: Date = Date()
    ) {

        let sql = """
            INSERT INTO garmin_raw_responses (
                id,
                data_type,
                endpoint,
                calendar_date,
                fetched_at,
                raw_json
            )
            VALUES (?, ?, ?, ?, ?, ?);
            """

        
        database.withDatabase { database in

            // MARK: - Duplicate Response Check

            let duplicateSQL = """
                SELECT 1
                FROM garmin_raw_responses
                WHERE data_type = ?
                  AND endpoint = ?
                  AND calendar_date = ?
                  AND raw_json = ?
                LIMIT 1;
                """

            var duplicateStatement: OpaquePointer?

            if sqlite3_prepare_v2(
                database,
                duplicateSQL,
                -1,
                &duplicateStatement,
                nil
            ) == SQLITE_OK {

                defer {
                    sqlite3_finalize(duplicateStatement)
                }

                bindText(
                    duplicateStatement,
                    index: 1,
                    value: dataType
                )

                bindText(
                    duplicateStatement,
                    index: 2,
                    value: endpoint
                )

                bindText(
                    duplicateStatement,
                    index: 3,
                    value: calendarDate
                )

                bindText(
                    duplicateStatement,
                    index: 4,
                    value: rawJSON
                )

                let duplicateResult = sqlite3_step(
                    duplicateStatement
                )

                if duplicateResult == SQLITE_ROW {
                    print(
                        "⏭️ Duplicate Garmin raw response skipped:",
                        dataType,
                        calendarDate
                    )
                    return
                }
            }

            var statement: OpaquePointer?

            guard sqlite3_prepare_v2(
                database,
                sql,
                -1,
                &statement,
                nil
            ) == SQLITE_OK else {

                print(
                    "❌ Failed to prepare Garmin raw response INSERT."
                )
                return
            }

            defer {
                sqlite3_finalize(statement)
            }

            bindText(
                statement,
                index: 1,
                value: UUID().uuidString
            )

            bindText(
                statement,
                index: 2,
                value: dataType
            )

            bindText(
                statement,
                index: 3,
                value: endpoint
            )

            bindText(
                statement,
                index: 4,
                value: calendarDate
            )

            bindDate(
                statement,
                index: 5,
                date: fetchedAt
            )

            bindText(
                statement,
                index: 6,
                value: rawJSON
            )

            let result = sqlite3_step(statement)

            guard result == SQLITE_DONE else {
                print(
                    "❌ Failed to save Garmin raw response:",
                    dataType,
                    result
                )
                return
            }

            print(
                "💾 Garmin raw response saved:",
                dataType,
                calendarDate
            )
        }
    }

    /// Saves the exact HTTP response bytes into SQLite BLOB storage.
    /// `raw_json` remains populated for backward compatibility with existing readers.
    @discardableResult
    static func saveGarminRawResponseBytes(
        dataType: String,
        endpoint: String,
        calendarDate: String,
        rawBytes: Data,
        fetchedAt: Date = Date()
    ) -> Bool {
        database.withDatabase { db -> Bool in
            guard ensureGarminRawBytesColumn(db) else { return false }
            let legacyText = String(data: rawBytes, encoding: .utf8) ?? ""
            let duplicateSQL = """
                SELECT 1 FROM garmin_raw_responses
                WHERE data_type = ? AND endpoint = ? AND calendar_date = ? AND raw_bytes = ?
                LIMIT 1;
                """
            var duplicate: OpaquePointer?
            if sqlite3_prepare_v2(db, duplicateSQL, -1, &duplicate, nil) == SQLITE_OK {
                defer { sqlite3_finalize(duplicate) }
                bindText(duplicate, index: 1, value: dataType)
                bindText(duplicate, index: 2, value: endpoint)
                bindText(duplicate, index: 3, value: calendarDate)
                rawBytes.withUnsafeBytes { buffer in
                    _ = sqlite3_bind_blob(duplicate, 4, buffer.baseAddress, Int32(rawBytes.count), sqliteTransient)
                }
                if sqlite3_step(duplicate) == SQLITE_ROW { return true }
            }

            let sql = """
                INSERT INTO garmin_raw_responses
                    (id, data_type, endpoint, calendar_date, fetched_at, raw_json, raw_bytes)
                VALUES (?, ?, ?, ?, ?, ?, ?);
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ [GARMIN-BLOB] INSERT prepare failed: \(String(cString: sqlite3_errmsg(db)))")
                return false
            }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: UUID().uuidString)
            bindText(statement, index: 2, value: dataType)
            bindText(statement, index: 3, value: endpoint)
            bindText(statement, index: 4, value: calendarDate)
            bindDate(statement, index: 5, date: fetchedAt)
            bindText(statement, index: 6, value: legacyText)
            let bindResult: Int32 = rawBytes.withUnsafeBytes { buffer in
                sqlite3_bind_blob(statement, 7, buffer.baseAddress, Int32(rawBytes.count), sqliteTransient)
            }
            guard bindResult == SQLITE_OK, sqlite3_step(statement) == SQLITE_DONE else {
                print("❌ [GARMIN-BLOB] INSERT failed: \(String(cString: sqlite3_errmsg(db)))")
                return false
            }
            return true
        } ?? false
    }

    /// Reads the original HTTP bytes. Rows created before raw_bytes migration return nil bytes.
    static func loadGarminRawResponseBytes(
        dataType: String,
        startDate: String,
        endDate: String
    ) -> [(endpoint: String, calendarDate: String, fetchedAt: Date, rawBytes: Data?)] {
        database.withDatabase { db in
            guard ensureGarminRawBytesColumn(db) else {
                return [(endpoint: String, calendarDate: String, fetchedAt: Date, rawBytes: Data?)]()
            }
            let sql = """
                SELECT endpoint, calendar_date, fetched_at, raw_bytes
                FROM garmin_raw_responses
                WHERE data_type = ? AND calendar_date BETWEEN ? AND ?
                ORDER BY calendar_date ASC, fetched_at ASC;
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: dataType)
            bindText(statement, index: 2, value: startDate)
            bindText(statement, index: 3, value: endDate)
            var rows: [(endpoint: String, calendarDate: String, fetchedAt: Date, rawBytes: Data?)] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let endpointPtr = sqlite3_column_text(statement, 0),
                      let datePtr = sqlite3_column_text(statement, 1) else { continue }
                let bytes: Data?
                if sqlite3_column_type(statement, 3) == SQLITE_NULL {
                    bytes = nil
                } else {
                    let count = Int(sqlite3_column_bytes(statement, 3))
                    if count == 0 {
                        bytes = Data()
                    } else if let ptr = sqlite3_column_blob(statement, 3) {
                        bytes = Data(bytes: ptr, count: count)
                    } else {
                        bytes = nil
                    }
                }
                rows.append((String(cString: endpointPtr), String(cString: datePtr),
                             Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)), bytes))
            }
            return rows
        } ?? []
    }

    /// Idempotent schema migration; old raw_json records are intentionally not reconstructed as original bytes.
    private static func ensureGarminRawBytesColumn(_ db: OpaquePointer) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(garmin_raw_responses);", -1, &statement, nil) == SQLITE_OK else { return false }
        var found = false
        while sqlite3_step(statement) == SQLITE_ROW {
            if let name = sqlite3_column_text(statement, 1), String(cString: name) == "raw_bytes" {
                found = true
                break
            }
        }
        sqlite3_finalize(statement)
        guard !found else { return true }
        guard sqlite3_exec(db, "ALTER TABLE garmin_raw_responses ADD COLUMN raw_bytes BLOB;", nil, nil, nil) == SQLITE_OK else {
            print("❌ [GARMIN-BLOB] Could not add raw_bytes column: \(String(cString: sqlite3_errmsg(db)))")
            return false
        }
        print("✅ [GARMIN-BLOB] Added raw_bytes BLOB column; legacy rows remain unverified.")
        return true
    }

    // MARK: - Date-indexed Garmin Raw Records

    /// Stores one date-addressable JSON fragment derived from a Garmin response.
    /// The original response remains untouched in garmin_raw_responses.
    static func saveGarminDailyRawRecord(
        dataType: String,
        endpoint: String,
        calendarDate: String,
        sourceCalendarDate: String,
        rawJSON: String,
        fetchedAt: Date = Date()
    ) {
        let sql = """
            INSERT INTO garmin_daily_raw_records (
                id, data_type, endpoint, calendar_date,
                fetched_at, source_calendar_date, raw_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?);
            """

        database.withDatabase { database in
            let isSleepRevision = endpoint.contains("/wellness/dailySleepData/") &&
                (try? JSONSerialization.jsonObject(with: Data(rawJSON.utf8)) as? [String: Any])?["sleepTimeSeconds"] is NSNumber
            // A corrected night can revert to a previously observed value.
            // Compare complete sleep DTOs with the latest revision for that day.
            let duplicateSQL = isSleepRevision ? """
                SELECT 1 FROM (
                    SELECT raw_json FROM garmin_daily_raw_records
                    WHERE data_type = ? AND endpoint = ? AND calendar_date = ?
                      AND json_type(raw_json, '$.sleepTimeSeconds') IN ('integer', 'real')
                    ORDER BY fetched_at DESC, rowid DESC LIMIT 1
                ) WHERE raw_json = ?;
                """ : """
                SELECT 1 FROM garmin_daily_raw_records
                WHERE data_type = ? AND endpoint = ?
                  AND calendar_date = ? AND raw_json = ?
                LIMIT 1;
                """
            var duplicateStatement: OpaquePointer?
            if sqlite3_prepare_v2(database, duplicateSQL, -1, &duplicateStatement, nil) == SQLITE_OK {
                defer { sqlite3_finalize(duplicateStatement) }
                bindText(duplicateStatement, index: 1, value: dataType)
                bindText(duplicateStatement, index: 2, value: endpoint)
                bindText(duplicateStatement, index: 3, value: calendarDate)
                bindText(duplicateStatement, index: 4, value: rawJSON)
                if sqlite3_step(duplicateStatement) == SQLITE_ROW {
                    return
                }
            }

            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare Garmin daily raw record INSERT.")
                return
            }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: UUID().uuidString)
            bindText(statement, index: 2, value: dataType)
            bindText(statement, index: 3, value: endpoint)
            bindText(statement, index: 4, value: calendarDate)
            bindDate(statement, index: 5, date: fetchedAt)
            bindText(statement, index: 6, value: sourceCalendarDate)
            bindText(statement, index: 7, value: rawJSON)

            guard sqlite3_step(statement) == SQLITE_DONE else {
                print("❌ Failed to save Garmin daily raw record:", dataType, calendarDate)
                return
            }
            print("🗓️ Garmin daily raw record saved:", dataType, calendarDate)
        }
    }

    static func loadGarminDailyRawRecords(
        dataType: String,
        startDate: String,
        endDate: String
    ) -> [(dataType: String, endpoint: String, calendarDate: String,
           fetchedAt: Date, sourceCalendarDate: String, rawJSON: String)] {
        let sql = """
            SELECT data_type, endpoint, calendar_date, fetched_at,
                   source_calendar_date, raw_json
            FROM garmin_daily_raw_records
            WHERE data_type = ? AND calendar_date BETWEEN ? AND ?
            ORDER BY calendar_date ASC, fetched_at ASC;
            """

        return database.withDatabase { database in
            var records: [(dataType: String, endpoint: String, calendarDate: String,
                           fetchedAt: Date, sourceCalendarDate: String, rawJSON: String)] = []
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare Garmin daily raw record SELECT.")
                return records
            }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: dataType)
            bindText(statement, index: 2, value: startDate)
            bindText(statement, index: 3, value: endDate)

            while sqlite3_step(statement) == SQLITE_ROW {
                let type = String(cString: sqlite3_column_text(statement, 0))
                let endpoint = String(cString: sqlite3_column_text(statement, 1))
                let date = String(cString: sqlite3_column_text(statement, 2))
                let fetchedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))
                let sourceDate = String(cString: sqlite3_column_text(statement, 4))
                let json = String(cString: sqlite3_column_text(statement, 5))
                records.append((type, endpoint, date, fetchedAt, sourceDate, json))
            }
            return records
        } ?? []
    }

    // MARK: - Load persisted Garmin sleep records across account-specific data types

    static func loadGarminSleepDailyRawRecords(
        startDate: String,
        endDate: String
    ) -> [(dataType: String, endpoint: String, calendarDate: String,
           fetchedAt: Date, sourceCalendarDate: String, rawJSON: String)] {
        let sql = """
            SELECT data_type, endpoint, calendar_date, fetched_at,
                   source_calendar_date, raw_json
            FROM garmin_daily_raw_records
            WHERE endpoint LIKE '%/wellness/dailySleepData/%'
              AND calendar_date BETWEEN ? AND ?
            ORDER BY calendar_date ASC, fetched_at ASC;
            """

        return database.withDatabase { db in
            var records: [(dataType: String, endpoint: String, calendarDate: String,
                           fetchedAt: Date, sourceCalendarDate: String, rawJSON: String)] = []
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare Garmin sleep daily-record SELECT.")
                return records
            }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: startDate)
            bindText(statement, index: 2, value: endDate)

            while sqlite3_step(statement) == SQLITE_ROW {
                guard let typePtr = sqlite3_column_text(statement, 0),
                      let endpointPtr = sqlite3_column_text(statement, 1),
                      let datePtr = sqlite3_column_text(statement, 2),
                      let sourceDatePtr = sqlite3_column_text(statement, 4),
                      let jsonPtr = sqlite3_column_text(statement, 5) else { continue }
                records.append((
                    String(cString: typePtr), String(cString: endpointPtr),
                    String(cString: datePtr),
                    Date(timeIntervalSince1970: sqlite3_column_double(statement, 3)),
                    String(cString: sourceDatePtr), String(cString: jsonPtr)
                ))
            }
            return records
        } ?? []
    }

    static func loadGarminSleepRawResponses(
        startDate: String,
        endDate: String
    ) -> [(dataType: String, endpoint: String, calendarDate: String,
           fetchedAt: Date, rawJSON: String)] {
        let sql = """
            SELECT data_type, endpoint, calendar_date, fetched_at, raw_json
            FROM garmin_raw_responses
            WHERE endpoint LIKE '%/wellness/dailySleepData/%'
              AND calendar_date BETWEEN ? AND ?
            ORDER BY calendar_date ASC, fetched_at ASC;
            """

        return database.withDatabase { db in
            var records: [(dataType: String, endpoint: String, calendarDate: String,
                           fetchedAt: Date, rawJSON: String)] = []
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare Garmin sleep raw-response SELECT.")
                return records
            }
            defer { sqlite3_finalize(statement) }
            bindText(statement, index: 1, value: startDate)
            bindText(statement, index: 2, value: endDate)

            while sqlite3_step(statement) == SQLITE_ROW {
                guard let typePtr = sqlite3_column_text(statement, 0),
                      let endpointPtr = sqlite3_column_text(statement, 1),
                      let datePtr = sqlite3_column_text(statement, 2),
                      let jsonPtr = sqlite3_column_text(statement, 4) else { continue }
                records.append((
                    String(cString: typePtr), String(cString: endpointPtr),
                    String(cString: datePtr),
                    Date(timeIntervalSince1970: sqlite3_column_double(statement, 3)),
                    String(cString: jsonPtr)
                ))
            }
            return records
        } ?? []
    }

    // MARK: - Load Garmin Raw Responses

    static func loadGarminRawResponses(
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

        let sql = """
            SELECT
                data_type,
                endpoint,
                calendar_date,
                fetched_at,
                raw_json
            FROM garmin_raw_responses
            WHERE data_type = ?
              AND calendar_date BETWEEN ? AND ?
            ORDER BY calendar_date ASC, fetched_at ASC;
            """

        return database.withDatabase { database in

            var responses: [(
                dataType: String,
                endpoint: String,
                calendarDate: String,
                fetchedAt: Date,
                rawJSON: String
            )] = []

            var statement: OpaquePointer?

            guard sqlite3_prepare_v2(
                database,
                sql,
                -1,
                &statement,
                nil
            ) == SQLITE_OK else {
                print("❌ Failed to prepare Garmin raw response SELECT.")
                return responses
            }

            defer {
                sqlite3_finalize(statement)
            }

            bindText(
                statement,
                index: 1,
                value: dataType
            )

            bindText(
                statement,
                index: 2,
                value: startDate
            )

            bindText(
                statement,
                index: 3,
                value: endDate
            )

            while sqlite3_step(statement) == SQLITE_ROW {

                guard
                    let dataTypePointer = sqlite3_column_text(statement, 0),
                    let endpointPointer = sqlite3_column_text(statement, 1),
                    let calendarDatePointer = sqlite3_column_text(statement, 2),
                    let rawJSONPointer = sqlite3_column_text(statement, 4)
                else {
                    print("⚠️ Skipping invalid Garmin raw response row.")
                    continue
                }

                responses.append((
                    dataType: String(cString: dataTypePointer),
                    endpoint: String(cString: endpointPointer),
                    calendarDate: String(cString: calendarDatePointer),
                    fetchedAt: Date(
                        timeIntervalSince1970:
                            sqlite3_column_double(statement, 3)
                    ),
                    rawJSON: String(cString: rawJSONPointer)
                ))
            }

            print(
                "📥 Garmin raw responses loaded:",
                dataType,
                startDate,
                endDate,
                responses.count
            )

            return responses
        } ?? []
    }

    static func testGarminRawResponseDeduplication() {
        let dataType = "deduplication_test"
        let endpoint = "/test/deduplication"
        let calendarDate = "2099-01-01"

        let initialJSON = #"{"value":50}"#
        let changedJSON = #"{"value":51}"#

        print("")
        print("🧪 Garmin raw response deduplication test started")

        // 1. İlk yanıt kaydedilmeli.
        saveGarminRawResponse(
            dataType: dataType,
            endpoint: endpoint,
            calendarDate: calendarDate,
            rawJSON: initialJSON
        )

        // 2. Aynı yanıt tekrar kaydedilmemeli.
        saveGarminRawResponse(
            dataType: dataType,
            endpoint: endpoint,
            calendarDate: calendarDate,
            rawJSON: initialJSON
        )

        // 3. Değişen yanıt yeni tarihçe kaydı oluşturmalı.
        saveGarminRawResponse(
            dataType: dataType,
            endpoint: endpoint,
            calendarDate: calendarDate,
            rawJSON: changedJSON
        )

        let responses = loadGarminRawResponses(
            dataType: dataType,
            startDate: calendarDate,
            endDate: calendarDate
        )

        let payloads = responses.map(\.rawJSON)
        let passed =
            payloads.count == 2 &&
            payloads.contains(initialJSON) &&
            payloads.contains(changedJSON)

        print("🧪 Test records found:", responses.count)
        print(
            passed
                ? "✅ GARMIN RAW RESPONSE DEDUPLICATION TEST PASSED"
                : "❌ GARMIN RAW RESPONSE DEDUPLICATION TEST FAILED"
        )
        print("")
    }

   
    // MARK: - Garmin Body Battery Raw Samples

    static func saveGarminBodyBatteryRawSamples(
        _ samples: [GarminBodyBatteryRawSample]
    ) {
        guard !samples.isEmpty else {
            print("⚠️ No Garmin Body Battery samples to save.")
            return
        }

        database.withDatabase { database in

            // Bu batch içindeki günleri belirle.
            let calendarDates = Set(
                samples.map(\.calendarDate)
            )

            // Önce aynı günlere ait eski kayıtları temizle.
            let deleteSQL = """
                DELETE FROM garmin_body_battery_raw_samples
                WHERE calendar_date = ?;
                """

            var deleteStatement: OpaquePointer?

            guard sqlite3_prepare_v2(
                database,
                deleteSQL,
                -1,
                &deleteStatement,
                nil
            ) == SQLITE_OK else {
                print("❌ Failed to prepare Body Battery DELETE.")
                return
            }

            defer {
                sqlite3_finalize(deleteStatement)
            }

            for calendarDate in calendarDates {
                sqlite3_reset(deleteStatement)
                sqlite3_clear_bindings(deleteStatement)

                bindText(
                    deleteStatement,
                    index: 1,
                    value: calendarDate
                )

                guard sqlite3_step(deleteStatement) == SQLITE_DONE else {
                    print(
                        "❌ Failed to clear Body Battery date:",
                        calendarDate
                    )
                    return
                }
            }

            // Güncel raw örnekleri yeniden yaz.
            let insertSQL = """
                INSERT INTO garmin_body_battery_raw_samples (
                    id,
                    timestamp,
                    body_battery_level,
                    event_type,
                    version,
                    calendar_date
                )
                VALUES (?, ?, ?, ?, ?, ?);
                """

            var insertStatement: OpaquePointer?

            guard sqlite3_prepare_v2(
                database,
                insertSQL,
                -1,
                &insertStatement,
                nil
            ) == SQLITE_OK else {
                print("❌ Failed to prepare Body Battery INSERT.")
                return
            }

            defer {
                sqlite3_finalize(insertStatement)
            }

            for sample in samples {
                sqlite3_reset(insertStatement)
                sqlite3_clear_bindings(insertStatement)

                bindText(
                    insertStatement,
                    index: 1,
                    value: sample.id.uuidString
                )

                bindDate(
                    insertStatement,
                    index: 2,
                    date: sample.timestamp
                )

                bindInt(
                    insertStatement,
                    index: 3,
                    value: sample.bodyBatteryLevel
                )

                bindText(
                    insertStatement,
                    index: 4,
                    value: sample.eventType
                )

                bindInt(
                    insertStatement,
                    index: 5,
                    value: sample.version
                )

                bindText(
                    insertStatement,
                    index: 6,
                    value: sample.calendarDate
                )

                guard sqlite3_step(insertStatement) == SQLITE_DONE else {
                    print(
                        "❌ Failed to insert Body Battery sample:",
                        sample.timestamp
                    )
                    return
                }
            }

            print(
                "🔋 Garmin Body Battery raw samples saved:",
                samples.count
            )
            print(
                "📅 Replaced calendar dates:",
                calendarDates.sorted()
            )
        }
    }

    
    // MARK: - Load Garmin Body Battery Raw Samples

   static func loadGarminBodyBatteryRawSamples(
       calendarDate: String
   ) -> [GarminBodyBatteryRawSample] {

       let sql = """
           SELECT
               id,
               timestamp,
               body_battery_level,
               event_type,
               version,
               calendar_date
           FROM garmin_body_battery_raw_samples
           WHERE calendar_date = ?
           ORDER BY timestamp ASC;
           """

       return database.withDatabase { database -> [GarminBodyBatteryRawSample] in

           var samples: [GarminBodyBatteryRawSample] = []
           var statement: OpaquePointer?

           guard sqlite3_prepare_v2(
               database,
               sql,
               -1,
               &statement,
               nil
           ) == SQLITE_OK else {
               print("❌ Failed to prepare Body Battery SELECT.")
               return []
           }

           defer {
               sqlite3_finalize(statement)
           }

           bindText(
               statement,
               index: 1,
               value: calendarDate
           )

           while sqlite3_step(statement) == SQLITE_ROW {

               guard
                   let idPointer = sqlite3_column_text(statement, 0),
                   let eventPointer = sqlite3_column_text(statement, 3),
                   let datePointer = sqlite3_column_text(statement, 5),
                   let id = UUID(
                       uuidString: String(cString: idPointer)
                   )
               else {
                   print("⚠️ Skipping invalid Body Battery database row.")
                   continue
               }

               let sample = GarminBodyBatteryRawSample(
                   id: id,
                   timestamp: Date(
                       timeIntervalSince1970:
                           sqlite3_column_double(statement, 1)
                   ),
                   bodyBatteryLevel: Int(
                       sqlite3_column_int(statement, 2)
                   ),
                   eventType: String(cString: eventPointer),
                   version: Int(
                       sqlite3_column_int(statement, 4)
                   ),
                   calendarDate: String(cString: datePointer)
               )

               samples.append(sample)
           }

           print(
               "📥 Garmin Body Battery raw samples loaded from SQLite:",
               samples.count
           )

           return samples
       } ?? []
   }

    
    /// Reads persisted Apple Health L1 samples for a measurement-time range.
    /// Existing rows are returned unchanged; this method never contacts HealthKit.
    static func loadRawSamples(from startDate: Date, to endDate: Date) -> [ActivityRawSample] {
        let sql = """
            SELECT id, metric_type, value, unit, start_date, end_date,
                   source_name, source_bundle_identifier, metadata_json
            FROM activity_raw_samples
            WHERE start_date < ? AND end_date >= ?
            ORDER BY start_date ASC, end_date ASC;
            """

        return database.withDatabase { db in
            var rows: [ActivityRawSample] = []
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare raw sample SELECT.")
                return rows
            }
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_double(statement, 1, endDate.timeIntervalSince1970)
            sqlite3_bind_double(statement, 2, startDate.timeIntervalSince1970)

            while sqlite3_step(statement) == SQLITE_ROW {
                guard let idPointer = sqlite3_column_text(statement, 0),
                      let id = UUID(uuidString: String(cString: idPointer)),
                      let metricPointer = sqlite3_column_text(statement, 1) else { continue }

                func optionalText(_ index: Int32) -> String? {
                    guard sqlite3_column_type(statement, index) != SQLITE_NULL,
                          let pointer = sqlite3_column_text(statement, index) else { return nil }
                    return String(cString: pointer)
                }

                let value: Double? = sqlite3_column_type(statement, 2) == SQLITE_NULL
                    ? nil : sqlite3_column_double(statement, 2)

                rows.append(ActivityRawSample(
                    id: id,
                    metricType: String(cString: metricPointer),
                    value: value,
                    unit: optionalText(3),
                    startDate: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4)),
                    endDate: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
                    sourceName: optionalText(6),
                    sourceBundleIdentifier: optionalText(7),
                    metadataJSON: optionalText(8)
                ))
            }
            return rows
        } ?? []
    }

    /// Reads persisted Apple Health L1 workouts overlapping the requested range.
    /// This method only reads SQLite and does not query HealthKit.
    static func loadActivityRawWorkouts(from startDate: Date, to endDate: Date) -> [ActivityRawWorkout] {
        let sql = """
            SELECT id, activity_type, start_date, end_date, duration,
                   total_energy_burned, total_distance, source_name,
                   source_bundle_identifier
            FROM activity_raw_workouts
            WHERE start_date < ? AND end_date >= ?
            ORDER BY start_date ASC, end_date ASC;
            """

        return database.withDatabase { db in
            var rows: [ActivityRawWorkout] = []
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare raw workout SELECT.")
                return rows
            }
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_double(statement, 1, endDate.timeIntervalSince1970)
            sqlite3_bind_double(statement, 2, startDate.timeIntervalSince1970)

            while sqlite3_step(statement) == SQLITE_ROW {
                guard let idPointer = sqlite3_column_text(statement, 0),
                      let id = UUID(uuidString: String(cString: idPointer)),
                      let typePointer = sqlite3_column_text(statement, 1) else { continue }

                func optionalText(_ index: Int32) -> String? {
                    guard sqlite3_column_type(statement, index) != SQLITE_NULL,
                          let pointer = sqlite3_column_text(statement, index) else { return nil }
                    return String(cString: pointer)
                }
                func optionalDouble(_ index: Int32) -> Double? {
                    guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
                    return sqlite3_column_double(statement, index)
                }

                rows.append(ActivityRawWorkout(
                    id: id,
                    activityType: String(cString: typePointer),
                    startDate: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                    endDate: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3)),
                    duration: sqlite3_column_double(statement, 4),
                    totalEnergyBurned: optionalDouble(5),
                    totalDistance: optionalDouble(6),
                    sourceName: optionalText(7),
                    sourceBundleIdentifier: optionalText(8)
                ))
            }
            return rows
        } ?? []
    }

    /// Reads persisted Apple Health L1 route points by their measurement timestamp.
    static func loadActivityRawRoutePoints(from startDate: Date, to endDate: Date) -> [ActivityRawRoutePoint] {
        let sql = """
            SELECT workout_id, timestamp, latitude, longitude, altitude, speed,
                   course, horizontal_accuracy, vertical_accuracy
            FROM activity_raw_route_points
            WHERE timestamp >= ? AND timestamp < ?
            ORDER BY timestamp ASC;
            """

        return database.withDatabase { db in
            var rows: [ActivityRawRoutePoint] = []
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare raw route point SELECT.")
                return rows
            }
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_double(statement, 1, startDate.timeIntervalSince1970)
            sqlite3_bind_double(statement, 2, endDate.timeIntervalSince1970)

            while sqlite3_step(statement) == SQLITE_ROW {
                guard let idPointer = sqlite3_column_text(statement, 0),
                      let workoutID = UUID(uuidString: String(cString: idPointer)) else { continue }

                func optionalDouble(_ index: Int32) -> Double? {
                    guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
                    return sqlite3_column_double(statement, index)
                }

                rows.append(ActivityRawRoutePoint(
                    workoutID: workoutID,
                    timestamp: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                    latitude: sqlite3_column_double(statement, 2),
                    longitude: sqlite3_column_double(statement, 3),
                    altitude: sqlite3_column_double(statement, 4),
                    speed: optionalDouble(5),
                    course: optionalDouble(6),
                    horizontalAccuracy: optionalDouble(7),
                    verticalAccuracy: optionalDouble(8)
                ))
            }
            return rows
        } ?? []
    }

    // MARK: - Raw Activity Workouts

    static func saveActivityRawWorkouts(
        _ workouts: [ActivityRawWorkout]
    ) {

        guard !workouts.isEmpty else {
            return
        }

        let sql =
            """
            INSERT OR REPLACE INTO activity_raw_workouts (

                id,
                activity_type,
                start_date,
                end_date,
                duration,
                total_energy_burned,
                total_distance,
                source_name,
                source_bundle_identifier

            )
            VALUES (
                ?, ?, ?, ?, ?, ?, ?, ?, ?
            );
            """

        database.withDatabase { database in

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

                print(
                    "❌ Failed to prepare raw Activity workout INSERT."
                )

                return
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            for workout in workouts {

                sqlite3_reset(
                    statement
                )

                sqlite3_clear_bindings(
                    statement
                )

                bindText(
                    statement,
                    index: 1,
                    value:
                        workout.id.uuidString
                )

                bindText(
                    statement,
                    index: 2,
                    value:
                        workout.activityType
                )

                bindDate(
                    statement,
                    index: 3,
                    date:
                        workout.startDate
                )

                bindDate(
                    statement,
                    index: 4,
                    date:
                        workout.endDate
                )

                bindDouble(
                    statement,
                    index: 5,
                    value:
                        workout.duration
                )

                if let energy =
                    workout.totalEnergyBurned {

                    bindDouble(
                        statement,
                        index: 6,
                        value:
                            energy
                    )

                } else {

                    sqlite3_bind_null(
                        statement,
                        6
                    )
                }

                if let distance =
                    workout.totalDistance {

                    bindDouble(
                        statement,
                        index: 7,
                        value:
                            distance
                    )

                } else {

                    sqlite3_bind_null(
                        statement,
                        7
                    )
                }

                if let sourceName =
                    workout.sourceName {

                    bindText(
                        statement,
                        index: 8,
                        value:
                            sourceName
                    )

                } else {

                    sqlite3_bind_null(
                        statement,
                        8
                    )
                }

                if let sourceBundleIdentifier =
                    workout.sourceBundleIdentifier {

                    bindText(
                        statement,
                        index: 9,
                        value:
                            sourceBundleIdentifier
                    )

                } else {

                    sqlite3_bind_null(
                        statement,
                        9
                    )
                }

                let result =
                    sqlite3_step(
                        statement
                    )

                if result != SQLITE_DONE {

                    print(
                        "❌ Failed to save raw Activity workout:",
                        workout.id.uuidString,
                        result
                    )
                }
            }

            print(
                "💾 Raw Activity workouts saved:",
                workouts.count
            )
        }
    }

    // MARK: - Raw Activity Route Points

    static func saveActivityRawRoutePoints(
        _ points: [ActivityRawRoutePoint]
    ) {

        guard !points.isEmpty else {
            return
        }

        let sql =
            """
            INSERT OR REPLACE INTO activity_raw_route_points (

                workout_id,
                timestamp,
                latitude,
                longitude,
                altitude,
                speed,
                course,
                horizontal_accuracy,
                vertical_accuracy

            )
            VALUES (
                ?, ?, ?, ?, ?, ?, ?, ?, ?
            );
            """

        database.withDatabase { database in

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

                print(
                    "❌ Failed to prepare raw Activity route point INSERT."
                )

                return
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            for point in points {

                sqlite3_reset(
                    statement
                )

                sqlite3_clear_bindings(
                    statement
                )

                bindText(
                    statement,
                    index: 1,
                    value:
                        point.workoutID.uuidString
                )

                bindDate(
                    statement,
                    index: 2,
                    date:
                        point.timestamp
                )

                bindDouble(
                    statement,
                    index: 3,
                    value:
                        point.latitude
                )

                bindDouble(
                    statement,
                    index: 4,
                    value:
                        point.longitude
                )

                bindDouble(
                    statement,
                    index: 5,
                    value:
                        point.altitude
                )

                if let speed =
                    point.speed {

                    bindDouble(
                        statement,
                        index: 6,
                        value:
                            speed
                    )

                } else {

                    sqlite3_bind_null(
                        statement,
                        6
                    )
                }

                if let course =
                    point.course {

                    bindDouble(
                        statement,
                        index: 7,
                        value:
                            course
                    )

                } else {

                    sqlite3_bind_null(
                        statement,
                        7
                    )
                }

                if let horizontalAccuracy =
                    point.horizontalAccuracy {

                    bindDouble(
                        statement,
                        index: 8,
                        value:
                            horizontalAccuracy
                    )

                } else {

                    sqlite3_bind_null(
                        statement,
                        8
                    )
                }

                if let verticalAccuracy =
                    point.verticalAccuracy {

                    bindDouble(
                        statement,
                        index: 9,
                        value:
                            verticalAccuracy
                    )

                } else {

                    sqlite3_bind_null(
                        statement,
                        9
                    )
                }

                let result =
                    sqlite3_step(
                        statement
                    )

                if result != SQLITE_DONE {

                    print(
                        "❌ Failed to save raw Activity route point:",
                        point.workoutID.uuidString,
                        result
                    )
                }
            }

            print(
                "💾 Raw Activity route points saved:",
                points.count
            )
        }
    }
    
    // MARK: - Activity

    static func saveActivity(
        _ activity: ActivityWorkout
    ) {

        let sql =
            """
            INSERT OR REPLACE INTO activities (

                id,
                activity_name,
                duration,
                distance_km,
                calories,
                start_date

            )
            VALUES (?, ?, ?, ?, ?, ?);
            """

        database.withDatabase { database in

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

                print(
                    "❌ Failed to prepare activity INSERT."
                )

                return
            }

            defer {
                sqlite3_finalize(
                    statement
                )
            }

            bindText(
                statement,
                index: 1,
                value:
                    activity.id.uuidString
            )

            bindText(
                statement,
                index: 2,
                value:
                    activity.activityName
            )

            bindDouble(
                statement,
                index: 3,
                value:
                    activity.duration
            )

            if let distance =
                activity.distanceKm {

                bindDouble(
                    statement,
                    index: 4,
                    value:
                        distance
                )

            } else {

                sqlite3_bind_null(
                    statement,
                    4
                )
            }

            bindInt(
                statement,
                index: 5,
                value:
                    activity.calories
            )

            bindDate(
                statement,
                index: 6,
                date:
                    activity.startDate
            )

            let result =
                sqlite3_step(
                    statement
                )

            if result != SQLITE_DONE {

                print(
                    "❌ Failed to save activity:",
                    result
                )
            }
        }
    }
    
    

    // MARK: - Meal Helpers

    private static func mealTypeRawValue(
        _ type: MealType
    ) -> String {

        switch type {

        case .breakfast:
            return "breakfast"

        case .lunch:
            return "lunch"

        case .dinner:
            return "dinner"

        case .snack:
            return "snack"
        }
    }

    private static func mealType(
        from rawValue: String
    ) -> MealType? {

        switch rawValue {

        case "breakfast":
            return .breakfast

        case "lunch":
            return .lunch

        case "dinner":
            return .dinner

        case "snack":
            return .snack

        default:
            return nil
        }
    }

    private static func mealSourceRawValue(
        _ source: MealSource
    ) -> String {

        switch source {

        case .photo:
            return "photo"

        case .manual:
            return "manual"

        case .voice:
            return "voice"

        case .barcode:
            return "barcode"
        }
    }

    private static func mealSource(
        from rawValue: String
    ) -> MealSource? {

        switch rawValue {

        case "photo":
            return .photo

        case "manual":
            return .manual

        case "voice":
            return .voice

        case "barcode":
            return .barcode

        default:
            return nil
        }
    }

    // MARK: - Snapshot ID

    private static func snapshotID(
        for date: Date
    ) -> Int64? {

        let sql =
            """
            SELECT id
            FROM daily_health_snapshots
            WHERE date = ?
            LIMIT 1;
            """

        let result =
            database.withDatabase {
                database -> Int64 in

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

                    return 0
                }

                defer {
                    sqlite3_finalize(
                        statement
                    )
                }

                bindText(
                    statement,
                    index: 1,
                    value:
                        calendarDateString(
                            date
                        )
                )

                guard sqlite3_step(
                    statement
                ) == SQLITE_ROW
                else {

                    return 0
                }

                return sqlite3_column_int64(
                    statement,
                    0
                )
            }

        guard
            let result,
            result > 0
        else {

            return nil
        }

        return result
    }

    
    // MARK: - Apple Health Collection & Persistence Coverage

    static func printAppleHealthCoverageReport(
        fetchedSamples: [ActivityRawSample]
    ) {
        let expectedMetrics: [String] = [
            "HKQuantityTypeIdentifierStepCount",
            "HKQuantityTypeIdentifierDistanceWalkingRunning",
            "HKQuantityTypeIdentifierActiveEnergyBurned",
            "HKQuantityTypeIdentifierBasalEnergyBurned",
            "HKQuantityTypeIdentifierHeartRate",
            "HKQuantityTypeIdentifierRestingHeartRate",
            "HKQuantityTypeIdentifierHeartRateVariabilitySDNN",
            "HKQuantityTypeIdentifierOxygenSaturation",
            "HKQuantityTypeIdentifierRespiratoryRate",
            "HKQuantityTypeIdentifierVO2Max",
            "HKQuantityTypeIdentifierWalkingSpeed",
            "HKQuantityTypeIdentifierWalkingStepLength",
            "HKQuantityTypeIdentifierWalkingAsymmetryPercentage",
            "HKQuantityTypeIdentifierWalkingDoubleSupportPercentage",
            "HKQuantityTypeIdentifierFlightsClimbed",
            "HKQuantityTypeIdentifierAppleExerciseTime",
            "HKQuantityTypeIdentifierAppleMoveTime",
            "HKQuantityTypeIdentifierAppleStandTime",
            "HKQuantityTypeIdentifierBodyMass",
            "HKQuantityTypeIdentifierSixMinuteWalkTestDistance",
            "HKQuantityTypeIdentifierRunningSpeed",
            "HKQuantityTypeIdentifierRunningStrideLength",
            "HKQuantityTypeIdentifierRunningPower",
            "HKQuantityTypeIdentifierRunningGroundContactTime",
            "HKQuantityTypeIdentifierRunningVerticalOscillation",
            "HKQuantityTypeIdentifierDistanceCycling",
            "HKQuantityTypeIdentifierCyclingCadence",
            "HKQuantityTypeIdentifierCyclingPower",
            "HKCategoryTypeIdentifierSleepAnalysis"
        ]

        let fetchedByMetric = Dictionary(
            grouping: fetchedSamples,
            by: \.metricType
        )

        let allMetrics = Set(expectedMetrics)
            .union(fetchedByMetric.keys)
            .sorted()

        // Verify the exact sample IDs from this HealthKit batch.
        let persistedByMetric: [String: Int] =
            database.withDatabase { db -> [String: Int] in

                let sql = """
                    SELECT 1
                    FROM activity_raw_samples
                    WHERE id = ?;
                    """

                var statement: OpaquePointer?

                guard sqlite3_prepare_v2(
                    db,
                    sql,
                    -1,
                    &statement,
                    nil
                ) == SQLITE_OK else {
                    print("❌ Coverage report: SQL prepare failed.")
                    return [:]
                }

                defer {
                    sqlite3_finalize(statement)
                }

                var counts: [String: Int] = [:]

                for sample in fetchedSamples {
                    sqlite3_reset(statement)
                    sqlite3_clear_bindings(statement)

                    bindText(
                        statement,
                        index: 1,
                        value: sample.id.uuidString
                    )

                    if sqlite3_step(statement) == SQLITE_ROW {
                        counts[sample.metricType, default: 0] += 1
                    }
                }

                return counts
            } ?? [:]

        print("")
        print("================================================")
        print("🍎 APPLE HEALTH COLLECTION & PERSISTENCE COVERAGE")
        print("================================================")
        print("Fetched sample total: \(fetchedSamples.count)")
        print("SQLite table total: \(rowCount(in: "activity_raw_samples"))")
        print("Daily snapshots: \(rowCount(in: "daily_health_snapshots"))")
        print("Daily metrics rows: \(rowCount(in: "daily_health_metrics"))")
        print("------------------------------------------------")

        var totalFetched = 0
        var totalPersisted = 0
        var totalMissing = 0

        for metric in allMetrics {
            let fetched = fetchedByMetric[metric]?.count ?? 0
            let persisted = persistedByMetric[metric] ?? 0
            let missing = max(0, fetched - persisted)

            totalFetched += fetched
            totalPersisted += persisted
            totalMissing += missing

            let status: String

            if fetched == 0 {
                status = "NO SAMPLES IN THIS BATCH"
            } else if missing == 0 {
                status = "OK"
            } else {
                status = "MISSING \(missing)"
            }

            print(
                "\(metric) | fetched: \(fetched) | " +
                "persisted: \(persisted) | " +
                "missing: \(missing) | \(status)"
            )
        }

        print("------------------------------------------------")
        print("TOTAL FETCHED: \(totalFetched)")
        print("TOTAL PERSISTED: \(totalPersisted)")
        print("TOTAL MISSING: \(totalMissing)")
        print(
            totalMissing == 0
                ? "✅ All fetched sample IDs were found in SQLite."
                : "❌ Some fetched samples are missing from SQLite."
        )
        print("================================================")
        print("")
    }

    
    // MARK: - Debug Database Status

    static func printDatabaseStatus() {

        
        
        let tables = [
            "user_profile_history",
            "daily_health_snapshots",
            "daily_health_metrics",
            "activities",
            "activity_raw_samples",
            "meals",
            "meal_analysis",
            "garmin_raw_responses",
            "l1_query_outcomes",
            "garmin_body_battery_raw_samples",
        ]

        print("")
        print("===================================")
        print("💾 SQLite DATABASE STATUS")
        print("===================================")

        for table in tables {

            let count =
                rowCount(
                    in:
                        table
                )

            print(
                "\(table): \(count)"
            )
        }

        print(
            "-----------------------------------"
        )

        printLatestSnapshot()

        print(
            "==================================="
        )

        print("")
    }

    // MARK: - Raw Sample Persistence Validation

    static func validateRawSamplePersistence(
        _ samples: [ActivityRawSample]
    ) {
        guard !samples.isEmpty else {
            print("⚠️ No raw samples to validate.")
            return
        }

        let sql = """
            SELECT COUNT(*)
            FROM activity_raw_samples
            WHERE id = ?;
            """

        database.withDatabase { database in
            var statement: OpaquePointer?

            guard sqlite3_prepare_v2(
                database,
                sql,
                -1,
                &statement,
                nil
            ) == SQLITE_OK else {
                print("❌ Failed to prepare raw sample validation.")
                return
            }

            defer {
                sqlite3_finalize(statement)
            }

            var found = 0
            var missingIDs: [String] = []

            for sample in samples {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)

                bindText(
                    statement,
                    index: 1,
                    value: sample.id.uuidString
                )

                if sqlite3_step(statement) == SQLITE_ROW,
                   sqlite3_column_int(statement, 0) > 0 {
                    found += 1
                } else {
                    missingIDs.append(sample.id.uuidString)
                }
            }

            print("")
            print("===================================")
            print("🔎 RAW SAMPLE PERSISTENCE VALIDATION")
            print("===================================")
            print("Samples returned by HealthKit: \(samples.count)")
            print("Samples found in SQLite: \(found)")
            print("Missing samples: \(missingIDs.count)")

            if !missingIDs.isEmpty {
                print("❌ Missing sample IDs (first 20):")
                for id in missingIDs.prefix(20) {
                    print("  - \(id)")
                }
            } else {
                print("✅ All returned sample IDs exist in SQLite.")
            }

            print("===================================")
            print("")
        }
    }
    
    // MARK: - Debug Meal Database

    static func printMealDatabaseStatus() {

        let sql =
            """
            SELECT
                m.created_at,
                m.meal_type,
                m.source,
                m.food_description,
                a.calories,
                a.protein,
                a.overall_score
            FROM meals m
            LEFT JOIN meal_analysis a
                ON a.meal_id = m.id
            ORDER BY m.created_at ASC;
            """

        print("")
        print("===================================")
        print("🍽️ MEAL DATABASE CONTENT")
        print("===================================")

        database.withDatabase { database in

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

                print("❌ Failed to prepare meal debug query.")
                return
            }

            defer {
                sqlite3_finalize(statement)
            }

            var count = 0

            while sqlite3_step(statement) == SQLITE_ROW {

                count += 1

                let timestamp =
                    sqlite3_column_double(
                        statement,
                        0
                    )

                let mealTypeCString =
                    sqlite3_column_text(
                        statement,
                        1
                    )

                let sourceCString =
                    sqlite3_column_text(
                        statement,
                        2
                    )

                let descriptionCString =
                    sqlite3_column_text(
                        statement,
                        3
                    )

                let calories =
                    sqlite3_column_double(
                        statement,
                        4
                    )

                let protein =
                    sqlite3_column_double(
                        statement,
                        5
                    )

                let overallScore =
                    sqlite3_column_int(
                        statement,
                        6
                    )

                let mealType =
                    mealTypeCString.map {
                        String(cString: $0)
                    } ?? "-"

                let source =
                    sourceCString.map {
                        String(cString: $0)
                    } ?? "-"

                let description =
                    descriptionCString.map {
                        String(cString: $0)
                    } ?? "-"

                let date =
                    Date(
                        timeIntervalSince1970:
                            timestamp
                    )

                let formatter =
                    DateFormatter()

                formatter.calendar =
                    Calendar.current

                formatter.locale =
                    Locale(identifier: "en_US")

                formatter.timeZone =
                    Calendar.current.timeZone

                formatter.dateFormat =
                    "yyyy-MM-dd HH:mm"

                let dateString =
                    formatter.string(
                        from: date
                    )

                print("-----------------------------------")
                print("Date:", dateString)
                print("Type:", mealType)
                print("Source:", source)
                print("Food:", description)
                print("Calories:", Int(calories))
                print("Protein:", Int(protein), "g")
                print("Score:", overallScore)
            }

            print("-----------------------------------")
            print("Total meal rows:", count)
        }

        print("===================================")
        print("")
    }
    
    // MARK: - Row Count

    private static func rowCount(
        in table: String
    ) -> Int {

        let allowedTables = [
            "user_profile_history",
            "daily_health_snapshots",
            "daily_health_metrics",
            "activities",
            "activity_raw_samples",
            "meals",
            "meal_analysis",
            "garmin_raw_responses",
            "l1_query_outcomes",
            "garmin_body_battery_raw_samples",
        ]

        guard
            allowedTables.contains(
                table
            )
        else {

            return 0
        }

        let sql =
            """
            SELECT COUNT(*)
            FROM \(table);
            """

        let result =
            database.withDatabase {
                database -> Int in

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
                    sqlite3_column_int64(
                        statement,
                        0
                    )
                )
            }

        return result ?? 0
    }

    // MARK: - Latest Snapshot

    private static func printLatestSnapshot() {

        let sql =
            """
            SELECT
                date,
                profile_version_id,
                health_score
            FROM daily_health_snapshots
            ORDER BY date DESC
            LIMIT 1;
            """

        database.withDatabase {
            database -> Void in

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

                print(
                    "Latest snapshot: unavailable"
                )

                return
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

                print(
                    "Latest snapshot: none"
                )

                return
            }

            let date =
                sqlite3_column_text(
                    statement,
                    0
                )

            let profileID =
                sqlite3_column_text(
                    statement,
                    1
                )

            let healthScore =
                sqlite3_column_int(
                    statement,
                    2
                )

            let dateString =
                date.map {
                    String(
                        cString:
                            $0
                    )
                } ?? "-"

            let profileIDString =
                profileID.map {
                    String(
                        cString:
                            $0
                    )
                } ?? "-"

            print(
                "Latest snapshot date:",
                dateString
            )

            print(
                "Latest profile version:",
                profileIDString
            )

            print(
                "Latest health score:",
                healthScore
            )
        }
    }

    // MARK: - Date Helpers

    private static func calendarDateString(
        _ date: Date
    ) -> String {

        let formatter =
            DateFormatter()

        formatter.calendar =
            Calendar.current

        formatter.locale =
            Locale(
                identifier:
                    "en_US_POSIX"
            )

        formatter.timeZone =
            Calendar.current.timeZone

        formatter.dateFormat =
            "yyyy-MM-dd"

        return formatter.string(
            from:
                date
        )
    }

    // MARK: - L2 Metric Records

    /// Persists normalized/calculated L2 values separately from raw L1 records.
    @discardableResult
    static func saveL2MetricRecords(
        _ records: [L2MetricRecord],
        replacingSleepDays scopes: [L2SleepReplacementScope] = []
    ) -> Bool {
        guard !records.isEmpty || !scopes.isEmpty else { return true }

        let sql = """
            INSERT OR REPLACE INTO l2_metric_records (
                id, metric_key, value, unit, period_start, period_end, source,
                calculated_at, input_record_ids_json, calculation_version, metadata_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """

        return database.withDatabase { db in
            guard sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION", nil, nil, nil) == SQLITE_OK else { return false }
            var committed = false
            defer {
                if !committed { sqlite3_exec(db, "ROLLBACK", nil, nil, nil) }
            }
            // Only explicitly authoritative source/day snapshots may remove old
            // sessions. A failed or unknown collection must never supply a scope.
            let scopeSQL = """
                DELETE FROM l2_metric_records
                WHERE source = ? AND calculation_version = 'sleep-v2'
                  AND metric_key LIKE 'sleep.%'
                  AND period_end > ? AND period_end <= ?;
                """
            var scopeStatement: OpaquePointer?
            guard sqlite3_prepare_v2(db, scopeSQL, -1, &scopeStatement, nil) == SQLITE_OK else { return false }
            defer { sqlite3_finalize(scopeStatement) }
            for scope in scopes {
                guard scope.dayStart < scope.dayEnd else { return false }
                sqlite3_reset(scopeStatement)
                sqlite3_clear_bindings(scopeStatement)
                bindText(scopeStatement, index: 1, value: scope.source)
                bindDate(scopeStatement, index: 2, date: scope.dayStart)
                bindDate(scopeStatement, index: 3, date: scope.dayEnd)
                guard sqlite3_step(scopeStatement) == SQLITE_DONE else { return false }
            }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare L2 metric INSERT.")
                return false
            }
            defer { sqlite3_finalize(statement) }

            let deleteSQL = """
                DELETE FROM l2_metric_records
                WHERE metric_key = ? AND source = ?
                  AND period_start = ? AND period_end = ?
                  AND calculation_version = ?;
                """
            var deleteStatement: OpaquePointer?
            guard sqlite3_prepare_v2(db, deleteSQL, -1, &deleteStatement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare L2 idempotency check.")
                return false
            }
            defer { sqlite3_finalize(deleteStatement) }

            for record in records {
                sqlite3_reset(deleteStatement)
                sqlite3_clear_bindings(deleteStatement)
                bindText(deleteStatement, index: 1, value: record.metricKey)
                bindText(deleteStatement, index: 2, value: record.source)
                bindDate(deleteStatement, index: 3, date: record.periodStart)
                bindDate(deleteStatement, index: 4, date: record.periodEnd)
                bindText(deleteStatement, index: 5, value: record.calculationVersion)
                if sqlite3_step(deleteStatement) != SQLITE_DONE {
                    print("❌ Failed to replace prior L2 metric record: \(record.metricKey)")
                    return false
                }

                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bindText(statement, index: 1, value: record.id.uuidString)
                bindText(statement, index: 2, value: record.metricKey)
                sqlite3_bind_double(statement, 3, record.value)
                if let unit = record.unit { bindText(statement, index: 4, value: unit) }
                else { sqlite3_bind_null(statement, 4) }
                bindDate(statement, index: 5, date: record.periodStart)
                bindDate(statement, index: 6, date: record.periodEnd)
                bindText(statement, index: 7, value: record.source)
                bindDate(statement, index: 8, date: record.calculatedAt)
                let traceData = (try? JSONSerialization.data(withJSONObject: record.inputRecordIDs)) ?? Data("[]".utf8)
                bindText(statement, index: 9, value: String(data: traceData, encoding: .utf8) ?? "[]")
                bindText(statement, index: 10, value: record.calculationVersion)
                if let metadata = record.metadataJSON { bindText(statement, index: 11, value: metadata) }
                else { sqlite3_bind_null(statement, 11) }

                if sqlite3_step(statement) != SQLITE_DONE {
                    print("❌ Failed to persist L2 metric record: \(record.metricKey)")
                    return false
                }
            }
            guard sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else { return false }
            committed = true
            return true
        } ?? false
    }

    static func loadVersionedRecords(from start: Date, to end: Date, source: String, version: String) -> [L2MetricRecord] {
        loadL2MetricRecords(from: start, to: end, sourceVersionFilter: (source, version))
    }

    /// Loads L2 results from SQLite without recomputing them.
    static func loadL2MetricRecords(
        from startDate: Date, to endDate: Date,
        sourceVersionFilter: (source: String, version: String)? = nil
    ) -> [L2MetricRecord] {
        let filter = sourceVersionFilter == nil ? "" : "AND source = ? AND calculation_version = ?"
        let sql = """
            SELECT id, metric_key, value, unit, period_start, period_end, source,
                   calculated_at, input_record_ids_json, calculation_version, metadata_json
            FROM l2_metric_records
            WHERE period_start < ? AND period_end > ? \(filter)
            ORDER BY period_start ASC, metric_key ASC;
            """

        return database.withDatabase { db in
            var rows: [L2MetricRecord] = []
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                print("❌ Failed to prepare L2 metric SELECT.")
                return rows
            }
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_double(statement, 1, endDate.timeIntervalSince1970)
            sqlite3_bind_double(statement, 2, startDate.timeIntervalSince1970)
            if let sourceVersionFilter {
                bindText(statement, index: 3, value: sourceVersionFilter.source)
                bindText(statement, index: 4, value: sourceVersionFilter.version)
            }

            func text(_ index: Int32) -> String? {
                guard sqlite3_column_type(statement, index) != SQLITE_NULL,
                      let pointer = sqlite3_column_text(statement, index) else { return nil }
                return String(cString: pointer)
            }
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let idText = text(0), let id = UUID(uuidString: idText),
                      let metricKey = text(1), let source = text(6),
                      let traceJSON = text(8), let traceData = traceJSON.data(using: .utf8),
                      let inputIDs = (try? JSONSerialization.jsonObject(with: traceData)) as? [String],
                      let calculationVersion = text(9) else { continue }

                rows.append(L2MetricRecord(
                    id: id,
                    metricKey: metricKey,
                    value: sqlite3_column_double(statement, 2),
                    unit: text(3),
                    periodStart: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4)),
                    periodEnd: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
                    source: source,
                    calculatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 7)),
                    inputRecordIDs: inputIDs,
                    calculationVersion: calculationVersion,
                    metadataJSON: text(10)
                ))
            }
            return rows
        } ?? []
    }

    // MARK: - SQLite Binding

    private static func bindDate(
        _ statement: OpaquePointer?,
        index: Int32,
        date: Date
    ) {

        sqlite3_bind_double(
            statement,
            index,
            date.timeIntervalSince1970
        )
    }

    private static func bindText(
        _ statement: OpaquePointer?,
        index: Int32,
        value: String
    ) {

        sqlite3_bind_text(
            statement,
            index,
            value,
            -1,
            sqliteTransient
        )
    }

    private static func bindInt(
        _ statement: OpaquePointer?,
        index: Int32,
        value: Int
    ) {

        sqlite3_bind_int(
            statement,
            index,
            Int32(value)
        )
    }

    private static func bindInt(
        _ statement: OpaquePointer?,
        index: Int32,
        value: Int64
    ) {

        sqlite3_bind_int64(
            statement,
            index,
            value
        )
    }

    private static func bindDouble(
        _ statement: OpaquePointer?,
        index: Int32,
        value: Double
    ) {

        sqlite3_bind_double(
            statement,
            index,
            value
        )
    }

    private static func bindBool(
        _ statement: OpaquePointer?,
        index: Int32,
        value: Bool
    ) {

        sqlite3_bind_int(
            statement,
            index,
            value ? 1 : 0
        )
    }
}
