import SwiftUI

enum EnergyBalancePresentation {
    static func color(balance: Int, target: Int) -> Color {
        guard target > 0 else { return .gray }
        let ratio = Double(balance) / Double(target)
        switch ratio {
        case ..<0: return .red
        case 0.8...1.2: return .green
        default: return .orange
        }
    }
}
