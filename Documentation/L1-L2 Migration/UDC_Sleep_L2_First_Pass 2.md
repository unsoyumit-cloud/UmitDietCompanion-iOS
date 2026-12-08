# Ümit Diet Companion — Sleep → L2 First-Pass Implementation Map

Source: `Archive(4).zip`, reviewed statically on 2026-10-18. No source files changed in this pass.

## Goal
Move the existing sleep calculations into the L1-backed L2 calculation path, then make HealthStore/UI read the persisted L2 result. Preserve existing formulas and behavior; do not introduce a second competing formula implementation.

## Current live path

1. `Services/Providers/AppleHealthProvider.swift`
   - `fetchDailyMetrics(for:)` calls `HealthKitService.getLastNightSleepMetrics(for:)`.
   - It maps `SleepMetrics` into `DailyHealthMetrics`: total sleep, Prime Sleep, stage durations, awake time, time in bed, stage percentages, sleep efficiency.
2. `Services/HealthKitService.swift`
   - `getLastNightSleepMetrics` obtains sleep samples and actual sleep session start/end, then calls `SleepMetricsCalculator.calculate(from:sleepStart:sleepEnd:)`.
3. `Screens/Sleep/SleepMetricsCalculator.swift` + `Screens/Sleep/SleepMetrics.swift`
   - Existing formulas include stage duration aggregation, duplicate general-session handling, fallback for unspecified sleep, Prime Sleep overlap with local 00:00–03:00, time-in-bed, stage percentages and sleep efficiency.
4. `Services/HealthStore.swift`
   - `refresh()` copies those provider-produced values into UI-facing properties (`sleepHours`, `primeSleepHours`, `deepSleep`, `coreSleep`, `remSleep`, `awakeTime`, `timeInBed`, stage percentages, `sleepEfficiency`).
   - Later in the same refresh it invokes `L2Engine().processSleep(for:)`, but does not read the returned/persisted L2 records to populate those properties.
5. `Services/L2Engine.swift`
   - Reads persisted Apple Health sleep samples and Garmin sleep JSON from L1 repositories.
   - Persists `sleep.total_seconds`, `sleep.deep_seconds`, `sleep.core_seconds`, `sleep.rem_seconds`, `sleep.awake_seconds`, `sleep.unspecified_seconds`, and Garmin `sleep.light_seconds` when present.
   - Uses `calculationVersion = "sleep-v1"`.
   - Does not currently persist all UI sleep metrics (Prime Sleep, time in bed, stage percentages, sleep efficiency), and its current session/source grouping and interval summation are not proven equivalent to `SleepMetricsCalculator`.
6. `Services/L2Repository.swift` / `PersistenceService.loadL2MetricRecords`
   - Can save and read persisted L2 metric records, but there is no typed sleep query/read model yet.

## Existing formulas that must be preserved

From `SleepMetrics.swift` and `SleepMetricsCalculator.swift`:

- `totalSleep = deepSleep + coreSleep + remSleep + unspecifiedSleep`
- `timeInBed = totalSleep + awakeTime`
- `deepPercentage = deepSleep / totalSleep * 100` (0 when totalSleep <= 0)
- `corePercentage = coreSleep / totalSleep * 100` (0 when totalSleep <= 0)
- `remPercentage = remSleep / totalSleep * 100` (0 when totalSleep <= 0)
- `sleepEfficiency = totalSleep / timeInBed * 100` (0 when timeInBed <= 0)
- Prime Sleep is overlap of the resolved sleep session interval with each local-time 00:00–03:00 window, not the sum of Deep/Core/REM samples.
- When stage samples exist and a general sleep session duplicates the stage session within 60 seconds, the general session is ignored.
- When no stage samples exist, general sleep session duration is used as the unspecified-sleep fallback.
- The current HealthKit implementation supplies the actual sleep session start/end when available.

These are the established formula semantics; this document does not propose changing them.

## First migration boundary

### L1 input
`ActivityRawSample` rows with `metricType == "HKCategoryTypeIdentifierSleepAnalysis"`, retaining source IDs, values, start/end times and source metadata. Garmin input is the already-persisted raw sleep JSON/daily records.

### L2 output contract needed
Keep existing metric-key naming where compatible and add missing outputs without changing their formula:

- `sleep.total_seconds`
- `sleep.deep_seconds`
- `sleep.core_seconds`
- `sleep.rem_seconds`
- `sleep.unspecified_seconds`
- `sleep.awake_seconds`
- `sleep.time_in_bed_seconds`
- `sleep.prime_seconds`
- `sleep.deep_percentage`
- `sleep.core_percentage`
- `sleep.rem_percentage`
- `sleep.efficiency_percentage`

Each record should retain calculation version, period boundaries, source and L1 input IDs. Before switching UI reads, establish how mixed/multiple source records are selected so the L2 result matches the current HealthKit selection behavior. Garmin source fallback for nightly HRV/SpO2/respiration is a separate migration slice; it should not be silently mixed into sleep-duration metrics.

## Blocking parity issues before switching screens

1. Current L2 `calculateAppleSleep` groups by source and overnight sessions, then sums interval durations. Existing `SleepMetricsCalculator` works across the sample set and has explicit duplicate-general-session logic. These are not proven equivalent.
2. Current L2 sleep engine doesn't calculate Prime Sleep, time-in-bed, percentages or sleep efficiency.
3. Current L2 writes multiple source-specific results. The UI needs a deterministic selected-night/source read policy; blindly summing every L2 row would double-count Apple Watch/iPhone/Garmin samples.
4. `HealthStore.refresh()` currently runs `processSleep` after it has already populated UI properties from `DailyHealthMetrics`; therefore L2 is not yet the source of displayed sleep values.

## Safe implementation order

1. Add a typed L2 sleep read model/query over persisted `L2MetricRecord` values.
2. Port the existing sleep formula semantics to operate only on persisted `ActivityRawSample` L1 inputs. Do not call HealthKit/Garmin from the calculation engine.
3. Persist all current sleep outputs and source/input lineage in L2.
4. Add a diagnostic parity report comparing existing provider-produced `SleepMetrics` to L2 results for the same selected night, without making the old result a second production path.
5. After parity is verified on representative nights, switch `HealthStore` sleep properties to L2 query results and remove the old provider-to-UI calculation path.
6. Then remove obsolete calculation code/imports only when no remaining caller uses it.

## Validation status

Static source review only. No Swift edits or Xcode build have been performed in this first pass. Do not treat the migration as complete until the parity checks pass on device with real persisted L1 data.
