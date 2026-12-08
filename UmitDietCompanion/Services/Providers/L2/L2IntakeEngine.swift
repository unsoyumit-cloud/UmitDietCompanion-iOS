import Foundation

struct L2NutritionTotals {
    let mealCount: Int
    let calories: Double
    let protein: Double
    let carbohydrates: Double
    let fat: Double
    let fiber: Double
}

struct L2LiquidTotals {
    let beverageCount: Int
    let nutrition: LiquidNutritionContribution
}

/// Materializes daily totals from the current local source snapshot. Refreshing
/// a day with no entries writes zero totals, including after the last deletion.
struct L2IntakeEngine {
    private let l1 = L1Repository()
    private let l2 = L2Repository()
    private static let version = "daily-intake-v1"

    func nutrition(for date: Date) -> L2NutritionTotals {
        let values = l2.materializeDailyValues(for: date, source: "LocalMeals", version: Self.version) { start, end in
            guard let meals = l1.loadMealIntake(from: start, to: end) else { return nil }
            let totals = meals.reduce(into: (calories: 0.0, protein: 0.0, carbohydrates: 0.0, fat: 0.0, fiber: 0.0)) { totals, meal in
                totals.calories += meal.calories
                totals.protein += meal.protein
                totals.carbohydrates += meal.carbohydrates
                totals.fat += meal.fat
                totals.fiber += meal.fiber
            }
            return ([
                ("nutrition.meals", Double(meals.count), "count"),
                ("nutrition.calories", totals.calories, "kcal"),
                ("nutrition.protein", totals.protein, "g"),
                ("nutrition.carbohydrates", totals.carbohydrates, "g"),
                ("nutrition.fat", totals.fat, "g"),
                ("nutrition.fiber", totals.fiber, "g")
            ], meals.map(\.id))
        }
        return L2NutritionTotals(
            mealCount: Int(values["nutrition.meals"] ?? 0),
            calories: values["nutrition.calories"] ?? 0,
            protein: values["nutrition.protein"] ?? 0,
            carbohydrates: values["nutrition.carbohydrates"] ?? 0,
            fat: values["nutrition.fat"] ?? 0,
            fiber: values["nutrition.fiber"] ?? 0
        )
    }

    func liquids(for date: Date, consumptions: [LiquidConsumption]) -> L2LiquidTotals {
        let values = l2.materializeDailyValues(for: date, source: "LocalBeverages", version: Self.version) { start, end in
            let drinks = consumptions.filter { $0.date >= start && $0.date < end }
            let total = drinks.reduce(into: LiquidNutritionContribution()) { total, drink in
                total.calories += drink.nutrition.calories
                total.protein += drink.nutrition.protein
                total.carbohydrates += drink.nutrition.carbohydrates
                total.fat += drink.nutrition.fat
                total.sugar += drink.nutrition.sugar
                total.caffeine += drink.nutrition.caffeine
                total.alcohol += drink.nutrition.alcohol
            }
            return ([
                ("liquids.beverages", Double(drinks.count), "count"),
                ("liquids.calories", total.calories, "kcal"),
                ("liquids.protein", total.protein, "g"),
                ("liquids.carbohydrates", total.carbohydrates, "g"),
                ("liquids.fat", total.fat, "g"),
                ("liquids.sugar", total.sugar, "g"),
                ("liquids.caffeine", total.caffeine, "mg"),
                ("liquids.alcohol", total.alcohol, "g")
            ], drinks.map { $0.id.uuidString })
        }
        return L2LiquidTotals(
            beverageCount: Int(values["liquids.beverages"] ?? 0),
            nutrition: LiquidNutritionContribution(
                calories: values["liquids.calories"] ?? 0,
                protein: values["liquids.protein"] ?? 0,
                carbohydrates: values["liquids.carbohydrates"] ?? 0,
                fat: values["liquids.fat"] ?? 0,
                sugar: values["liquids.sugar"] ?? 0,
                caffeine: values["liquids.caffeine"] ?? 0,
                alcohol: values["liquids.alcohol"] ?? 0
            )
        )
    }

    func todayWater() -> Double {
        let date = Date()
        let values = l2.materializeDailyValues(for: date, source: "LocalWater", version: Self.version) { start, _ in
            let liters = l1.loadWaterIntake(for: date)
            return ([("liquids.water", liters, "L")], ["water:\(start.timeIntervalSince1970)"])
        }
        return values["liquids.water"] ?? 0
    }
}
