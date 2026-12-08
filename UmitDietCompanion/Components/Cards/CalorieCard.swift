import SwiftUI

struct CalorieCard: View {
    let balance: L2EnergyBalance

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Enerji Dengesi")
                .font(.headline)

            LabeledContent("Kaydedilen alım", value: "\(balance.intake) kcal")
            LabeledContent("Aktif + dinlenme", value: "\(balance.burned) kcal")
            LabeledContent("Yakılan − alınan", value: "\(balance.balance) kcal")
                .fontWeight(.semibold)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: AppTheme.Layout.cardCornerRadius))
    }
}

#Preview {
    CalorieCard(balance: L2EnergyBalance(intake: 1900, burned: 1800, balance: -100))
}
