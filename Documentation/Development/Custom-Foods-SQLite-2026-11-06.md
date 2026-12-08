# Custom food persistence and general-library import

Custom foods now persist in SQLite schema 16. The old preference key migrates atomically and idempotently. The source is cleared only after successful readback. Save failure leaves in-memory food lists unchanged. Legacy retry cannot overwrite newer stored values. Failed legacy import retains both the preference and already committed custom foods.

The exported custom-food JSON is scoped to food records only; preferences, credentials and account settings are not exported. One existing device record (Altınbaşak Light) migrated successfully and was imported into the bundled general library with a new content-derived ID and explicit user-provided provenance. Its numeric values were preserved; variant/label verification is not claimed. Personal and promoted versions are merged by food identity/nutrients with unknown fiber distinct from zero. Personal UUIDs remain local.

Validation: 54 production Swift/SQLite meal and custom-food checks, 295 library data checks, successful iPhone build. Covered migration rollback, retained legacy source, non-overwrite, deduplication with the actual bundled library, known-zero/unknown fiber, save/reopen, custom save failure, meal rollback and energy invalidation. Existing private source data remain under ignored LocalData.
