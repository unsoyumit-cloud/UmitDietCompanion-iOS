# Ümit Diet Companion — Screen Metric Inventory

Source: `Archive(4).zip` uploaded 2026-10-18. This is a source-code inventory, not a claim that all metrics have already been migrated. It separates what screens read today from where the existing formula/data logic lives.

## Architectural target

`GarminHealthClient` / `AppleHealthProvider` collect and persist L1 → existing formula implementations are moved into the L2 calculation path and read persisted L1 only → L2 results persist in `L2Repository` → screens read L2 query results. `HealthStore` may remain a presentation-facing observable facade during migration, but it must not fetch source data or calculate duplicate metric results.

## A. Dashboard metrics

| Displayed value | Current screen/model read | Existing calculation/source | Migration note |
|---|---|---|---|
| Steps | `DashboardViewModel.stepsText`, ring inputs; `HealthStore.steps` | `AppleHealthProvider.fetchTodayActivities()` / `ActivitiesData.steps` | Aggregate persisted L1 step samples using existing day-window semantics. |
| Active calories | Dashboard ring and activity screens; `HealthStore.activeEnergy` | Apple Health activity query / `ActivitiesData.activeCalories` | Preserve current active-energy definition; validate no workout double count. |
| Resting calories | Activity screens; `HealthStore.restingEnergy` | `AppleHealthProvider.fetchDailyMetrics()` / HealthKit resting-energy query | Keep kcal units and day boundary. |
| Total/energy burn | Dashboard energy-balance inputs; `activitiesData` | Existing `ActivitiesData` composition and dashboard logic | Document exact current composition before moving. |
| Calorie intake | `HealthStore.dailyMetrics.calorieIntake` | `PersistenceService.loadTodayNutritionCalories()` / nutrition persistence | Persisted app-entered meal/nutrition data is an explicit input; not Apple/Garmin L1. |
| Water amount | `HealthStore.waterAmount` | `PersistenceService.loadWater()` / `saveWater()`; `HealthStore.updateWater()` | Manual user input. Preserve its existing source store and date semantics; include as an explicitly declared L2 input. |
| Water target | `HealthStore.waterTarget` | `profile.waterGoal / 1000` | Profile input, not a sensor metric. |
| Steps target | `HealthStore.stepsTarget` | Current constant `10_000` / profile `stepGoal` also exists | Reconcile existing constant-vs-profile source before moving; do not silently change. |
| Energy target | `HealthStore.energyTarget` | Current constant `2_500` / profile calorie goal also exists | Reconcile target source before moving. |
| Sleep target | `HealthStore.sleepTarget` | Current constant `8.0` / profile `sleepGoal` also exists | Reconcile target source before moving. |
| Weight target | `HealthStore.weightTarget` | Current constant `75.0` / profile `targetWeight` also exists | Reconcile target source before moving. |
| Sleep hours | `HealthStore.sleepHours` | `HealthKitService.getLastNightSleepMetrics()` → `SleepMetricsCalculator` → `DailyHealthMetrics` | Existing formula must be reused; L2 currently has only partial sleep output. |
| Weight | `HealthStore.weight` | Apple Health latest-weight query / `DailyHealthMetrics.weight` | Persisted body-mass L1 is available through historical raw import; use latest eligible record. |
| Resting heart rate | `HealthStore.restingHeartRate` | Apple Health daily metrics | Persisted L1 query needed for authoritative L2 result. |
| HRV / SpO₂ / respiratory rate | Dashboard ring/context and `NightMetricsView` | Apple Health night metrics; direct Garmin fallback in `HealthStore.refresh()` | Preserve availability booleans and source labels as metadata/read-model fields. |
| Daily health snapshot/score | `HealthStore.dailySnapshot`, Dashboard | `DailyHealthMetrics` + `HealthScoreCalculator` / `HealthCalculator` | One authoritative L2 score output; dashboard must stop recalculating independently. |
| Weight progress/lost/remaining | Dashboard | `HealthCalculator.weightProgress`, `lostWeight`, `remainingWeight`; `UserProfile` inputs | Reuse existing formulas and versioned profile inputs. |
| Progress rings | Dashboard | `HealthScoreCalculator.progress` and view-model composition | Separate metric-derived scores from display-only ring formatting. |
| Energy balance | Dashboard | Existing calorie intake/burn values and `HealthCalculator.calorieBalance` where used | Preserve current sign convention: `burned - intake`. |

## B. Activities screens

Current consumers found in `Screens/Activities/ActivitiesView.swift`, `ActivitiesViewModel.swift`, `StepsDetailView.swift`, `ActiveCaloriesDetailView.swift`, `RestingCaloriesDetailView.swift`, and `WorkoutDetailView.swift`.

