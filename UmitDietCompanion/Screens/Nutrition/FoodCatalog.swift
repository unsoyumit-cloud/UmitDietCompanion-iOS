import Foundation
import SQLite3

enum FoodCategory: String, Codable, CaseIterable, Identifiable {
    case soup, main, salad, dessert, eggs, dairy, bread, sides, cereal, produce, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .soup: "Soup"
        case .main: "Main dish"
        case .salad: "Salad & mezze"
        case .dessert: "Dessert"
        case .eggs: "Eggs & hot dishes"
        case .dairy: "Cheese & dairy"
        case .bread: "Bread & pastries"
        case .sides: "Sides & spreads"
        case .cereal: "Cereals"
        case .produce: "Vegetables & fruit"
        case .other: "Other foods"
        }
    }
    var emoji: String {
        switch self {
        case .soup: "🥣"
        case .main: "🍽️"
        case .salad: "🥗"
        case .dessert: "🍮"
        case .eggs: "🍳"
        case .dairy: "🧀"
        case .bread: "🍞"
        case .sides: "🫒"
        case .cereal: "🥣"
        case .produce: "🥒"
        case .other: "🍴"
        }
    }
    static func defaults(for type: MealType) -> [FoodCategory] {
        switch type {
        case .breakfast: [.eggs, .dairy, .bread]
        case .lunch, .dinner: [.soup, .main, .salad, .dessert]
        case .snack: [.produce, .dairy, .other]
        }
    }
}

struct CatalogFood: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var category: FoodCategory
    var aliases: [String]
    var unit: String
    var gramsPerUnit: Double
    var defaultQuantity: Double
    var caloriesPer100g: Double
    var proteinPer100g: Double
    var carbohydratesPer100g: Double
    var fatPer100g: Double
    var fiberPer100g: Double?
    var sourceName: String
    var sourceURL: String?
    var method: String? = nil
    var referenceNotes: String? = nil

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        gramsPerUnit.isFinite && gramsPerUnit > 0 &&
        defaultQuantity.isFinite && defaultQuantity > 0 &&
        caloriesPer100g.isFinite && (0...1000).contains(caloriesPer100g) &&
        [proteinPer100g, carbohydratesPer100g, fatPer100g].allSatisfy { $0.isFinite && (0...100).contains($0) } &&
        (fiberPer100g.map { $0.isFinite && (0...100).contains($0) } ?? true)
    }

    static func searchKey(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "tr_TR"))
            .replacingOccurrences(of: "ı", with: "i")
            .lowercased()
    }

    func matches(_ query: String) -> Bool {
        let words = Self.searchKey(query).split(whereSeparator: \.isWhitespace)
        let haystack = Self.searchKey(([name] + aliases).joined(separator: " "))
        return words.allSatisfy { haystack.contains($0) }
    }
}

struct CatalogMealItem: Identifiable {
    let id = UUID()
    var category: FoodCategory
    var food: CatalogFood?
    var quantityText = "1"
    var useGrams = false

    var quantity: Double? {
        guard let value = Double(quantityText.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value > 0, value <= 100_000 else { return nil }
        return value
    }
    var grams: Double? {
        guard let food, let quantity else { return nil }
        let value = quantity * (useGrams ? 1 : food.gramsPerUnit)
        return value.isFinite && value <= 100_000 ? value : nil
    }
    var calories: Double? {
        guard let food, let grams else { return nil }
        let value = food.caloriesPer100g * grams / 100
        return value.isFinite ? value : nil
    }
    mutating func select(_ value: CatalogFood) {
        food = value
        category = value.category
        useGrams = value.unit == "g"
        quantityText = Self.format(value.defaultQuantity)
    }
    mutating func switchUnit(toGrams: Bool) {
        guard let food, let currentGrams = grams else { useGrams = toGrams; return }
        useGrams = toGrams
        quantityText = Self.format(toGrams ? currentGrams : currentGrams / food.gramsPerUnit)
    }
    static func format(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never).precision(.fractionLength(0...4)))
    }
}

enum FoodCatalogError: LocalizedError {
    case missingResource, invalidCatalog, invalidMeal, saveFailed, customSaveFailed
    var errorDescription: String? {
        switch self {
        case .missingResource: "The food library could not be loaded. Please reopen the app."
        case .invalidCatalog: "The food library contains invalid data."
        case .invalidMeal: "Choose at least one food and enter a valid amount for every selected food."
        case .saveFailed: "Your meal could not be saved. Please try again."
        case .customSaveFailed: "Your custom food could not be saved. Please try again."
        }
    }
}

@MainActor
protocol CustomFoodStoring {
    func load() throws -> [CatalogFood]
    func save(_ food: CatalogFood) throws
    func importLegacy(_ foods: [CatalogFood]) throws
}

@MainActor
struct SQLiteCustomFoodStorage: CustomFoodStoring {
    func load() throws -> [CatalogFood] { try PersistenceService.loadCustomFoods() }
    func save(_ food: CatalogFood) throws { try PersistenceService.saveCustomFoods([food]) }
    func importLegacy(_ foods: [CatalogFood]) throws { try PersistenceService.saveCustomFoods(foods, ignoringExisting: true) }
}

