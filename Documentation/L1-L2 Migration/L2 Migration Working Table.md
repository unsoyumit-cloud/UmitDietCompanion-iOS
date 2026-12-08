#  Ümit Diet Companion — L2 Migration Working Table
Version: 1.0
Source snapshot inspected: /mnt/data/Archive(4).zip (the source snapshot previously identified as the 2026-10-18 upload)
Purpose: Concrete, source-file-level migration map from current UI/provider/formula paths to L1 → L2Engine → L2Repository → UI.
Status: Static source inspection only. No source files changed and no Xcode build performed for this report.
1. Non-negotiable migration rules
1. Preserve existing formulas and behavior first; formula improvements are separate decisions.
2. L1 consists of persisted raw/normalized source records and explicitly declared non-sensor inputs (profile goals, manually logged meals/liquids) with clear provenance.
3. L2Engine reads persisted inputs, executes the existing domain calculations, and persists versioned results.
4. L2Repository becomes the query boundary for calculated results. Screens/ViewModels must not invoke L2Engine directly.
5. HealthStore remains a source-access / permission / collection-facing service during transition, but must not be the authority for derived calculations or a competing presentation data store. If a compatibility facade is retained temporarily, it must only publish repository results and source status.
6. Do not delete or disable the old calculation path until parity checks pass for representative dates and missing-data cases.
7. A successful build alone is not acceptance: check calculation parity, persistence/readback, day boundaries, source metadata, and UI consumer migration.
2. Current architecture facts verified in the source
Area	Source file(s)	Verified current state	Migration implication
L2 engine	Services/L2Engine.swift	processSleep(for:) is the only domain processing entry point found. It loads persisted sleep L1 records, calculates Apple/Garmin sleep records, persists them, and logs readback count.	Extend by domain only after defining a typed input/output contract; don't make screens call this directly.
L2 result persistence	Services/L2Repository.swift, Services/L2MetricRecord.swift, Services/PersistenceService.swift, Utilities/DatabaseManager.swift	Repository is currently a thin save/load wrapper; SQLite L2 table exists.	Add typed query methods and stable keys/units/time windows/source lineage without bypassing repository.
HealthStore	Services/HealthStore.swift	refresh() directly invokes Apple provider queries, writes some L1 records, assigns many UI-facing metric properties, invokes Garmin night metrics, and invokes L2Engine().processSleep. dailySnapshot/score path still calculates via HealthScoreCalculator.	Separate collection from L2 processing and readback; remove direct derived assignments only after each metric group is migrated.
Dashboard refresh	Screens/Dashboard/DashboardViewModel.swift	refreshAllSources() calls healthStore.refresh() and then GarminHealthClient.shared.refreshDashboardL1() separately. Dashboard calculates water/activity/sleep/total scores using HealthScoreCalculator.	Eventually route refresh through one coordinator and replace score calculations with L2 queries.
Activity ViewModel	Screens/Activities/ActivitiesViewModel.swift	loadActivities() calls healthStore.refresh() then copies healthStore.activitiesData.	Must become a read of the activity L2 read model; loading the screen should not trigger full source collection.
Liquids	Screens/Liquids/LiquidsStore.swift	Persists LiquidConsumption using UserDefaults; calculates beverage nutrition at insertion via LiquidNutritionCalculator; computes today's totals in the store.	Treat logs as user-entered inputs with dates/provenance; migrate durable storage and aggregation deliberately. Do not assume these are sensor L1 records.
Nutrition	Screens/Nutrition/MealAnalyzer.swift, MealQualityCalculator.swift, NutritionTargetCalculator.swift, NutritionScoreCalculator.swift	Separate formula implementations exist. Search of call sites found MealAnalyzer calling MealQualityCalculator; the target/score calculators did not show call sites in the simple static reference search and require deeper call-site verification.	Do not assume a formula is unused merely because the initial grep found no direct call; check indirect/dynamic usage and project build membership before deletion.
Sleep source calculators	Screens/Sleep/SleepMetricsCalculator.swift, Services/DataProviders/SleepDurationCalculator.swift, Services/HealthKitService.swift	Both sleep-calculation paths exist. HealthKitService references SleepMetricsCalculator; SleepDurationCalculator also has a HealthKit sample calculation.	Compare implementations and ownership before moving; avoid retaining two authoritative sleep calculations.