| Displayed value | Current source/read | Existing formula/logic | Migration note |
|---|---|---|---|
| Steps | `HealthStore.steps`, `activityHistory`, `stepsTarget` | Apple Health step query and daily history | L2 daily aggregation from persisted step samples. |
| Walking/running distance | `HealthStore.walkingRunningDistanceKm` | `ActivitiesData.walkingRunningDistanceKm` from Apple Health | Preserve meters→km conversion and date window. |
| Active energy | `HealthStore.activeEnergy` / `activitiesData.activeCalories` | Apple Health active energy query | Preserve current semantics. |
| Workout calories | `HealthStore.workoutCalories` | `ActivitiesData.workoutCalories` / raw workouts | Keep distinct from active-energy metric unless current code explicitly combines them. |
| Daily movement calories | `HealthStore.dailyMovementCalories` | `ActivitiesData.dailyMovementCalories` | Inspect exact existing composition before moving. |
| Resting energy | `HealthStore.restingEnergy` | Apple Health resting energy query | L1-backed L2 aggregation. |
| Activity history | `HealthStore.activityHistory` | `ActivitiesData.history` / `DailyActivityData` | L2 read model by day. |
| Workout history/details | `HealthStore.workoutHistory` | `ActivityRawWorkout` and existing workout model mapping | L2 should normalize/query, not discard workout detail or route provenance. |
| Workout route points | Raw route persistence | `ActivityRawRoutePoint` | Raw location samples remain L1; route display is a projection, not a health formula. |

## C. Sleep and night-metric screens

Current consumers include `SleepDetailView`, `SleepQualityDetailView`, `DeepSleepDetailView`, `CoreSleepDetailView`, `REMSleepDetailView`, `AwakeDetailView`, `HRVDetailView`, `SpO2DetailView`, `RespiratoryRateDetailView`, and `NightMetricsView`.

| Displayed value | Current HealthStore field | Existing formula/source | Migration note |
|---|---|---|---|
| Total sleep hours | `sleepHours` | `SleepMetrics.totalSleepHours`; provider currently supplies calculated value | L2 output should use seconds as canonical persisted unit; UI converts to hours. |
| Deep sleep duration | `deepSleep` | `SleepMetrics.deepSleep`; stage aggregation | Preserve current interval and duplicate-session semantics. |
| Core/light sleep duration | `coreSleep` / Garmin light mapping | `SleepMetrics.coreSleep`; Garmin raw JSON `lightSleepSeconds` currently mapped to `sleep.light_seconds` | Do not equate Apple Core and Garmin Light without preserving source/type distinction. |
| REM sleep duration | `remSleep` | `SleepMetrics.remSleep` | L2 output. |
| Awake time | `awakeTime` | `SleepMetrics.awakeTime` | L2 output. |
| Time in bed | `timeInBed` | `SleepMetrics.timeInBed = totalSleep + awakeTime` | Reuse formula; persist or derive in L2. |
| Prime Sleep | `primeSleepHours` | `SleepMetricsCalculator.calculatePrimeSleepTime`: overlap actual sleep session with local 00:00–03:00 windows | Requires actual resolved session boundaries; not a stage sum. |
| Deep percentage | `deepSleepPercentage` | `deepSleep / totalSleep * 100`, zero if total <= 0 | L2 output using existing formula. |
| Core percentage | `coreSleepPercentage` | `coreSleep / totalSleep * 100`, zero if total <= 0 | L2 output. |
| REM percentage | `remSleepPercentage` | `remSleep / totalSleep * 100`, zero if total <= 0 | L2 output. |
| Sleep efficiency | `sleepEfficiency` | `totalSleep / timeInBed * 100`, zero if time-in-bed <= 0 | L2 output. |
| Sleep source | `sleepSource` | HealthStore sets based on provider data presence | Should derive from selected L2 records/source metadata. |
| Night-average HR | `nightAverageHeartRate`, `hasNightAverageHeartRateData`, source | Apple Health night metrics; Garmin fallback in HealthStore | L2 normalization/source precedence; retain availability. |
| Resting HR | `restingHeartRate` | Apple Health resting HR query | Separate from night-average HR. |
| HRV | `hrv`, `hasHRVData`, `hrvSource` | Apple Health night query, Garmin fallback | L2 output with source and availability. |
| SpO₂ | `spo2`, `hasSpO2Data`, `spo2Source` | Apple Health night query, Garmin fallback | L2 output with source and availability. |
| Respiratory rate | `respiratoryRate`, `hasRespiratoryRateData`, `respiratoryRateSource` | Apple Health night query, Garmin fallback | L2 output with source and availability. |
| Seven-day HRV / minimum SpO₂ / minimum respiratory rate / wrist temperature / breathing disturbance flag | Fields exist in `DailyHealthMetrics` | Apple Health night metrics model; some are not current HealthStore properties or screen reads | Audit all consumers before assigning a UI migration; don't create new displayed metrics unnecessarily. |

### Sleep formula parity warning

