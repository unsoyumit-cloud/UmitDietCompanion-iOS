# Offline Nutrition entry

Nutrition now opens a local food-selection form. Breakfast starts with eggs, dairy and bread; lunch/dinner with soup, main dish, salad and dessert. Empty categories are optional. Selected foods survive changing the meal type. Add food searches all categories and supports Turkish spelling variants and selected aliases such as hıyar for salatalık. Custom foods use user-entered values per 100 g and persist locally.

The bundled catalog contains 169 QuickCalo foods. Ten beverage records are excluded because beverages are recorded through Liquids. Each food retains its source URL, native serving mass and per-100-g calories/macros. Only its documented serving unit and grams are offered; bowl-to-ml density or undocumented portions are not inferred. Fiber is absent from QuickCalo and remains unknown. Catalog attribution and the CC BY 4.0 link appear in selection and entry screens, and per-food attribution is retained in saved components.

Meal creation no longer calls the recognition/analysis server or consumes the AI quota. The Nutrition quota header and the legacy meal-detail AI retry action were removed. Older saved meals remain readable. Unreviewed personal history, documents and photos are not bundled as catalog entries.

Schema 15 rebuilds meal_analysis transactionally with nullable nutrient columns. Prior rows, component JSON, indexes and parent references are retained. New meal and analysis saves are atomic. Detail views preserve unknown fiber as an em dash, and the history summary labels incomplete fiber as unavailable. Existing daily L2 numeric totals remain sums of recorded values, not evidence that missing fiber is zero.

## Validation

- Device and simulator Debug builds succeeded.
- 34 production Swift catalog/persistence checks passed: matching, fractional/comma input, invalid amounts, portion conversion, multi-food sums, missing versus zero fiber, legacy migration, atomic rollback, readback, date/type retention, deletion and custom-food persistence.
- 33 source-data checks passed. Existing L2 SQLite regression checks also completed successfully.
- A copy of the device database migrated with all four meals and three analyses preserved exactly; integrity and foreign-key checks passed. The original device backup remains in /private/tmp/UDC-before-food-library.
- The simulator UI test compiled, but its runner failed to launch in CoreSimulator. It did not verify UI interactions. Direct launch of the real entry view through the Debug-only --nutrition-preview argument succeeded; a simulator screenshot was inspected for layout.
- Installed on the connected iPhone. Device launch was blocked by the phone's lock; on-device interactive verification remains pending unlock.

## Known scope

The current catalog is deliberately small. Unknown foods can be entered manually, including pepper and recipes missing from QuickCalo. No dressing is silently subtracted from a prepared salad recipe; extra oil is added as its own food. Partial historical estimates are kept outside production until reviewed. There is no automatic image recognition, free-text meal parsing or inferred portion conversion in this entry flow.
