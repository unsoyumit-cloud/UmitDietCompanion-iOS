#if DEBUG
import Foundation

/// Deliberately limited to today's foods and energy metrics. No account or preference export.
enum NutritionAuditExport {
    @MainActor static func writeToday() {
        do {
            let now = Date(), calendar = Calendar.current
            let start = calendar.startOfDay(for: now)
            let end = calendar.date(byAdding: .day, value: 1, to: start)!
            let encoder = JSONEncoder()
            func json<T: Encodable>(_ value: T) throws -> Any {
                try JSONSerialization.jsonObject(with: encoder.encode(value))
            }
            let meals: [[String: Any]] = try PersistenceService.loadMeals(for: now).map { meal in
                var item: [String: Any] = ["id": meal.id.uuidString, "type": meal.type.rawValue,
                    "description": meal.foodDescription, "date": meal.createdAt.timeIntervalSince1970]
                if let nutrition = PersistenceService.loadMealAnalysis(for: meal.id)?.nutrition {
                    item["nutrition"] = try json(nutrition)
                }
                return item
            }
            let records = L2Repository().load(from: start, to: end).filter {
                $0.metricKey.hasPrefix("energy.") || $0.metricKey.hasPrefix("nutrition.")
            }.map { ["key": $0.metricKey, "value": $0.value, "source": $0.source,
                     "calculatedAt": $0.calculatedAt.timeIntervalSince1970] as [String: Any] }
            let store = HealthStore.shared
            let total = L2IntakeEngine().nutrition(for: now)
            let output: [String: Any] = ["exportedAt": now.timeIntervalSince1970,
                "meals": meals, "mealCalories": total.calories,
                "active": store.activeEnergy, "resting": store.restingEnergy,
                "beverages": try json(LiquidsStore.shared.consumptions.filter { calendar.isDate($0.date, inSameDayAs: now) }),
                "energyRecords": records]
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Today-Nutrition-Audit.json")
            try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
            print("Nutrition audit export ready")
        } catch { print("Nutrition audit export failed: \(error)") }
    }
}
#endif
