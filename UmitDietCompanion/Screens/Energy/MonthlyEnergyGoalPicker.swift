import SwiftUI

struct MonthlyEnergyGoalPicker: View {
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Monthly weight loss", selection: $value) {
                Text("Set goal").tag(0.0)
                ForEach([0.5, 1, 1.5, 2, 2.5, 3], id: \.self) { goal in
                    Text("\(goal, specifier: "%.1f") kg/month").tag(goal)
                }
                if value > 0 && ![0.5, 1, 1.5, 2, 2.5, 3].contains(value) {
                    Text("\(value, specifier: "%.1f") kg/month").tag(value)
                }
            }
            if value > 0 {
                Text("Estimated daily target · \(Int((value * 7700 / 30).rounded())) kcal deficit")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("Planning estimate based on a 30-day month and 7,700 kcal/kg. Actual weight change may differ.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
