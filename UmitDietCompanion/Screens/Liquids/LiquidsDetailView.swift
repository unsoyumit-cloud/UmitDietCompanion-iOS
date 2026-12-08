//
//  LiquidsDetailView.swift
//  UmitDietCompanion
//


import SwiftUI

struct LiquidsDetailView: View {

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                EndpointCoachCard(domain: .liquids)


                todayLiquidIntakeCard

                NavigationLink {
                    WaterDetailView()
                } label: {
                    LiquidsCard(
                        title: "Water",
                        icon: "💧",
                        color: .blue
                    )
                }

                NavigationLink {
                    CoffeeDetailView()
                } label: {
                    LiquidsCard(
                        title: "Coffee",
                        icon: "☕️",
                        color: .brown
                    )
                }

                NavigationLink {
                    TeaDetailView()
                } label: {
                    LiquidsCard(
                        title: "Tea",
                        icon: "🍵",
                        color: .green
                    )
                }

                NavigationLink {
                    SoftDrinksDetailView()
                } label: {
                    LiquidsCard(
                        title: "Soft Drinks",
                        icon: "🥤",
                        color: .orange
                    )
                }

                NavigationLink {
                    EnergyDrinksDetailView()
                } label: {
                    LiquidsCard(
                        title: "Energy Drinks",
                        icon: "",
                        color: .yellow,
                        customIcon: AnyView(
                            BeverageIconView(
                                beverage: "Energy Drink",
                                size: 32
                            )
                        )
                    )
                }

                NavigationLink {
                    AlcoholDetailView()
                } label: {
                    LiquidsCard(
                        title: "Alcohol",
                        icon: "🍷",
                        color: .red
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .background(
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
        )
        .navigationTitle("Liquids")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Today's Liquid Intake

    private var todayLiquidIntakeCard: some View {
        let totals = LiquidsStore.shared.todayTotals()
        return VStack(alignment: .leading, spacing: 16) {

            HStack {
                Text("Today's Liquid Intake")
                    .font(.headline)

                Spacer()

                Text("\(totals.beverageCount) beverages")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {

                intakeValue(
                    icon: "☕️",
                    value: "\(Int(totals.nutrition.caffeine)) mg",
                    title: "Caffeine"
                )

                intakeValue(
                    icon: "🍬",
                    value: "\(Int(totals.nutrition.sugar)) g",
                    title: "Sugar"
                )

                intakeValue(
                    icon: "🔥",
                    value: "\(Int(totals.nutrition.calories)) kcal",
                    title: "Calories"
                )
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    // MARK: - Intake Value

    private func intakeValue(
        icon: String,
        value: String,
        title: String
    ) -> some View {

        VStack(spacing: 6) {

            Text(icon)
                .font(.system(size: 20))

            Text(value)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(L10n.text(title))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            Color(.secondarySystemGroupedBackground)
        )
        .clipShape(
            RoundedRectangle(cornerRadius: 12)
        )
    }

    // MARK: - Card Background

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(
                Color(.secondarySystemGroupedBackground)
            )
    }
}

#Preview {
    NavigationStack {
        LiquidsDetailView()
    }
}
