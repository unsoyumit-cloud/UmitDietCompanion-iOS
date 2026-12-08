//
//  DashboardView.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 5.07.2026.
//

import SwiftUI

struct DashboardView: View {

    @State private var viewModel = DashboardViewModel()

    var body: some View {

        NavigationStack {

            GeometryReader { geo in

                // GeometryReader can briefly report a zero-width layout
                // while the view hierarchy is being established. Keep all
                // derived ring dimensions finite and positive during that pass.
                let containerWidth =
                    geo.size.width.isFinite
                    ? max(0, geo.size.width)
                    : 0

                let horizontalPadding =
                    AppTheme.Layout.screenPadding

                let spacing =
                    containerWidth.isFinite
                    ? max(
                        0,
                        containerWidth *
                        AppTheme.Layout.gridSpacingRatio
                    )
                    : 0

                let calculatedRingSize =
                    (
                        containerWidth
                        - (horizontalPadding * 2)
                        - (spacing * 2)
                    ) / 3

                let ringSize =
                    calculatedRingSize.isFinite
                    ? max(1, calculatedRingSize)
                    : 1

                ZStack {

                    AppTheme.Colors.dashboardBackground
                        .ignoresSafeArea()

                    ScrollView(showsIndicators: false) {

                        VStack(
                            spacing:
                                AppTheme.Layout.sectionSpacing
                        ) {

                            // MARK: - Header

                            DashboardHeaderView(
                                greeting:
                                    DayPhase.current.greeting(for: viewModel.healthStore.profile.name)
                            )

                            // MARK: - Daily Score

                            let scores = viewModel.dailyScores
                            ScoreCard(
                                score:
                                    scores.total,
                                liquidScore:
                                    scores.water,
                                stepScore:
                                    scores.activity,
                                sleepScore:
                                    scores.sleep,
                                restingHeartRateScore:
                                    20,
                                bodyBatteryLevel: viewModel.healthStore.bodyBatteryLevel
                            )

                            // MARK: - Metric Rings

                            LazyVGrid(
                                columns: [

                                    GridItem(
                                        .flexible(),
                                        spacing: spacing
                                    ),

                                    GridItem(
                                        .flexible(),
                                        spacing: spacing
                                    ),

                                    GridItem(
                                        .flexible()
                                    )

                                ],
                                spacing: spacing
                            ) {

                                ForEach(
                                    viewModel.metrics
                                ) { metric in

                                    NavigationLink {

                                        switch metric.type {

                                        // MARK: Water

                                        case .water:

                                            LiquidsDetailView()

                                        // MARK: Activities

                                        case .activities:

                                            ActivitiesView()

                                        // MARK: Nutrition

                                        case .nutrition:

                                            NutritionDetailView()

                                        // MARK: Sleep

                                        case .sleep:

                                            SleepDetailView()

                                        // MARK: Weight

                                        case .energy:
                                            EnergyBalanceDetailView()

                                        // MARK: Heart

                                        case .heart:

                                            HeartCard(
                                                restingHeartRate:
                                                    viewModel
                                                    .healthStore
                                                    .restingHeartRate
                                            )
                                            .padding()
                                        }

                                    } label: {

                                        MetricRingCard(
                                            metric: metric,
                                            size: ringSize
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            DailyReviewCard()

                            // MARK: - AI Insight

                            InsightCard(
                                insight:
                                    viewModel.coachMessage.message
                            )


                        }
                        .padding(.horizontal, horizontalPadding)
                        .padding(.vertical)
                    }
                    .refreshable {
                        await viewModel.refreshAllSources()
                    }
                }
            }

            // MARK: - Toolbar

            .toolbar {

                ToolbarItem(
                    placement:
                        .topBarLeading
                ) {

                    NavigationLink {

                        SettingsView(
                            profile:
                                viewModel
                                    .healthStore
                                    .profile
                        )

                    } label: {

                        Image(
                            systemName:
                                "gearshape"
                        )
                    }
                }

                ToolbarItem(
                    placement:
                        .topBarTrailing
                ) {

                    Image("ZindivoLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 38, height: 38)
                        .padding(5)
                        .background(Color(red: 1, green: 0.98, blue: 0.93))
                        .clipShape(Circle())
                        .accessibilityLabel("Zindivo logo")
                }
                .sharedBackgroundVisibility(.hidden)
            }

            // MARK: - HealthKit Refresh / Performance Diagnostics

            .onAppear {
                print("⏱️ [PERF] DashboardView onAppear at=\(Date())")
                print("⏱️ [PERF] Initial ring inputs: steps=\(viewModel.healthStore.steps), activeEnergy=\(viewModel.healthStore.activeEnergy), sleepHours=\(viewModel.healthStore.sleepHours), weight=\(viewModel.healthStore.weight), restingHR=\(viewModel.healthStore.restingHeartRate), water=\(viewModel.healthStore.waterAmount), nutritionCalories=\(viewModel.healthStore.dailyMetrics.calorieIntake)")
            }
            .onChange(of: viewModel.healthStore.steps) { oldValue, newValue in
                print("⏱️ [PERF] Ring input changed: steps \(oldValue) -> \(newValue) at=\(Date())")
            }
            .onChange(of: viewModel.healthStore.activeEnergy) { oldValue, newValue in
                print("⏱️ [PERF] Ring input changed: activeEnergy \(oldValue) -> \(newValue) at=\(Date())")
            }
            .onChange(of: viewModel.healthStore.sleepHours) { oldValue, newValue in
                print("⏱️ [PERF] Ring input changed: sleepHours \(oldValue) -> \(newValue) at=\(Date())")
            }
            .onChange(of: viewModel.healthStore.weight) { oldValue, newValue in
                print("⏱️ [PERF] Ring input changed: weight \(oldValue) -> \(newValue) at=\(Date())")
            }
            .onChange(of: viewModel.healthStore.restingHeartRate) { oldValue, newValue in
                print("⏱️ [PERF] Ring input changed: restingHeartRate \(oldValue) -> \(newValue) at=\(Date())")
            }
            .onChange(of: viewModel.healthStore.waterAmount) { oldValue, newValue in
                print("⏱️ [PERF] Ring input changed: waterAmount \(oldValue) -> \(newValue) at=\(Date())")
            }
            .task {
                let taskStart = Date()
                let taskID = String(UUID().uuidString.prefix(6))
                print("⏱️ [PERF \(taskID)] Dashboard .task START at=\(taskStart)")
                await viewModel.refreshAllSources()
                print("⏱️ [PERF \(taskID)] Dashboard .task END elapsed=\(String(format: "%.2f", Date().timeIntervalSince(taskStart)))s at=\(Date())")
            }
        }
    }
}

#Preview {

    DashboardView()
}
