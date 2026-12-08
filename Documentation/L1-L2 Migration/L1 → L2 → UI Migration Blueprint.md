# Status: Planning baseline v1.0
Source snapshot: Archive(4).zip, uploaded 2026-10-18, plus the existing static audits listed below.
Scope: Centralize metric/score formulas in L2, make persisted L2 outputs the authoritative UI read path, and retain HealthStore for source/data-collection coordination responsibilities.
Important: This document is a migration plan based on static source inspection. It is not evidence of a successful Xcode build or device test.
1. Decisions confirmed
1. Existing formula behavior is to be preserved. Do not redesign formulas or silently change thresholds, targets, date boundaries, units, source precedence, or missing-data behavior during migration.
2. L1 is the raw/normalized source-data layer. Garmin and Apple Health data must be persisted before L2 calculations consume them.
3. App-entered data (meals, liquids, profile settings/goals) is an explicit input to calculations. It must not be mislabeled as sensor L1 data; its persistence/input contract must be declared.
4. L2 is the only authoritative calculation layer for metric values and health/nutrition scores.
5. L2Engine performs calculations. UI and ViewModels do not call L2Engine directly; they read typed/query results through an L2Repository/read-model interface.
6. HealthStore remains, but its role is source access/authorization, Apple Health collection and L1-ingestion support, source status, and app-facing refresh state. It must not calculate duplicate metrics or directly populate displayed calculated values from providers after migration.
7. Source adapters remain separate where appropriate: AppleHealthProvider for HealthKit; GarminHealthClient for Garmin Connect. A SyncCoordinator can orchestrate collection → L1 persistence → L2 processing → readback.
8. Delete old executable formula paths only after the replacement is validated against the existing output for the same inputs/dates.
9. No user-visible metric should be silently changed from “unavailable” to a plausible zero just because a source record is missing.
2. Target architecture and ownership
AppleHealthProvider ─┐
GarminHealthClient ───┼──> source adapters / SyncCoordinator
User entry workflows ┘             │
                                    ▼
                           L1 repositories / SQLite
                                    │
                                    ▼
                                L2Engine
                       (existing formula semantics)
                                    │
                                    ▼
                          L2Repository / queries
                     (typed, persisted read models)
                                    │
                                    ▼
                           ViewModels / Screens
