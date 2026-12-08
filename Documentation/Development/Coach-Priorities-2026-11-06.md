# Coach priorities

Offline, deterministic coaching now assesses heart, recovery, sleep, liquids, nutrition, energy, activity and weight. Dashboard selects the highest-ranked assessment; tapping the insight opens every domain in ranked order. Domain detail screens use the same engine.

Ordering: a resting-heart rise versus at least three distinct prior days from the same source comes first, then low measured recovery or very short sleep, then measured goal gaps paced to the time of day. Missing records are distinct from measured shortfalls; domain ordering breaks ties only. Recovery suppresses step chasing; nighttime encourages winding down. Thresholds are product heuristics, not clinical diagnoses. Weight distance from target is never interpreted as weight gain. Nutrition and energy comments remain provisional without full records; drink calories are flagged separately because the existing energy ring uses meal intake.

The adapter reads existing L2 rows and local meals only. Running metrics require current-day records updated within six hours matching the displayed value and selected device. Heart references exclude today, deduplicate days, and isolate source bundle plus source name. Missing Body Battery does not trigger a fabricated estimate. No AI requests or memory writes occur during rendering.

Validation: compile and run `CoachPriorityChecks.swift` with production `CoachPriorityEngine.swift`. Covers eight-domain coverage, competing priorities, recovery override, nighttime/morning pacing, missing versus measured zero, partial meals, deterministic ranking, same-source references and distinct-day minimum. Physical-device Debug build succeeds. On-device visual review remains manual.