@MainActor
final class FoodCatalogStore {
    static let shared = FoodCatalogStore()
    private let defaults: UserDefaults
    private let customStorage: any CustomFoodStoring
    private let exportCustomFoods: Bool
    private let customKey = "zindivo.customFoods.v1"
    private(set) var foods: [CatalogFood] = []
    private(set) var loadError: String?

    init(defaults: UserDefaults = .standard, customStorage: (any CustomFoodStoring)? = nil, exportCustomFoods: Bool = true, libraryURL: URL? = nil) {
        self.defaults = defaults
        let storage = customStorage ?? SQLiteCustomFoodStorage()
        self.customStorage = storage
        self.exportCustomFoods = exportCustomFoods
        do {
            guard let url = libraryURL ?? Bundle.main.url(forResource: "ZindivoFoodLibrary", withExtension: "sqlite") ??
                Bundle.main.url(forResource: "ZindivoFoodLibrary", withExtension: "sqlite", subdirectory: "Resources/Nutrition")
            else { throw FoodCatalogError.missingResource }
            foods = try Self.loadDatabase(at: url)
        } catch { loadError = error.localizedDescription }
        var legacy: [CatalogFood] = []
        do {
            if let data = defaults.data(forKey: customKey) {
                legacy = try JSONDecoder().decode([CatalogFood].self, from: data)
                guard legacy.allSatisfy({ $0.isValid && $0.sourceName == "Custom food" }),
                      Set(legacy.map(\.id)).count == legacy.count else { throw FoodCatalogError.invalidCatalog }
                try storage.importLegacy(legacy)
            }
            let saved = try storage.load()
            mergeCustomFoods(saved)
            // Delete the old preference only after committed import AND successful readback.
            defaults.removeObject(forKey: customKey)
            exportFoods(saved)
        } catch {
            let saved = (try? storage.load()) ?? []
            let savedIDs = Set(saved.map(\.id))
            mergeCustomFoods(saved + legacy.filter { $0.isValid && $0.sourceName == "Custom food" && !savedIDs.contains($0.id) })
            loadError = "Your custom foods could not be loaded. Existing saved data has been kept."
        }
    }

    static func decode(_ data: Data) throws -> [CatalogFood] {
        let foods = try JSONDecoder().decode([CatalogFood].self, from: data)
        guard !foods.isEmpty, foods.allSatisfy(\.isValid), Set(foods.map(\.id)).count == foods.count else {
            throw FoodCatalogError.invalidCatalog
        }
        return foods
    }

    /// The bundled library is read-only and independent of the user's meal database.
    static func loadDatabase(at url: URL) throws -> [CatalogFood] {
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            if let database { sqlite3_close(database) }
            throw FoodCatalogError.invalidCatalog
        }
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT payload FROM foods ORDER BY name COLLATE NOCASE, id", -1, &statement, nil) == SQLITE_OK else {
            throw FoodCatalogError.invalidCatalog
        }
        defer { sqlite3_finalize(statement) }
        var payloads: [String] = []
        var result = sqlite3_step(statement)
        while result == SQLITE_ROW {
            guard let text = sqlite3_column_text(statement, 0) else { throw FoodCatalogError.invalidCatalog }
            payloads.append(String(cString: text))
            result = sqlite3_step(statement)
        }
        guard result == SQLITE_DONE, let data = ("[" + payloads.joined(separator: ",") + "]").data(using: .utf8) else {
            throw FoodCatalogError.invalidCatalog
        }
        return try decode(data)
    }

    func addCustom(_ food: CatalogFood) throws {
        guard food.isValid, food.sourceName == "Custom food", !foods.contains(where: { $0.id == food.id }) else {
            throw FoodCatalogError.invalidCatalog
        }
        var saved = food
        saved.method = "user_provided"
        saved.referenceNotes = "User-entered nutrition per 100 g. Not an independently measured reference."
        try customStorage.save(saved)
        mergeCustomFoods(foods.filter { $0.sourceName == "Custom food" } + [saved])
        exportFoods(foods.filter { $0.sourceName == "Custom food" })
    }

    private func mergeCustomFoods(_ customFoods: [CatalogFood]) {
        // A promoted reference must not create a duplicate of the user's own record.
        foods.removeAll { base in
            customFoods.contains { custom in base.id == custom.id || Self.sameReference(base, custom) }
        }
        var ids = Set(foods.map(\.id))
        foods.append(contentsOf: customFoods.filter { ids.insert($0.id).inserted })
    }

    static func sameReference(_ first: CatalogFood, _ second: CatalogFood) -> Bool {
        func equal(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.00006 }
        let fiberEqual: Bool
        switch (first.fiberPer100g, second.fiberPer100g) {
        case (nil, nil): fiberEqual = true
        case let (a?, b?): fiberEqual = equal(a, b)
        default: fiberEqual = false
        }
        return CatalogFood.searchKey(first.name) == CatalogFood.searchKey(second.name) &&
            first.category == second.category && first.unit == second.unit &&
            equal(first.gramsPerUnit, second.gramsPerUnit) && equal(first.defaultQuantity, second.defaultQuantity) &&
            equal(first.caloriesPer100g, second.caloriesPer100g) && equal(first.proteinPer100g, second.proteinPer100g) &&
            equal(first.carbohydratesPer100g, second.carbohydratesPer100g) && equal(first.fatPer100g, second.fatPer100g) && fiberEqual
    }

    private func exportFoods(_ customFoods: [CatalogFood]) {
        guard exportCustomFoods else { return }
        do {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("UmitDietCompanion", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // This file contains ONLY food records. Never preferences, account data or credentials.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(customFoods).write(to: directory.appendingPathComponent("CustomFoods-export.json"), options: .atomic)
        } catch {
            print("⚠️ Custom food export unavailable; the SQLite records remain saved.")
        }
    }
}