HealthStore's target responsibility
- Manage or expose HealthKit authorization and source availability state.
- Support Apple Health queries/collection and hand records to the L1 persistence path; it should not be the owner of raw-data persistence if that responsibility is better encapsulated by AppleHealthProvider/L1Repository.
- Expose refresh/loading/error state where the UI needs it.
- During migration, it may temporarily act as a compatibility facade, but calculated fields must progressively become projections of L2 read models, not parallel provider calculations.
- It must not call Garmin APIs directly in the final architecture; Garmin collection belongs to GarminHealthClient and the sync coordinator.
- It must not own HealthScoreCalculator, sleep formulas, target formulas, or other business calculations once those are migrated.
L2Engine's target responsibility
- Load only persisted L1 records and explicitly declared user/profile/nutrition inputs.
- Invoke the existing authoritative formulas; do not introduce a second implementation of the same formula.
- Persist L2 results with stable metric keys, canonical units, period boundaries, source lineage, input record IDs where possible, calculation version, and calculation timestamp.
- Make processing repeatable/idempotent for the same inputs and period. Define how stale versions are replaced so repeated refreshes do not create duplicate authoritative rows.
L2Repository/query boundary
- Provide typed queries/read models for the screens and ViewModels.
- Query results from persisted L2, not from providers or live formula calculations.
- Preserve nil/availability and source metadata where relevant.
- Keep generic persistence operations separate from metric-specific read APIs; e.g. loadSleepSummary(for:), loadDailyActivity(for:), loadNutritionSummary(for:), loadHealthScore(for:) (names are proposed, not yet implemented).
3. Current state verified from the source snapshot
- Services/L2Engine.swift has a sleep processing entry point and writes sleep-v1 L2 rows for Apple Health and Garmin sleep inputs. It is not yet the general engine for all metric families.
- Services/L2Repository.swift currently exposes generic save(_:) and load(from:to:); metric-specific typed query methods are not present in the reviewed file.
- Services/HealthStore.swift still queries Apple Health, starts Garmin night-metric retrieval, persists some L1 records, fills UI-facing fields directly, applies Garmin fallback values, and calculates dailySnapshot/health score. It calls L2 sleep processing but does not use the readback as the authoritative UI value path.
- DashboardViewModel.refreshAllSources() calls HealthStore.refresh() and then separately calls GarminHealthClient.shared.refreshDashboardL1().
- DashboardView has .task and .refreshable refresh entry points; ContentView also starts a 28-day Apple Health backfill. Activity/detail screens invoke HealthStore.refresh() in additional locations.
- Current L2 sleep results are not yet proven formula-equivalent to the existing sleep calculator. Do not switch sleep UI to current sleep-v1 rows without parity checks.
- The existing formula library file is a source consolidation only. It must not be added alongside the original files as-is because that would duplicate declarations. The migration must move/rename implementations deliberately, not simply add the consolidated file.
4. Metric and formula inventory
This table is the current migration register. Status is Inventory / not migrated unless explicitly noted. The source inventory in UDC_Metric_Inventory_2026-10-18.md remains the detailed screen-level companion document.
Domain	Metrics/formulas	Existing source to reuse	Required inputs	Proposed L2 outputs / read model	Key parity risks
Sleep	Total sleep, deep/core/REM/unspecified, awake, time in bed, stage percentages, sleep efficiency, Prime Sleep, sleep status	Screens/Sleep/SleepMetricsCalculator.swift, SleepMetrics.swift, SleepStatusCalculator.swift; inspect overlap with Services/DataProviders/SleepDurationCalculator.swift	Persisted Apple sleep-analysis intervals; persisted Garmin sleep raw/daily JSON; local time zone/session boundaries; source metadata	SleepSummary + sleep.* records (canonical duration unit seconds; UI converts)	Category mapping; overlapping legacy general-session vs stage samples; session gap; duplicate sessions; Garmin Light vs Apple Core semantics; local 00:00–03:00 Prime Sleep window; time-zone/day boundary; zero/missing behavior
Night metrics	Night-average HR, resting HR, HRV, SpO₂, respiration; availability flags/source; optionally fields already modeled such as 7-day HRV, minimum SpO₂/respiration, wrist temperature, breathing disturbances	Existing HealthStore mapping/fallback logic and HealthKit/Garmin DTO normalizers; preserve actual existing rules after tracing	Persisted Apple Health samples and Garmin raw responses/daily records	NightMetricsSummary with values + availability + source/provenance	Resting HR is not night-average HR; Garmin fallback precedence; sample time window; missing values must stay unavailable
Activity	Steps, walking/running distance, active energy, resting energy, workout calories, daily movement calories, activity history, workouts, routes	ActivitiesData, existing AppleHealthProvider query/aggregation logic, HealthStore mappings	Persisted L1 step/energy/distance samples, workouts, route points	DailyActivitySummary, history series, workout/route projections	Existing date-window semantics; m→km; kcal units; active energy vs workout calorie double count; preserve workout/route detail
Body metrics	Latest weight, BMI, weight progress/lost/remaining, target progress	HealthCalculator; existing weight query and profile models	Persisted body-mass samples + explicit profile inputs (height, start/current/target weight, dates)	BodyMetricsSummary / WeightProgress	Latest eligible record and its date; profile-vs-measured weight; preserve current formula and target semantics
Nutrition inputs	Daily calories/macros, meal aggregation, meal history	PersistenceService nutrition reads and existing meal persistence/analysis models	Persisted meals/foods/analysis outputs and their timestamps	NutritionSummary / daily nutrient totals	Meal/food duplicate records; meal date/time and edited entries; preserve saved inputs
Nutrition targets	BMR, calorie target, protein/fat/carbohydrate/fiber targets	NutritionTargetCalculator.swift	Existing profile/activity/target inputs, explicitly versioned	NutritionTargets read model	Do not silently resolve fixed-vs-profile target conflicts; preserve exact formulas and rounding
Meal quality	Per-meal quality score and components	MealQualityCalculator.swift	Persisted meal nutrition/analysis inputs	Per-meal quality result or persisted analysis projection	Avoid scoring once in analysis service and again in UI/L2; preserve thresholds
Nutrition score	Daily nutrition score	NutritionScoreCalculator.swift	Daily persisted nutrition totals and applicable target outputs	NutritionScore	Scoring components/weights and missing-meal behavior
Liquids	Water amount; coffee/tea/soft drink/energy drink/alcohol totals and nutrition contributions; liquid score	LiquidNutritionCalculator.swift, LiquidsStore, PersistenceService, HealthScoreCalculator liquid scoring	User-entered liquid events, dates, catalog definitions, profile water goal	DailyLiquidsSummary, LiquidScore	Manual entries are not sensor L1; beverage nutrition/hydration factors; date rollover; do not equate all fluid with water
Health score	Overall score, domain scores (movement, sleep, liquids, nutrition), progress values	HealthScoreCalculator.swift; HealthCalculator.swift; Dashboard score composition	Authoritative L2 metric outputs + explicit profile targets	HealthScoreSummary with component scores and version	Multiple current call sites; preserve weights and scoring rules; avoid scoring missing data as zero unless existing formula explicitly does so
Energy balance	Intake, expenditure, balance, calorie progress	Existing HealthCalculator and Dashboard expressions	L2 nutrition intake + active/resting energy according to current existing composition	EnergyBalanceSummary	Preserve current sign convention (burned - intake where used); confirm exact total burn composition before migration
Coach needs / recommendation scoring	Water, movement, sleep, nutrition, recovery needs; recommendation score builder	WaterNeedCalculator, MovementNeedCalculator, SleepNeedCalculator, NutritionNeedCalculator, RecoveryNeedCalculator, RecommendationScoreBuilder	Existing coach context and authoritative L2 summaries	Coach context/need outputs, if currently displayed/consumed	Need calculators may be domain/business logic rather than metric formulas; trace all consumers before moving. Do not move message text, personality, or prioritization logic indiscriminately
Presentation-only	Labels, number formatting, colors, charts, progress ring drawing	View/UI code	Already computed values	No L2 metric	Keep visual transformations in UI; only business/health calculations move


