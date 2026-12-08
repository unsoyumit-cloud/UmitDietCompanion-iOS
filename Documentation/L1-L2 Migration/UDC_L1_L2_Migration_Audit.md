# Ümit Diet Companion — L1/L2 Migration Audit

Source reviewed: `Archive(4).zip` (uploaded 2026-10-18). This is a static source review; no Swift code was changed and no Xcode build was run.

## Decision to implement

- Keep existing formulas and business rules; do not redesign or recreate them.
- Move each displayed/calculated metric to one authoritative calculation implementation.
- Calculation inputs must come from persisted L1 records plus explicitly defined user/profile inputs where applicable.
- Persist calculated results in L2.
- UI reads calculated values through an L2 query/read boundary. `HealthStore` must not call source providers/clients to populate displayed metric values.
- When a formula is moved, remove its old executable copy after the new path is verified. Avoid duplicate calculations.
- Keep raw collection separate: `GarminHealthClient` and `AppleHealthProvider` collect and persist L1.

## Verified current-state findings

### `Services/L2Engine.swift`
- Has L1/L2 repository dependencies and loads persisted L1 records.
- `processSleep(for:)` is the only visible domain processing entry point in this engine.
- Apple Health sleep samples are converted into `sleep.*_seconds` L2 records with `calculationVersion = "sleep-v1"`.
- Garmin persisted daily/response JSON is converted into `sleep.*_seconds` L2 records with the same version.
- `processSleep` writes results and then performs a readback, but returns `results` rather than making the readback the UI-facing source.
- No activity, body, nutrition, liquids, or health-score processing entry point is present in this file.

### `Services/L2Repository.swift`
- Thin persistence boundary: `save(_:)` and `load(from:to:)` delegate to `PersistenceService`.
- No metric-specific query methods or typed read model are present in this file.

### `Services/HealthStore.swift`
- `refresh()` starts `GarminHealthClient.shared.fetchNightMetrics(for:)` directly.
- It directly calls `AppleHealthProvider` for activities, activity history, workouts, raw activity samples, heart samples, raw workouts, route points, and daily metrics.
- It writes Apple Health raw data through `L1Repository` from inside `HealthStore.refresh()`.
- It populates UI-facing fields such as steps, calories, sleep stages, RHR, weight, HRV, SpO2 and respiratory rate directly from provider results.
- It applies Garmin fallback values directly to HealthStore fields.
- It invokes `L2Engine().processSleep(for:)`, but does not then load the sleep results from `L2Repository` to populate those fields.
- `dailyMetrics` is assembled from the HealthStore properties and reads nutrition calories directly from `PersistenceService`.
- `dailySnapshot` calculates the health score through `HealthScoreCalculator`.
- `waterAmount` is loaded and saved through `PersistenceService`; it is a user-entered/persisted input, not a sensor-derived L1 metric.

### `Screens/Dashboard/DashboardViewModel.swift`
- `refreshAllSources()` calls `healthStore.refresh()` and then separately calls `GarminHealthClient.shared.refreshDashboardL1()`.
- It also invokes `HealthScoreCalculator` for score/progress values.
- Dashboard presentation properties read through `HealthStore`.

### Existing formula/calculator files located
- `Services/HealthScoreCalculator.swift`: progress, liquids, activities and sleep score calculations.
- `Services/HealthCalculator.swift`: progress, sleep/water/calorie progress, calorie balance, weight/BMI/status calculations.
- `Screens/Sleep/SleepMetricsCalculator.swift`: sleep stage/session calculations and Prime Sleep logic.
- `Screens/Sleep/SleepStatusCalculator.swift`: sleep-status thresholds.
- `Screens/Nutrition/NutritionTargetCalculator.swift`: BMR, calorie, protein, fat, carbohydrate and fiber targets.
- `Screens/Nutrition/NutritionScoreCalculator.swift`: nutrition score components.
- `Screens/Nutrition/MealQualityCalculator.swift`: meal quality/protein/fiber scoring.
- `Screens/Liquids/LiquidNutritionCalculator.swift`: nutrition contributions for coffee, tea, soft drinks, energy drinks and alcohol.
- `Services/DataProviders/SleepDurationCalculator.swift`: HealthKit sleep sample/stage duration calculation.

These are existing implementations to preserve and map—not formulas to recreate. The next pass must inspect their call sites and decide whether each is a displayed-metric calculation, source normalization, or a domain input/target calculator. Not every helper necessarily belongs in L2 (e.g. formatting and UI progress presentation should remain presentation logic).

## First-pass metric migration matrix