Current `L2Engine.processSleep` persists source-specific stage-duration records under `sleep-v1`, but its Apple interval/session grouping is not proven equivalent to `SleepMetricsCalculator`. It also does not yet persist Prime Sleep, time in bed, stage percentages, or efficiency. Therefore it is **not safe yet** to switch the sleep screens to current L2 rows. First port the existing formula semantics to L1 inputs and compare results for the same night.

## D. Nutrition and liquids

| Displayed/calculated value | Existing code/data path | Existing formula/logic | Migration note |
|---|---|---|---|
| Daily calorie intake | `PersistenceService.loadTodayNutritionCalories()` and nutrition models | Sum saved meal/food calorie data | App-persisted meal data is an explicit input; not Apple/Garmin sensor L1. |
| BMR | `NutritionTargetCalculator` | Existing profile-based target formula | Reuse exact formula and profile version. |
| Calorie target | `NutritionTargetCalculator`, profile/HealthStore targets | Existing energy target calculation | Resolve current fixed `energyTarget` vs profile target source before migration. |
| Protein/fat/carbohydrate/fiber targets | `NutritionTargetCalculator` | Existing macro target formulas | Reuse; no redesign. |
| Nutrition score | `NutritionScoreCalculator` | Existing nutrition scoring components | Move invocation into L2; don't let screen/view model recalculate. |
| Meal quality score | `MealQualityCalculator` | Existing meal protein/fiber/quality rules | Use persisted meal/nutrition inputs. |
| Water amount | `PersistenceService` / `HealthStore.updateWater` | User-entered daily amount, date-scoped | Keep manual input as explicit source; L2 computes derived totals/scores. |
| Coffee/tea/soft drink/energy drink/alcohol nutrition contributions | `LiquidNutritionCalculator` and `LiquidsStore` | Existing per-liquid nutrition contribution rules | Preserve entries and formulas; L2 aggregates daily derived metrics. |
| Liquid score | `HealthScoreCalculator.liquidScore` | Piecewise existing score based on current intake and target | Reuse exact thresholds. |

## E. Existing central formula implementations (do not recreate)

- `Screens/Sleep/SleepMetrics.swift` / `Screens/Sleep/SleepMetricsCalculator.swift`: sleep totals, stage/time-in-bed percentages, sleep efficiency, Prime Sleep and general-session fallback/deduplication.
- `Services/DataProviders/SleepDurationCalculator.swift`: additional sleep duration/stage logic; call sites and overlap with `SleepMetricsCalculator` must be checked before deleting either.
- `Services/HealthScoreCalculator.swift`: generic progress, liquid/activity/sleep score and weights.
- `Services/HealthCalculator.swift`: progress, calorie balance, weight lost/remaining/progress, BMI and status model.
- `Screens/Nutrition/NutritionTargetCalculator.swift`: BMR and calorie/macro targets.
- `Screens/Nutrition/NutritionScoreCalculator.swift`: nutrition score.
- `Screens/Nutrition/MealQualityCalculator.swift`: meal quality.
- `Screens/Liquids/LiquidNutritionCalculator.swift`: liquid nutrition contributions.
- `Screens/Sleep/SleepStatusCalculator.swift`: sleep status thresholds.

These files need call-site tracing and migration; not all display helpers belong in L2. Formatting, colors, chart layout and purely visual progress should remain in presentation code. The *metric value* and health/nutrition scoring formulas should have one authoritative L2 path.

## F. Refresh and read path findings

- `DashboardViewModel.refreshAllSources()` awaits `HealthStore.refresh()` then separately calls `GarminHealthClient.shared.refreshDashboardL1()`.
- `HealthStore.refresh()` starts `GarminHealthClient.shared.fetchNightMetrics(for:)`, calls multiple `AppleHealthProvider` methods, persists some raw L1 records, populates UI fields from `DailyHealthMetrics`, applies Garmin fallbacks, and only then calls `L2Engine.processSleep`.
- Multiple detail/activity views also call `HealthStore.refresh()`.
- Historical raw Apple Health import (`HealthStore.backfillAppleHealthHistory`) persists raw samples/workouts/routes; it is a separate path from daily refresh.

## G. Implementation order

1. Keep a clean backup/branch of the current project.
2. Finish exact UI read inventory and metric-key mapping.
3. Migrate sleep formula logic to L1-backed L2 and establish parity for the same night.
4. Add typed L2 query/read models and switch sleep UI to read L2; then remove the old active provider-to-UI sleep formula path.
5. Repeat by vertical slice: activities → body/night metrics → nutrition/liquids → scores/energy balance.
6. Only after the screens read L2, consolidate source collection into one sync coordinator and remove duplicate refresh entry points.

## Verification status

Static source inspection only. The archive's Swift files have not been modified and Xcode build/device parity tests have not been run. This inventory is based on fields and call sites found in the uploaded archive; any source code added after the archive date will need to be included in the next audit.
