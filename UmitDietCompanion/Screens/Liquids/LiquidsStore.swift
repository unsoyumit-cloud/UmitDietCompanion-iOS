//
//  LiquidsStore.swift
//  UmitDietCompanion
//

import Foundation
import Observation

@Observable
final class LiquidsStore {

    static let shared = LiquidsStore()

    private let storageKey =
        "liquid_consumptions"

    private(set) var consumptions:
        [LiquidConsumption] = []

    private init() {

        load()
    }

    // MARK: - Add

    func add(
        category: LiquidCategory,
        beverage: String,
        sizeMilliliters: Int? = nil,
        alcoholSize: AlcoholSize? = nil,
        style: CoffeeStyle? = nil
    ) {

        let calculator =
            LiquidNutritionCalculator()

        let nutrition =
            calculator.calculate(
                category:
                    category,
                beverage:
                    beverage,
                sizeMilliliters:
                    sizeMilliliters,
                alcoholSize:
                    alcoholSize,
                style:
                    style
            )

        let consumption =
            LiquidConsumption(
                category:
                    category,
                beverage:
                    beverage,
                sizeMilliliters:
                    sizeMilliliters,
                alcoholSize:
                    alcoholSize,
                style:
                    style,
                nutrition:
                    nutrition
            )

        consumptions.append(
            consumption
        )

        save(for: consumption.date)
    }

    // MARK: - Delete

    func delete(
        _ consumption: LiquidConsumption
    ) {

        consumptions.removeAll {
            $0.id == consumption.id
        }

        save(for: consumption.date)
    }

    // MARK: - Reset Category

    func reset(category: LiquidCategory, beverage: String? = nil, date: Date = Date()) {
        let calendar = Calendar.current

        consumptions.removeAll { item in
            guard item.category == category else {
                return false
            }

            guard calendar.isDate(item.date, inSameDayAs: date) else {
                return false
            }

            if let beverage {
                return item.beverage == beverage
            }

            return true
        }

        save(for: date)
    }
    
    // MARK: - Today's Records

    func today(
        category: LiquidCategory
    ) -> [LiquidConsumption] {

        let calendar =
            Calendar.current

        return consumptions.filter {

            $0.category == category &&
            calendar.isDateInToday(
                $0.date
            )
        }
    }

    func todayTotals() -> L2LiquidTotals {
        L2IntakeEngine().liquids(for: Date(), consumptions: consumptions)
    }

    // MARK: - Persistence

    private func save(for date: Date) {

        do {

            let data =
                try JSONEncoder()
                    .encode(
                        consumptions
                    )

            UserDefaults.standard.set(
                data,
                forKey:
                    storageKey
            )
            _ = L2IntakeEngine().liquids(for: date, consumptions: consumptions)

        } catch {

            print(
                "⚠️ LiquidsStore save error:",
                error
            )
        }
    }

    private func load() {

        guard
            let data =
                UserDefaults.standard.data(
                    forKey:
                        storageKey
                )
        else {
            return
        }

        do {

            consumptions =
                try JSONDecoder()
                    .decode(
                        [LiquidConsumption].self,
                        from:
                            data
                    )

        } catch {

            print(
                "⚠️ LiquidsStore load error:",
                error
            )
        }
    }
}
