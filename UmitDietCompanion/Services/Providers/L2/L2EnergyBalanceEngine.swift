import Foundation

struct L2EnergyBalance: Equatable {
    let intake: Int
    let burned: Int
    let balance: Int
}

struct L2EnergyBalanceEngine {
    private let repository = L2Repository()

    func resolve(for date: Date, intake: Int, active: Int, resting: Int) -> L2EnergyBalance {
        let burned = active + resting
        let balance = HealthCalculator.calorieBalance(intake: intake, burned: burned)
        let values = repository.materializeDailyValues(
            for: date, source: "DailyEnergyBalance", version: "energy-balance-v1"
        ) { _, _ in
            ([
                ("energy.intake", Double(intake), "kcal"),
                ("energy.expenditure", Double(burned), "kcal"),
                ("energy.balance", Double(balance), "kcal")
            ], [])
        }

        guard let savedIntake = values["energy.intake"],
              let savedBurned = values["energy.expenditure"],
              let savedBalance = values["energy.balance"] else {
            return L2EnergyBalance(intake: intake, burned: burned, balance: balance)
        }
        return L2EnergyBalance(intake: Int(savedIntake), burned: Int(savedBurned), balance: Int(savedBalance))
    }
}