@MainActor
enum CatalogMealBuilder {
    static func nutrition(items: [CatalogMealItem]) throws -> MealNutritionAnalysis {
        let selected = items.filter { $0.food != nil }
        guard !selected.isEmpty, selected.allSatisfy({ $0.food?.isValid == true && $0.grams != nil && $0.calories != nil }) else {
            throw FoodCatalogError.invalidMeal
        }
        let parts = selected.map { item -> MealFoodNutritionBreakdown in
            let food = item.food!, grams = item.grams!, factor = grams / 100
            return MealFoodNutritionBreakdown(
                name: food.name, quantity: grams, unit: "g",
                calories: food.caloriesPer100g * factor,
                protein: food.proteinPer100g * factor,
                carbohydrates: food.carbohydratesPer100g * factor,
                fat: food.fatPer100g * factor,
                fiber: food.fiberPer100g.map { $0 * factor },
                iconCategory: food.category == .soup ? .soup : (food.category == .salad ? .salad : .mixed),
                sourceName: food.sourceName, sourceURL: food.sourceURL
            )
        }
        let fiber = parts.allSatisfy { $0.fiber != nil } ? parts.reduce(0) { $0 + ($1.fiber ?? 0) } : nil
        return MealNutritionAnalysis(
            detectedFoods: parts.map { DetectedFood(name: $0.name, quantity: $0.quantity, unit: $0.unit) },
            componentNutrition: parts,
            calories: parts.reduce(0) { $0 + $1.calories },
            protein: parts.reduce(0) { $0 + $1.protein },
            carbohydrates: parts.reduce(0) { $0 + $1.carbohydrates },
            fat: parts.reduce(0) { $0 + $1.fat }, fiber: fiber, confidence: .medium
        )
    }

    /// Rebuild from saved quantities and nutrition, not today's potentially changed catalog.
    static func editableItems(from nutrition: MealNutritionAnalysis?, foods: [CatalogFood] = []) -> [CatalogMealItem]? {
        guard let parts = nutrition?.componentNutrition, !parts.isEmpty else { return nil }
        var items: [CatalogMealItem] = []
        for part in parts {
            guard part.unit == "g", let grams = part.quantity, grams.isFinite, grams > 0 else { return nil }
            let category = foods.first { $0.name == part.name }?.category ?? .other
            let factor = 100 / grams
            let food = CatalogFood(id: "saved-" + part.id.uuidString, name: part.name, category: category,
                aliases: [], unit: "g", gramsPerUnit: 1, defaultQuantity: grams,
                caloriesPer100g: part.calories * factor, proteinPer100g: part.protein * factor,
                carbohydratesPer100g: part.carbohydrates * factor, fatPer100g: part.fat * factor,
                fiberPer100g: part.fiber.map { $0 * factor },
                sourceName: part.sourceName ?? "Saved meal", sourceURL: part.sourceURL)
            guard food.isValid else { return nil }
            var item = CatalogMealItem(category: category)
            item.select(food)
            item.quantityText = String(grams)
            item.useGrams = true
            items.append(item)
        }
        return items
    }

    static func save(items: [CatalogMealItem], type: MealType, date: Date, replacing existing: Meal? = nil) throws -> Meal {
        let nutrition = try nutrition(items: items)
        let meal = Meal(
            id: existing?.id ?? UUID(), type: type, source: existing?.source ?? .manual,
            foodDescription: nutrition.detectedFoods.map { "\($0.name) · \(CatalogMealItem.format($0.quantity ?? 0)) g" }.joined(separator: "\n"),
            createdAt: existing?.createdAt ?? date
        )
        let analysis = MealAnalysis(status: .analyzed, nutrition: nutrition,
                                    detectedFoods: nutrition.detectedFoods,
                                    quality: MealQualityCalculator().calculate(from: nutrition), insights: [])
        let saved = existing == nil ? PersistenceService.saveCatalogMeal(meal, analysis: analysis)
            : PersistenceService.updateCatalogMeal(meal, analysis: analysis)
        guard saved else { throw FoodCatalogError.saveFailed }
        MealLogState.shared.didChange()
        return meal
    }
}

