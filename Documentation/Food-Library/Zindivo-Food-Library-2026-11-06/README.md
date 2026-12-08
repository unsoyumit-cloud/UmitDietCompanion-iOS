# Zindivo Food Library

Version: 2026.11.06.1 · 6 November 2026

## Contents

The self-contained library contains **271 foods**: 94 direct food references and 177 ingredient-based reference recipes. The application reads `ZindivoFoodLibrary.sqlite` from its bundle, offline and read-only. User meals and custom foods remain in their existing stores.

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

- 294 shipping-library checks passed: source facts, per-ingredient recipe calculations, missing nutrients, serving weights, source/schema privacy, uniqueness, required foods, SQL integrity and deterministic rebuild.
- 39 production Swift meal-flow checks passed: actual SQLite reader, JSON parity, Turkish search, portions, fiber, migration, save/load/delete, failure rollback, custom-food retention and energy refresh notifications.
- iPhone Debug build succeeded. The installed bundle's database hash matches the delivered database.
- The app was installed and launched on the connected iPhone. Interactive UI automation was not used for this release.

## Rebuild

Run `python3 Scripts/Nutrition/build_zindivo_library.py` from the project root. Inputs are public CC0 reference facts and original Zindivo recipe definitions; no personal history or network access is needed. `python3 Scripts/Validation/check_zindivo_library.py` verifies the generated database. The build-time USDA snapshot contains only the 124 food/ingredient records needed for this edition.

USDA source and license: https://fdc.nal.usda.gov/api-guide/
Official dataset downloads: https://fdc.nal.usda.gov/download-datasets/
