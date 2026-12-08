import SwiftUI
import Charts

struct EnergyBalanceDetailView: View {
    @State private var healthStore = HealthStore.shared
    @State private var period: SleepMetricTrendChart.Period = .daily
    @State private var history: [EnergyPoint] = []

    private struct EnergyPoint: Identifiable {
        var id: Date { date }
        let date: Date
        let balance: L2EnergyBalance
    }

    private var monthlyGoal: Binding<Double> {
        Binding(
            get: { healthStore.profile.monthlyWeightLossGoal },
            set: { value in
                var profile = healthStore.profile
                profile.monthlyWeightLossGoal = value
                healthStore.updateProfile(profile)
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                EndpointCoachCard(domain: .energy)

                let balance = healthStore.dailyEnergyBalance
                let goal = healthStore.profile.dailyEnergyDeficitGoal
                VStack(alignment: .leading, spacing: 10) {
                    Text("Today's recorded balance").font(.headline)
                    LabeledContent("Intake", value: "\(balance.intake) kcal")
                    LabeledContent("Active + resting expenditure", value: "\(balance.burned) kcal")
                    LabeledContent(balance.balance >= 0 ? "Deficit" : "Surplus", value: "\(abs(balance.balance)) kcal")
                        .fontWeight(.semibold)
                    Text("Updates automatically as you add or remove meals. This balance uses your recorded intake so far.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if balance.burned <= 0 {
                        Text("Energy expenditure data is not available yet.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .energyCard()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Energy trends").font(.headline)
                    Picker("Period", selection: $period) {
                        ForEach(SleepMetricTrendChart.Period.allCases) { item in
                            Text(L10n.text(item.rawValue)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    if history.isEmpty {
                        ContentUnavailableView("No balance records", systemImage: "chart.bar",
                            description: Text("No records with both intake and expenditure are available for this period."))
                    } else {
                        Chart {
                            RuleMark(y: .value("Balance", 0))
                                .foregroundStyle(.secondary)
                            if goal > 0 {
                                RuleMark(y: .value("Current daily target", goal))
                                    .foregroundStyle(.green)
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                    .annotation(position: .top, alignment: .leading) {
                                        Text("Current target \(goal) kcal").font(.caption2)
                                    }
                            }
                            ForEach(history) { point in
                                LineMark(x: .value("Day", point.date), y: .value("kcal", point.balance.intake))
                                    .foregroundStyle(by: .value("Energy", "Intake"))
                                    .symbol(by: .value("Energy", "Intake"))
                                LineMark(x: .value("Day", point.date), y: .value("kcal", point.balance.burned))
                                    .foregroundStyle(by: .value("Energy", "Burned"))
                                    .symbol(by: .value("Energy", "Burned"))
                                LineMark(x: .value("Day", point.date), y: .value("kcal", point.balance.balance))
                                    .foregroundStyle(by: .value("Energy", "Deficit / surplus"))
                                    .symbol(by: .value("Energy", "Deficit / surplus"))
                            }
                        }
                        .chartForegroundStyleScale([
                            "Intake": Color.blue,
                            "Burned": Color.orange,
                            "Deficit / surplus": Color.purple
                        ])
                        .chartLegend(position: .bottom, alignment: .leading, spacing: 12)
                        .chartYAxisLabel("kcal")
                        .chartXAxis { AxisMarks(values: .stride(by: .day, count: period == .monthly ? 7 : 1)) }
                        .frame(height: 220)
                    }
                    Text(period == .daily
                         ? "Today’s totals so far appear as three points. Choose Weekly or Monthly to see the lines across days."
                         : "Last \(period.dayCount) days · daily intake, expenditure and their difference. Missing days are excluded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Deficit / surplus = burned − intake. Above zero means a deficit; below zero means a surplus. Incomplete meal logs can overstate the deficit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .energyCard()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Energy target").font(.headline)
                    MonthlyEnergyGoalPicker(value: monthlyGoal)
                }
                .energyCard()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Weight and body measurements").font(.headline)
                    let profile = healthStore.profile
                    LabeledContent("Current weight", value: healthStore.weight > 0 ? String(format: "%.1f kg", healthStore.weight) : "No data")
                    LabeledContent("Target weight", value: String(format: "%.1f kg", profile.targetWeight))
                    if healthStore.weight > 0 && profile.height > 0 {
                        LabeledContent("BMI", value: String(format: "%.1f", HealthCalculator.bmi(weight: healthStore.weight, height: profile.height)))
                        LabeledContent("Remaining to goal", value: String(format: "%.1f kg", max(0, healthStore.weight - profile.targetWeight)))
                    }
                    NavigationLink("Weight details and measurements") {
                        WeightCard(startWeight: profile.startWeight, currentWeight: healthStore.weight, targetWeight: profile.targetWeight)
                    }
                }
                .energyCard()
            }
            .padding()
        }
        .background(AppTheme.Colors.dashboardBackground)
        .navigationTitle("Energy Balance")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { loadHistory() }
        .onChange(of: MealLogState.shared.revision) { _, _ in loadHistory() }
        .onChange(of: period) { _, _ in loadHistory() }
        .onChange(of: healthStore.activeEnergy) { _, _ in loadHistory() }
        .onChange(of: healthStore.restingEnergy) { _, _ in loadHistory() }
    }

    private func loadHistory() {
        let today = Calendar.current.startOfDay(for: Date())
        guard let start = Calendar.current.date(byAdding: .day, value: 1 - period.dayCount, to: today) else { return }
        var days = PersistenceService.loadEnergyExpenditureHistory(from: start, to: today)
        days.removeAll { Calendar.current.isDate($0.date, inSameDayAs: today) }
        days.append((today, healthStore.activeEnergy, healthStore.restingEnergy))
        history = days.sorted { $0.date < $1.date }.compactMap { day in
            let nutrition = L2IntakeEngine().nutrition(for: day.date)
            guard nutrition.mealCount > 0, nutrition.calories > 0, day.active + day.resting > 0 else { return nil }
            let result = L2EnergyBalanceEngine().resolve(
                for: day.date, intake: Int(nutrition.calories), active: day.active, resting: day.resting
            )
            return EnergyPoint(date: day.date, balance: result)
        }
    }
}

private extension View {
    func energyCard() -> some View {
        padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.Colors.cardBackground,
                        in: RoundedRectangle(cornerRadius: AppTheme.Layout.cardCornerRadius))
    }
}
