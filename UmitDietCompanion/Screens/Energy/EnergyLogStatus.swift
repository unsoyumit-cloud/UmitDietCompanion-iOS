import Foundation
import Observation

@MainActor
@Observable
final class EnergyLogStatus {
    static let shared = EnergyLogStatus()
    private let key = "energyConfirmedIntake.v1"
    private var confirmations: [String: Int]

    private init() {
        confirmations = UserDefaults.standard.dictionary(forKey: "energyConfirmedIntake.v1") as? [String: Int] ?? [:]
    }

    private func dayKey(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: date)
    }

    func isComplete(for date: Date, intake: Int) -> Bool {
        intake > 0 && confirmations[dayKey(date)] == intake
    }

    func setComplete(_ complete: Bool, for date: Date, intake: Int) {
        confirmations[dayKey(date)] = complete && intake > 0 ? intake : nil
        UserDefaults.standard.set(confirmations, forKey: key)
    }
}