3. Current formula catalog and migration destinations
Formula / helper	Current file	Current caller(s) found	Required inputs (initial contract)	L2 responsibility / output	Priority / caveat
SleepMetricsCalculator	Screens/Sleep/SleepMetricsCalculator.swift	Services/HealthKitService.swift; type's internal helpers	Persisted Apple Health sleep-analysis samples; sample values, intervals, source identifiers, local calendar/timezone	Canonical sleep session and stage durations; awake/time-in-bed; Prime Sleep; stage percentages; efficiency; source metadata	Wave 2 — first vertical slice. Port existing logic; validate source grouping, overlap resolution and session boundaries.
SleepDurationCalculator	Services/DataProviders/SleepDurationCalculator.swift	File-level/indirect call-site needs full audit; sleep sample logic also exists in HealthKitService	HealthKit sleep category samples / persisted L1 equivalent	Do not keep a separate competing result. Decide whether it is a source adapter helper or retire it after comparison.	Wave 2; determine whether semantics overlap or differ before deletion.
SleepStatusCalculator	Screens/Sleep/SleepStatusCalculator.swift	No direct call found by initial static grep	Sleep summary + thresholds/status rules	Status/quality classification if consumed by UI/coach; otherwise retain only if used or retire after complete reference audit	Wave 2; caller search is not yet exhaustive.
L2 sleep calculation	Services/L2Engine.swift	Services/HealthStore.swift calls processSleep(for:)	Persisted Apple sleep L1 and persisted Garmin sleep L1/JSON	Currently persists some source-specific sleep.*_seconds records with sleep-v1	Existing output is not yet proven equivalent to SleepMetricsCalculator; not safe as the UI source yet.
HealthScoreCalculator	Services/HealthScoreCalculator.swift	DashboardViewModel.swift; HealthStore.swift	L2 daily inputs: liquids, steps/activity, sleep and night recovery metrics; explicit targets/profile values	Liquid, activity, sleep and overall health scores; persist scores/score components with version	Wave 6, but contracts should be designed in Wave 1. Remove Dashboard/HealthStore duplicate scoring after parity.
HealthCalculator	Services/HealthCalculator.swift	Components/WeightCard.swift; DashboardViewModel.swift (heart-rate progress); possible indirect callers need audit	Weight, target/profile values, relevant metric/target pairs	BMI, weight progress/lost/remaining, progress and calorie-balance calculations where actually used	Wave 4/6. Separate domain calculation from UI-only formatting.
NutritionTargetCalculator	Screens/Nutrition/NutritionTargetCalculator.swift	No direct call found by initial static grep; verify all project references and build membership	Profile attributes, goal, activity factor/level and existing target assumptions	BMR and calorie/protein/fat/carbohydrate/fiber targets; version/profile provenance	Wave 5. Preserve existing constants/assumptions; resolve profile-vs-hard-coded target conflicts explicitly.
NutritionScoreCalculator	Screens/Nutrition/NutritionScoreCalculator.swift	No direct call found by initial static grep; verify full references	Persisted meal/day nutrition totals and target values	Nutrition score and components	Wave 5/6; determine whether currently used before moving.
MealQualityCalculator	Screens/Nutrition/MealQualityCalculator.swift	Screens/Nutrition/MealAnalyzer.swift	Meal macro/micronutrient analysis returned by meal analysis pipeline	Per-meal quality score/result persisted with meal or L2 result; UI reads persisted result	Wave 5. Avoid scoring twice during photo/voice analysis and later L2 recalculation.
LiquidNutritionCalculator	Screens/Liquids/LiquidNutritionCalculator.swift	Screens/Liquids/LiquidsStore.swift	Beverage category/name/volume/style/alcohol size	Nutrition/caffeine contribution associated with each liquid event	Wave 5. Decide whether this is an input-normalization calculation at logging time or a versioned L2 calculation. Must not silently change recorded historical nutrition.
WaterNeedCalculator	Models/Coach/Context/WaterNeedCalculator.swift	Models/Coach/LowWaterRule.swift	Water target/intake, phase/context and existing need inputs	Coach decision/context value, not necessarily a user-facing health metric	Wave 6 / Coach. Audit whether it belongs in L2 metric computation or remains in the coach reasoning layer; don't migrate mechanically.
MovementNeedCalculator	Models/Coach/Context/MovementNeedCalculator.swift	Models/Coach/LowStepsRule.swift	Steps/activity, target, phase/context	Coach need/context value	Wave 6 / Coach; likely reasoning-layer logic, not raw health metric.
SleepNeedCalculator	Models/Coach/Context/SleepNeedCalculator.swift	Models/Coach/PoorSleepRule.swift	Sleep result, target and context	Coach need/context value	Wave 6 / Coach; consumes L2 sleep, but its decision logic may remain in coaching layer.
NutritionNeedCalculator	Models/Coach/Context/NutritionNeedCalculator.swift	Models/Coach/PoorNutritionRule.swift	Nutrition intake/targets/context	Coach need/context value	Wave 6 / Coach; separate from nutrition score.
RecoveryNeedCalculator	Models/Coach/Context/RecoveryNeedCalculator.swift	Models/Coach/LowRecoveryRule.swift	Recovery/night metrics and context	Coach need/context value	Wave 6 / Coach; consume L2 metrics, do not duplicate metric calculations.
RecommendationScoreBuilder	Models/Coach/Context/RecommendationScoreBuilder.swift	Indirect/dynamic call sites require deeper audit	Recommendation candidate and context inputs	Recommendation prioritization score	Not automatically an L2 health metric; likely stays in recommendation/coach layer while consuming L2 read models.
Dashboard calorie percentage	Screens/Dashboard/DashboardViewModel.swift	nutritionCurrentValue, nutritionProgress	Intake, energy target	L2 should expose current intake and target; percentage/progress may be a display projection if purely visual	Wave 5/6; define whether progress is business metric or presentation-only.
Today's liquid total	Screens/Liquids/LiquidsStore.swift, HealthStore.swift, DashboardViewModel.swift	todayNutrition(), today(category:), water getters/setters	Dated liquid events + water entries + user/profile target	Daily liquid totals, liquid nutrition contribution and score input	Wave 5/6; current sources are split between UserDefaults, PersistenceService, and HealthStore.


