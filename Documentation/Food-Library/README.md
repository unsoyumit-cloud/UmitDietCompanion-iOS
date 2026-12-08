# Zindivo Food Library

Version: 2026.12.08.1 · 8 December 2026

## Contents

The self-contained library contains **393 foods**: 119 source-food references (117 USDA, 2 CoFID), 262 original reference recipe models, 7 explicitly declared substitutes, 4 named manufacturer-label products and 1 user-provided food reference. The application reads `ZindivoFoodLibrary.sqlite` from its bundle, offline and read-only. Existing meal history and custom foods remain in their current stores.

The package includes the SQLite database, a human-inspectable JSON export, source/license notes and version/checksum metadata. The SQLite database includes ingredients, their USDA IDs and source nutrient facts, recipe quantities, assumed finished weights and search aliases. All nutrient values are per 100 g of edible food; `per_gram` exposes per-gram values. There is no implicit gram/milliliter conversion. Drinks remain in Liquids.

## Source and method

Direct food and ingredient facts were independently selected from USDA FoodData Central, SR Legacy April 2018 (CC0 public domain). Turkish display names, categories, aliases, food selection and recipe models are maintained by Zindivo. No QuickCalo nutrition rows or redistribution-unverified web tables are shipped. Existing saved meals retain the original values/source captured when they were recorded.

Recipe calculations sum nutrient amounts of the specified ingredient weights and divide by the explicitly assumed finished edible weight. Added oil is retained unless an oil-free variant is selected. These are **reference estimates**, not laboratory results or reconstructions of a household's exact recipe. Cooking/ingredient differences and portion size can change the result. Where a reference ingredient is a proxy, the display name and/or reference notes identify it (for example, ricotta as a lor reference). Missing fiber stays NULL, not zero.

Default bowl/plate/piece weights are estimates. The direct USDA egg and green-olive portions use 50 g per large egg and 2.7 g per reference olive. Users can enter actual grams for their portions.

## Review of the remaining 259 historical rows

Every one has a recorded private review decision:

| Outcome | Rows |
|---|---:|
| Named food/preparation reference identified | 21 |
| Reference variant identified, exact historical composition unconfirmed | 27 |
| Specific preparation found in surrounding source context | 13 |
| Drinks/alcohol: Liquids scope | 45 |
| Commentary/incomplete non-food fragments excluded | 23 |
| Invalid evidence: daily total mistaken for food nutrition | 1 |
| Insufficient product/recipe/preparation details | 129 |

The 129 insufficient-detail rows are not 129 distinct missing foods. Repeated labels include “salata”, “peynir”, “pilav” and “tavuk”. They were reviewed but **not verified as exact meals**. No generic invented nutrition was assigned to them. The app offers specific food/recipe alternatives and custom food entry instead. Personal source text, observation IDs, dates and review evidence remain local under ignored `LocalData/PersonelDiet/Research/`; they are absent from this package and the app bundle. Historical nutrition rows were not rewritten.

## Validation

- 295 shipping-library checks passed: source facts, per-ingredient recipe calculations, missing nutrients, serving weights, source/schema privacy, uniqueness, required foods, SQL integrity and deterministic rebuild.
- 54 production Swift meal-flow checks passed: actual SQLite reader, JSON parity, Turkish search, portions, fiber, migration, save/load/delete, failure rollback, custom-food retention and energy refresh notifications.
- iPhone Debug build succeeded. The installed bundle's database hash matches the delivered database.
- The app was installed and launched on the connected iPhone. Interactive UI automation was not used for this release.

## Rebuild

Run `python3 Scripts/Nutrition/build_zindivo_library.py` from the project root. Inputs are public CC0 reference facts and original Zindivo recipe definitions; no personal history or network access is needed. `python3 Scripts/Validation/check_zindivo_library.py` verifies the generated database. The build-time USDA snapshot contains only the 124 food/ingredient records needed for this edition.

USDA source and license: https://fdc.nal.usda.gov/api-guide/
Official dataset downloads: https://fdc.nal.usda.gov/download-datasets/

## Custom foods — version 2026.11.06.4

Custom foods are saved in the user database `custom_foods` table (schema 16), not in preferences. Existing `zindivo.customFoods.v1` records migrate atomically; the preference is removed only after committed import and successful readback. Repeated migration cannot duplicate or overwrite newer records. Failed imports retain the legacy source and existing committed records. Unknown fiber remains NULL.