5. Known source-level formula catalog
The following files were found in the reviewed archive. They are not all necessarily safe to move as a single block; inspect dependencies and call sites before relocation.
- Services/HealthScoreCalculator.swift
- Services/HealthCalculator.swift
- Screens/Sleep/SleepMetricsCalculator.swift
- Screens/Sleep/SleepStatusCalculator.swift
- Services/DataProviders/SleepDurationCalculator.swift
- Screens/Nutrition/NutritionTargetCalculator.swift
- Screens/Nutrition/NutritionScoreCalculator.swift
- Screens/Nutrition/MealQualityCalculator.swift
- Screens/Liquids/LiquidNutritionCalculator.swift
- Models/Coach/Context/NeedCalculator.swift
- Models/Coach/Context/WaterNeedCalculator.swift
- Models/Coach/Context/MovementNeedCalculator.swift
- Models/Coach/Context/SleepNeedCalculator.swift
- Models/Coach/Context/NutritionNeedCalculator.swift
- Models/Coach/Context/RecoveryNeedCalculator.swift
For each file, the migration worksheet must record: public types/functions; exact call sites; inputs and dependencies; whether it is a business formula, data normalization, or presentation helper; target L2 owner; parity test; removal condition. Do not delete a file solely because a same-named type appears in the consolidated formula library.
6. UI and consumer inventory (initial pass)
Dashboard
- Screens/Dashboard/DashboardView.swift
- Screens/Dashboard/DashboardViewModel.swift
- Values include steps, active/resting calories, energy balance, calorie intake, water, targets, sleep, weight, RHR/night metrics, health score, progress and ring inputs.
- Known duplicate calculations: DashboardViewModel invokes HealthScoreCalculator; HealthStore.dailySnapshot also calculates health score. One must become the authoritative L2 calculation; both call sites should eventually read the same persisted result.
Activity domain
- Screens/Activities/ActivitiesView.swift
- Screens/Activities/ActivitiesViewModel.swift
- Screens/Activities/StepsDetailView.swift
- Screens/Activities/ActiveCaloriesDetailView.swift
- Screens/Activities/RestingCaloriesDetailView.swift
- Screens/Activities/WorkoutDetailView.swift
- ActivitiesData.swift, ActivityRawData.swift, ActivityContext.swift are data/model dependencies and must be traced, not blindly moved to L2.
Sleep and night metrics
- Screens/Sleep/SleepDetailView.swift
- SleepQualityDetailView.swift, DeepSleepDetailView.swift, CoreSleepDetailView.swift, REMSleepDetailView.swift, AwakeDetailView.swift
- HRVDetailView.swift, SpO2DetailView.swift, RespiratoryRateDetailView.swift, SleepHeartRateDetailView.swift, NightMetricsView.swift
- The UI should query one day/night-specific read model and not independently recalculate stages/percentages/status.
Nutrition and liquids
- Screens/Nutrition/NutritionDetailView.swift, MealDetailView.swift, MealEntryView.swift, PhotoMealCaptureView.swift, VoiceMealCaptureView.swift and meal analysis services.
- Screens/Liquids/LiquidsDetailView.swift, WaterDetailView.swift, CoffeeDetailView.swift, TeaDetailView.swift, SoftDrinksDetailView.swift, EnergyDrinksDetailView.swift, AlcoholDetailView.swift, LiquidsStore.swift.
- Capture/edit/photo/voice analysis flows remain input workflows. The calculation and summary display path moves to L2; do not route user edits through read-only L2 APIs.
Other consumer groups to audit before closure
- Screens/Detail/MetricDetailView.swift
- Coach/AI components and context builders
- Settings/profile editors that write target inputs
- Historical-day selectors, charts and trends
- Any other View/ViewModel that reads HealthStore calculated properties or calls a calculator directly.
This UI list is a starting point, not a claim that every consumer has already been enumerated. A repository-wide call-site pass is a required gate before implementation completion.
7. L2 metric contract requirements
Every L2 output must define:
- Stable key: e.g. sleep.total_seconds, activity.steps, nutrition.calories, score.health.overall (examples only; existing key conventions should be reviewed before finalizing).
- Canonical unit: seconds for durations, kcal for energy, meters or kilometers consistently for distance, count for steps, explicit units for HR/HRV/SpO₂/respiration, and a defined scale for scores.
- Period: instant, selected day, sleep session/night, or rolling window; explicit periodStart/periodEnd semantics.
- Source/provenance: Apple Health, Garmin, app-entered, profile-derived, or combined; retain source metadata when fallback/selection is applied.
- Input lineage: L1 record IDs and explicit non-L1 input identifiers/version where possible.
- Calculation version: version changes when formula semantics change; repeated runs replace/resolve the same authoritative metric-period-version rather than append indistinguishable duplicates.
- Availability: missing vs zero; source availability and sample count where relevant.
- Time-zone/day boundary: explicit policy for local day and overnight sessions.
- Read API: typed query used by ViewModels; screen does not inspect raw L2 records or call formula functions.
- Freshness/recalculation: a new/updated L1 input marks the affected L2 period stale or schedules recomputation.
8. Migration waves and gates
Wave 0 — Blueprint and baseline (current)
Deliverables:
- Confirm architecture decisions (this document).
- Complete call-site inventory and exact screen → property → function trace.
- Establish representative baseline values for at least one normal sleep night, one day with activity, one day with meals/liquids, and one day with missing source data.
- Identify build/test environment and current branch/commit before code edits.
Exit gate: no implementation changes until the source-of-truth and migration sequence are clear enough to avoid parallel paths.
Wave 1 — L2 contracts and persistence behavior
- Review L2MetricRecord, L1Repository, L2Repository, and PersistenceService schema/upsert semantics.
- Decide typed read models and query methods.
- Add tests/fixtures around L2 record persistence, period lookup, version handling, duplicate replacement, missing values and readback.
- Keep existing UI path active.
Exit gate: L2 can persist and read a deterministic fixture with lineage and version metadata.
Wave 2 — Sleep vertical slice
- Reconcile SleepMetricsCalculator and SleepDurationCalculator responsibilities and their call sites before moving either.
- Port/reuse exact current sleep semantics over persisted L1; do not create a parallel new formula.
- Include total sleep, stages/unspecified, awake, time in bed, Prime Sleep, stage percentages, efficiency and sleep status where the existing UI uses them.
- Preserve Apple and Garmin source distinctions; define which source/session is authoritative when both exist, without adding an unapproved new blending rule.
- Persist L2, read it back through typed repository query, and compare old/new values for the same nights.
- Switch sleep ViewModels/screens to the L2 query only after parity passes; then remove the old active calculation path.
Exit gate: matching baseline values, no duplicate formula path, L2 readback is the displayed source, build/test passes in Xcode.
Wave 3 — Activity vertical slice
- Migrate steps, distance, active/resting energy, workout calories, movement calories, activity history, workouts and route projections.
- Confirm the existing total-energy/movement-calorie composition before changing it.
- Preserve date windows, unit conversions and workout detail.
Exit gate: daily and historical activity values match current outputs and no double count is introduced.
Wave 4 — Body and night metrics
- Migrate weight/latest eligible reading, RHR, night-average HR, HRV, SpO₂ and respiratory rate, plus any already-consumed extended night fields.
- Move source fallback/availability selection out of HealthStore and into a defined L2 normalization/query rule.
- Preserve source and availability metadata.
Exit gate: same source-selection results for representative days, with no direct provider-to-UI assignment.
Wave 5 — Nutrition and liquids
- Define persisted input contracts for meals/food items, liquid entries and profile inputs.
- Migrate target calculations, daily nutrition aggregation, meal quality, nutrition score, beverage nutrition contributions and liquid score.
- Keep entry/edit/photo/voice analysis as input workflows; save their outputs, then let L2 calculate daily summaries.
- Resolve fixed-vs-profile target conflicts by tracing current intended behavior and existing ADRs; do not silently pick a new target.
Exit gate: totals/targets/scores match existing formulas for the same saved inputs.
Wave 6 — Health Score, energy balance and Coach context
- Make HealthScoreCalculator and HealthCalculator formulas run in one L2 path.
- Remove direct score calculations from DashboardViewModel and HealthStore; they read one HealthScoreSummary.
- Move coach need formulas only where they represent metric/business calculations; keep copy/personality/presentation and orchestration concerns in their appropriate layers.
- Preserve the existing energy-balance sign convention and exact expenditure composition.
Exit gate: one authoritative score and balance result per period/version; screens and coach read the same outputs.
Wave 7 — Refresh orchestration and removal of legacy paths
- Introduce/finish one coordinator for source collection → L1 persistence → L2 processing → L2 readback/publication.
- Remove duplicate refresh entry points only after lifecycle/cancellation behavior is understood and tested.
- Stop HealthStore.refresh() from directly populating calculated fields from providers.
- Remove old calculator calls/imports only when repository-wide search proves no remaining consumer.
- Keep raw capture, permissions and user-edit operations intact.
Exit gate: one predictable refresh path; no duplicate source requests; all screens read L2-derived values; no dead or duplicate formula paths.
9. Required validation per migrated metric
- [ ] Formula source and all call sites documented.
- [ ] Input records are persisted before calculation.
- [ ] Existing formula behavior and thresholds preserved.
- [ ] Unit and period boundary explicitly defined.
- [ ] Source precedence and missing-data behavior preserved.
- [ ] L2 result persisted with input lineage and calculation version.
- [ ] Readback from L2Repository matches the saved result.
- [ ] UI reads the L2 query/read model, not provider/calculator directly.
- [ ] Old path is removed only after parity and repository-wide call-site search.
- [ ] Xcode build and relevant tests pass; device verification performed for HealthKit/Garmin-dependent flows.
10. Risks and open decisions
1. Target source conflicts: dashboard constants (10,000 steps, 2,500 energy, 8h sleep, 75kg weight) coexist with profile target fields. Trace intended behavior and related ADRs before choosing the authoritative input.
2. Sleep algorithm overlap: SleepMetricsCalculator and SleepDurationCalculator both exist. Determine whether one delegates to the other or represents separate semantics before consolidating.
3. Apple sleep sessions: current L2 grouping uses source groups and a four-hour gap; existing calculator semantics include category mapping, general-session fallback and stage reconciliation. They are not assumed equivalent.
4. Garmin sleep: Garmin Light and Apple Core must not be conflated without preserving source/type semantics.
5. L2 persistence: inspect whether current saveL2MetricRecords upserts or appends; define deterministic replacement and versioning before expanding metric families.
6. Refresh cancellation: current source review proves multiple refresh entry points and a cancelled task in logs, but not the exact cancellation initiator. Do not use Task.detached as a workaround without diagnosing lifecycle/cancellation.
7. Input data ownership: meals, liquids and profile goals are persisted application inputs, not sensor L1; declare the boundary so L2 can consume them reliably.
8. Historical day: all queries need selected-day semantics, not just “today”.
9. Build limitation: static archive review is not a substitute for Xcode/iOS SDK build and device tests. The Linux analysis environment cannot verify the full iOS app build.
11. Next concrete action
Start the source-level call-site pass against the current project snapshot. Produce a worksheet with one row per displayed metric and these columns:
Screen/View → ViewModel → displayed property → current source/property → calculator/function → raw/input store → L2 key/output → typed query → parity test → old-code removal gate.
Do not add L2FormulaLibrary.swift to the project yet. First use the worksheet to assign each formula a single target owner and determine the required L2 inputs/outputs. Then implement the typed L2 contract and start the sleep vertical slice.
12. Companion audits
- UDC_Metric_Inventory_2026-10-18.md — screen metric inventory.
- UDC_L1_L2_Migration_Audit.md — current-state architecture findings.
- UDC_Sync_Audit.md — refresh entry points and cancellation diagnostic notes.
- UDC_Sleep_L2_First_Pass.md — sleep L2 first-pass limitations and checks.