4. Screen / ViewModel consumer map
Screen / consumer	Current source/call path	Metrics/data consumed	Target read path	Migration action
Dashboard	Screens/Dashboard/DashboardViewModel.swift → HealthStore.shared; direct HealthScoreCalculator calls	Steps, intake, sleep hours, weight, resting HR, water amount/target, steps target, sleep/HRV/SpO₂/respiration, category/overall scores, daily snapshot, coaching context	Typed L2Repository query/read model exposed to ViewModel	Replace score formulas with stored L2 score records; replace HealthStore metric reads with L2 read model; retain formatting and navigation logic.
Dashboard refresh	DashboardViewModel.refreshAllSources() → HealthStore.refresh() then GarminHealthClient.refreshDashboardL1()	Apple Health refresh plus Garmin L1 refresh	Future SyncCoordinator: collect sources → commit L1 → run L2 → query results	Do not remove either call until coordinator parity; currently a potential duplicate/overlapping refresh path.
Activities	Screens/Activities/ActivitiesViewModel.swift → HealthStore.refresh() → healthStore.activitiesData	Steps, walking/running distance, active/workout/daily movement/resting calories, workouts	Activity L2 query/read model	Change loadActivities() to query results; source sync triggered by orchestration, not screen loading.
Sleep detail and stage screens	Screens/Sleep/*DetailView.swift and NightMetricsView.swift read HealthStore sleep/night properties (audit all exact references during implementation)	Total sleep, deep/core/REM, awake, time in bed, percentages, efficiency, Prime Sleep, night HR, HRV, SpO₂, respiratory rate and source/availability flags	Sleep/night L2 read model	Switch only after sleep parity test. Preserve source-specific distinctions (e.g. Apple Core vs Garmin Light) and missing-data flags.
Nutrition	Screens/Nutrition/*; MealAnalyzer.swift calls MealQualityCalculator	Meal data, analyzed nutrition, quality score, daily nutrition/targets	Meal repository + nutrition L2 query/read model	Keep capture/analysis as input workflow; move authoritative aggregation/target/score calculations to L2 where currently active.
Liquids	Screens/Liquids/* → LiquidsStore.shared	Dated liquid consumptions, categories, beverage nutrition, today's totals	Persisted liquid event repository + L2 daily aggregation query	Replace UserDefaults-only history if required by agreed durable data architecture; migrate existing entries before cutover.
Weight card	Components/WeightCard.swift → HealthCalculator.bmi	Weight/height and BMI	L2 BMI/weight query	Switch BMI to L2 result; preserve height/profile source and units.
AI Coach / rules	Models/Coach/*, context builders and rules	Water, movement, sleep, nutrition, recovery needs; daily snapshot	L2 read model for health facts; coach layer retains message/recommendation reasoning	Avoid moving all decision logic into L2. Move metric calculations only; preserve coaching architecture unless separately decided.
Settings/profile	ViewModels/SettingsViewModel.swift, SettingsView.swift, Models/UserProfile.swift	Goals/profile values used by formulas	Profile repository/input contract → L2 recalculation when relevant values change	Record target/profile version or effective date; avoid mixing current profile values into historical calculations silently.


5. Initial L2 output contract proposal
The current L2MetricRecord storage is flexible, but consumers need stable, typed semantics. Before expanding L2Engine, define each output using these dimensions:
- metricKey: stable domain-qualified key (e.g. sleep.total_seconds, activity.steps, nutrition.calories_kcal).
- value: canonical numeric value; unit is never inferred from key fragments alone.
- unit: explicit unit (s, count, kcal, km, bpm, ms, %, kg, L, etc.).
- periodStart / periodEnd: exact measurement window, with documented local-day/overnight semantics.
- source: Apple Health, Garmin, user-entered, profile-derived or combined.
- sourceRecordIDs or equivalent lineage: traceability back to L1/input records.
- calculationVersion: version changes when semantics change, not on every build.
- calculatedAt: timestamp of calculation.
- availability/status: distinguish absent data from a valid zero; do not silently replace missing values with zero.
Suggested typed read models (not yet implemented):
- SleepDaySummary / NightMetricsSummary
- ActivityDaySummary / WorkoutSummary
- BodyMetricsSummary
- NutritionDaySummary / NutritionTargetsSummary / MealQualitySummary
- LiquidsDaySummary
- HealthScoreSummary
A query API should look conceptually like loadSleepSummary(for:) or loadActivitySummary(for:); ViewModels should not know metricKey strings or call L2Engine.
6. Migration waves and exact gates
Wave 0 — Inventory and baseline (current)
- [x] Identify the main existing formula files.
- [x] Verify L2Engine currently processes sleep only.
- [x] Verify HealthStore.refresh() still mixes source collection, L1 persistence, direct UI-field assignments and L2 invocation.
- [x] Verify Dashboard calculates scores and separately refreshes Garmin.
- [ ] Finish exhaustive references for every screen property and every calculator, including indirect call sites and Swift project membership.
- [ ] Capture representative old outputs for at least one normal-data day, one missing-data day, and a historical day.
Exit gate: every displayed/calculated metric has a current source, formula owner, inputs, target output key and consumer listed.
Wave 1 — Contract and query layer
- Define stable keys, canonical units, time windows, provenance, availability and calculation versions.
- Add typed query/read models on top of L2Repository; keep L2Engine private to processing/orchestration.
- Confirm all required inputs can be read from persisted L1 or explicit user/profile repositories. Manual meal/liquid events must be accounted for; do not misclassify them as Apple/Garmin sensor records.
- Do not yet switch UI consumers.
Exit gate: contract tests for persistence and readback; existing screen behavior unchanged.
Wave 2 — Sleep vertical slice
- Port existing SleepMetricsCalculator semantics into L2, using persisted L1 only.
- Resolve relationship to SleepDurationCalculator and HealthKitService calculations; no duplicate authoritative implementation.
- Produce all currently consumed sleep metrics and night-metric metadata, not just stage durations.
- Compare old path vs L2 for same dates and sources.
- Switch sleep read models/screens, then remove old UI assignment path.
Exit gate: all sleep values and source/availability labels match expected behavior; L2 persistence/readback and historical day selection pass.
Wave 3 — Activity vertical slice
- Persisted L1 step, active/resting energy, distance, workout and route inputs.
- Define daily aggregation windows and workout/active-energy overlap semantics.
- Add typed activity queries and switch activity screens.
Exit gate: current activity values/history match and workouts/routes are not lost.
Wave 4 — Body and other health metrics
- Weight, BMI, resting HR and other directly consumed body/night metrics.
- Profile values/targets are explicit inputs with effective date/version.
Exit gate: all values have source lineage, units and missing-data semantics.
Wave 5 — Nutrition and liquids
- Inventory actual storage paths for meals, meal analysis, manual water and LiquidConsumption.
- Preserve and migrate existing records before changing stores.
- Move authoritative daily aggregation and target/scoring calculations into L2 where currently active; keep capture/AI analysis as input processes.
Exit gate: no historical meal/liquid records lost; current and historical totals match old path.
Wave 6 — Health Score, energy balance and Coach
- Make L2 the sole owner of health score components and total score.
- Expose energy balance and progress inputs/results consistently.
- Coach rules consume L2 health facts; recommendation/message reasoning stays in the coach layer unless a separate decision changes that.
Exit gate: no direct HealthScoreCalculator calls from Dashboard/HealthStore and no duplicate score path.
Wave 7 — Refresh orchestration and cleanup
- Introduce/finish one SyncCoordinator flow: source collection → L1 persistence → L2 processing → L2 readback → UI publication.
- Remove duplicate Dashboard refresh calls only after the coordinated path is verified.
- Remove old formulas/assignments after zero consumer references and parity proof.
Exit gate: one authoritative calculation path per metric, one coordinated refresh path, build and regression suite pass.
7. Specific risks to track
1. Sleep semantics: current sleep-v1 output is not proven equivalent to the existing full sleep calculator and lacks some metrics such as Prime Sleep/efficiency/percentages.
2. Missing vs zero: UI properties initialized to 0 can hide unavailable data. L2 read models must represent availability explicitly.
3. Source distinctions: Garmin light sleep must not be silently equated with Apple Core sleep; night average HR must remain distinct from resting HR.
4. Date windows: local day, overnight sleep session, and source calendar date are different concepts; queries need explicit semantics.
5. User-entered inputs: water, meals, liquid events and profile targets are not all Garmin/Apple raw records. Their storage and provenance must be explicit L2 inputs.
6. Refresh cancellation/duplication: Dashboard calls HealthStore and Garmin separately; changing orchestration risks cancellation or duplicate work. Diagnose and test, don't mask with detached tasks.
7. Formula ownership: formulas in Coach context may be decision heuristics, not metric calculations. Only move those whose responsibility belongs in L2; otherwise update their inputs to read L2.
8. Historical recalculation: changing profile goals or formula versions can alter old outputs. Define whether history uses current or effective-date profile values before migration.
8. Next implementation task
Do not add L2FormulaLibrary.swift wholesale. It duplicates type names from existing source files and is not a compile-ready integration unit.
Next, complete a narrow source-level audit for the sleep vertical slice:
1. Enumerate every HealthStore sleep/night property consumer.
2. Trace every value back through HealthStore.refresh() and HealthKitService to the exact source query or L1 record.
3. Compare SleepMetricsCalculator, SleepDurationCalculator, and L2Engine.calculateAppleSleep/calculateGarminSleep semantics side by side.
4. Specify the complete sleep L2 output contract and parity test cases.
5. Only then implement the sleep migration as a small patch and build-test it in Xcode.
No code has been changed by this inventory.

