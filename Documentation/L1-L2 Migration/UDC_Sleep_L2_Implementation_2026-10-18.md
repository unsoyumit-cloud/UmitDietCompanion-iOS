# Ümit Diet Companion — Sleep L2 Implementation Pass

Date: 2026-10-18

## Scope

This pass updates `UmitDietCompanion/Services/L2Engine.swift` only. It does not switch HealthStore or sleep views to L2 yet, and it does not delete the existing `SleepMetricsCalculator` path.

## What changed

- Apple Health L1 sleep samples are still read from SQLite via `L1Repository`.
- The Apple sleep aggregation now mirrors the existing `SleepMetricsCalculator` rules: source separation, session split after a gap greater than four hours, general-session duplicate check (60-second tolerance), general-session fallback, asleep-session start/end, and local-time 00:00–03:00 Prime Sleep overlap.
- The L2 engine now writes these Apple sleep metric keys using calculation version `sleep-v2`:
  - `sleep.total_seconds`
  - `sleep.deep_seconds`
  - `sleep.core_seconds`
  - `sleep.rem_seconds`
  - `sleep.awake_seconds`
  - `sleep.unspecified_seconds`
  - `sleep.time_in_bed_seconds`
  - `sleep.prime_seconds`
  - `sleep.efficiency_percent`
- Each record retains source, input L1 record IDs, measurement period, calculation version, and a small formula marker in metadata.
- Garmin sleep decoding remains on the existing `sleep-v1` implementation for this pass. It is intentionally not changed until its session/date semantics are compared separately.

## Validation performed

- `swiftc -frontend -parse Services/L2Engine.swift` completed without syntax errors.
- The supplied 2026-10-18 log contains an Apple Health example with approximately 427.8 minutes of asleep stages, 7 minutes awake, 434.8 minutes time in bed, 98.39% efficiency, and 1.1147 hours of Prime Sleep. These values are the parity targets for the persisted L1 session represented in that log.
- A full Xcode/iOS build was not run in this environment. Run a build and verify SQLite L2 readback on the Mac before treating this patch as merged.

## Deliberately not done yet

- No HealthStore/UI read path was switched to L2.
- No old calculation path was removed.
- No claim of runtime parity has been made; next step is to compare current calculator outputs with persisted `sleep-v2` values on the same session, then migrate the UI read path.