| Metric/domain | Existing implementation/data path | Intended L2 responsibility | UI read path | Notes |
|---|---|---|---|---|
| Steps | `AppleHealthProvider.fetchTodayActivities()` → `HealthStore.steps` | Aggregate persisted L1 step samples for selected day | L2 query/read model | Verify L1 sample coverage and current aggregation semantics before moving. |
| Active energy | Apple activity result → `HealthStore.activeEnergy` | Aggregate persisted L1 active-energy samples | L2 query/read model | Avoid counting workout calories twice if they overlap active energy. Preserve current semantics. |
| Resting energy | `fetchDailyMetrics()` → `HealthStore.restingEnergy` | Read/aggregate persisted L1 resting-energy samples | L2 query/read model | Keep unit conversions consistent. |
| Distance/workouts/workout calories/history | Apple Health provider result → `ActivitiesData` / `HealthStore` | Normalize persisted workout and route records into L2 view metrics where needed | L2 query/read model | Workout objects may need typed L2 projections; do not discard source detail. |
| Sleep total/stages/awake/time-in-bed/efficiency/Prime Sleep | `SleepMetricsCalculator`, `SleepDurationCalculator`, `HealthStore` provider mapping; `L2Engine.processSleep` currently persists some sleep duration keys | Consolidate existing sleep formula into the authoritative L2 path; ensure all existing metrics are represented | L2 query/read model | Existing L2 uses seconds and `sleep-v1`; compare overlap, session grouping, stage mapping, units and source precedence before switching screens. |
| RHR/night average HR/HRV/SpO2/respiration | Apple daily metrics plus direct Garmin night-metric fallback in `HealthStore` | Normalize L1 records and apply existing source/fallback rules in L2 | L2 query/read model with source/availability metadata | Do not call Garmin client from `HealthStore` after migration. Preserve source labels. |
| Weight/BMI/weight progress/lost/remaining weight | Apple daily metrics and `HealthCalculator` | Persist/read measured weight from L1; derive BMI/progress from measured data + profile input in L2 | L2 query/read model | Profile goals are explicit inputs, not L1 sensor records. |
| Water/liquids | `PersistenceService` / `LiquidsStore`, `HealthStore.waterAmount`, `LiquidNutritionCalculator` | Preserve user-entered events as explicit input records; derive daily totals/nutrition and liquid score in L2 | L2 query/read model | Do not treat manually entered water as Garmin/Apple raw data. |
| Nutrition intake/macros | Nutrition/meal persistence and existing nutrition calculators | Aggregate saved meal/food inputs and apply existing formulas in L2 | L2 query/read model | Meal entry and photo-analysis workflows remain input/collection responsibilities. |
| Nutrition targets | `NutritionTargetCalculator` | Reuse existing target formulas with explicit profile/activity inputs; persist or compute versioned target result in L2 as appropriate | L2 query/read model | Preserve profile version and target assumptions. |
| Meal quality/nutrition score | `MealQualityCalculator`, `NutritionScoreCalculator` | Use existing scoring rules against persisted meal/nutrition inputs | L2 query/read model | Decide whether per-meal scores are L2 records or persisted meal-analysis outputs; avoid duplicate scoring. |
| Water/activity/sleep/overall health score | `HealthScoreCalculator`, called from Dashboard/HealthStore | One authoritative score calculation path in L2 | L2 query/read model | Ensure dashboard does not calculate scores independently after migration. |
| Energy balance/calorie progress | `HealthCalculator` and dashboard expressions | Derive from authoritative L2 intake and expenditure values | L2 query/read model | Keep display-only formatting outside L2. |

## Proposed implementation sequence

1. **Inventory call sites and UI reads**: enumerate every metric property used by Dashboard and detail screens, and trace it to the current calculation/source function.
2. **Define L2 metric contract**: stable metric keys, units, period boundaries, source/availability metadata, calculation version, and typed query methods. Reuse existing `L2MetricRecord` persistence where possible.
3. **Migrate one vertical slice first: sleep**: reuse existing formula logic; make L2 calculate/persist; make `HealthStore` read back L2 results; switch sleep screens; compare old and new values; only then remove old provider-to-UI assignments.
4. **Migrate activity metrics**: steps, active/resting energy, distance, workouts, history. Validate against persisted L1 and current source output.
5. **Migrate body, nutrition and liquids**, reusing existing calculators and treating user/profile inputs explicitly.
6. **Migrate scores/energy balance** so there is no separate UI/HealthStore score calculation path.
7. **Simplify synchronization**: a single coordinator runs source collection → L1 persistence → L2 processing → L2 readback/HealthStore publication. Remove duplicate Dashboard Garmin calls only after the coordinator path is verified.
8. **Remove old implementations only after parity tests**: no destructive removal until the new L2 result matches existing behavior for representative dates.

## Acceptance checks for each metric

- Its authoritative formula/implementation is identified and only one active copy remains.
- Inputs can be traced to persisted L1 records or explicitly declared profile/user inputs.
- The result is persisted with unit, time period, source lineage and calculation version.
- A query/read path returns the persisted L2 result.
- The UI reads that result, not a parallel provider/calculator path.
- A parity test compares the old displayed value with the L2 result before the old path is removed.
- Missing data remains missing/unavailable; it is not silently converted into a valid-looking zero.

## Important scope boundary

This report does not claim every screen metric has been exhaustively enumerated yet. The source-level call-site pass is the next step, especially for detail screens and `HealthStore` properties. The archive was statically inspected only; no code was edited and no macOS/Xcode build was performed.