The connected device contained one custom record, **Altınbaşak Light**. Its supplied per-100-g values (377 kcal, 10 g protein, 63 g carbohydrate, 11 g fat, 8.1 g fiber) were preserved and incorporated into the general catalog as `user_provided`, not a verified package label. The exact product variant was not independently confirmed. The general reference has no device/account/creator identifier and no false USDA source citation. A matching personal copy takes precedence in the list, so this phone sees one entry.

The app produces `Library/Application Support/UmitDietCompanion/CustomFoods-export.json`, containing only custom food records. The whole preferences file is never needed. Future custom foods save automatically to that phone's SQLite database. Incorporation into other users' bundled catalogs is an explicit reviewed library update, not automatic cloud synchronization.

## First everyday-food expansion — 2026.11.06.4

29 foods were selected directly from the official SR Legacy archive, verified by archive checksum and exact nutrient IDs (1008 kcal, 1003 protein, 1005 carbohydrate, 1004 fat, 1079 fiber). The retained USDA source snapshot now has 153 records including recipe ingredients. Four named Pınar products were checked against their manufacturer webpages on 6 November 2026. Label facts are attributed to their manufacturer and are not represented as USDA/CC0 data. Fiber is undeclared on these four pages and remains NULL. All additions use grams; no new generic piece weights were invented. See `EverydayFoodExpansion.json` and `ManufacturerFoodReferences.json` in `Scripts/Nutrition`.

The new package is `Zindivo-Food-Library-2026.11.06.4.zip`; older dated packages are historical snapshots. Existing meal records and all 273 previous catalog nutrient/portion definitions are unchanged. Unsafe aliases linking erişte to arpa şehriye, tulum salad to feta salad, and dil/çeçil/tel cheese to mozzarella were removed. The 50-g recipe-piece defaults remain a separately tracked task.

## Turkish coverage and full-catalog review — 2026.12.08.1

All 306 earlier IDs remain available. The update adds 85 Turkish-focused cooked-dish reference models and two source-specific red-lentil foods. There are now 31 soups, 45 salads/mezze, 144 main dishes, 32 breads/pastries, 23 desserts, 12 egg dishes, 55 produce foods and 51 other supporting foods. Categories describe search placement; they are not laboratory food classes.

The complete record-level review is in `Audit/Library-Review-2026-12-08.json` (machine-readable) and `.txt` (readable). It distinguishes numeric/source lineage checks from independent nutritional validation. 56 old records changed name/category/method/portion or nutrient fields; all other old records received review metadata. This is not a claim that 393 foods were independently measured or dietitian-certified.

Corrected cashew butter incorrectly labeled peanut butter, boiled eggplant incorrectly labeled roasted, and several Turkish product substitutes presented as direct exact references. Russian salad now uses the existing actual mayonnaise reference instead of an egg/oil approximation. Removed universal 50 g piece defaults from bread/pastry/dessert reference recipes; users can enter measured grams. Soup/plate serving estimates remain explicitly identified.

Mercimek soup, ezogelin and mercimek köftesi now use the CoFID 2021 red split lentil ingredient rather than generic whole cooked lentils. For example, the standard modeled mercimek soup changes from 68.32 to 63.42 kcal and from 3.202 to 2.642 g fibre per 100 g. This remains a composition/yield estimate, not a measured bowl. CoFID carbohydrate conventions differ from USDA; these recipes disclose their mixed-source basis.

CoFID attribution: Public Health England, McCance and Widdowson's Composition of Foods Integrated Dataset 2021. Contains public sector information licensed under the Open Government Licence v3.0. Official source: https://www.gov.uk/government/publications/composition-of-foods-integrated-dataset-cofid . The retained two-row extract includes workbook SHA256, sheet, row, sample description and original nutrient convention. The original workbook is not shipped. `extract_cofid_references.py` reproduces this extract from the official workbook.

TurKomp was researched but not imported: its commercial software use requires a separate arrangement. The health-ministry meal guide and Turkish Ministry of Culture recipe pages informed cuisine coverage, not nutrient values or claimed measured yields. New models are explicitly original estimates, not transcribed official standard recipes. Three recipe pairs share an approximate composition; the audit lists them instead of claiming independent measured precision.

Verification: `check_zindivo_library.py` recomputes every recipe, checks every direct record against its retained source extract, validates units/unknown values and confirms a reproducible bundle. `check_catalog_flow.py` exercises the production Swift decoder, portion arithmetic, meal editing and persistence using isolated SQLite.
