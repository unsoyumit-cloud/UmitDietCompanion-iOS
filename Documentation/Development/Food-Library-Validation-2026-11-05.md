# Food library validation — 2026-11-05

The first validation pass checks the local source files, not an installed offline nutrition flow. No meal was added to the user's database, no AI query was sent, and no private source was bundled into the app.

## Results

- `python3 Scripts/Validation/check_food_catalog.py`: 33 checks passed.
- `python3 Scripts/Validation/check_l2_sqlite.py`: completed successfully, including existing nutrition edit/delete, local-day boundaries and energy-balance tests.
- QuickCalo: 179 records; per-serving calorie discrepancies are at most 2.5 kcal and macro discrepancies at most 0.5 g against rounded per-100-g values.
- The private import was opened read-only. Its 1,489 observations and 1,108 distinct food/portion estimate candidates retain source references. Duplicate records preserve normalized labels, portions and nutrition intervals. Source image hashes and same-document image associations passed validation.
- Only 13 historical observations have all of calories, protein, carbohydrate and fat. Two observations have numeric fiber. Unknown fiber remains NULL in the research database.
- No historical observation is approved for production use. Forty-six image links remain unconfirmed proximity associations.

## Arithmetic examples

These are explicit gram amounts used to test arithmetic, not measurements of the user's actual servings:

| Food | Example mass | Calculated energy |
| --- | ---: | ---: |
| Mercimek çorbası | 250 g | 160 kcal |
| Kadınbudu köfte | 140 g | 410.2 kcal |
| Mercimek köftesi | 120 g | 220.8 kcal |
| Karnıyarık | 315 g | 434.7 kcal |

The first three examples total 791 kcal. An unspecified amount of mashed potato was not assigned a weight or included in that total. The same scaling must apply to the macros when the offline flow is implemented.

## Integration finding

The current app does not yet load QuickCalo or the personal archive as a food catalog. `NutritionDetailView` opens the existing `MealEntryView`, whose save path calls the network analysis service.

`PersistenceService.saveMealAnalysis` replaces optional missing nutrition values with zero. `meal_analysis.fiber` is NOT NULL, and `loadMealAnalysis` reads it as a nonoptional SQLite double. QuickCalo has no fiber field. Importing it through this path would falsely present unknown fiber as zero. This is an integration blocker discovered by the pass, not a failing source-data integrity check.

Before device testing: preserve missing-nutrient information through storage and display, load the public catalog, add local search/portion calculation and saving, then test the actual save/reopen/edit/delete path without a network connection. Keep unreviewed personal records outside the bundled public catalog and retain QuickCalo attribution.
