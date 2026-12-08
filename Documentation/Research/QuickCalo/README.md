# QuickCalo dataset assessment — 2026-11-05

Decision: suitable as a small, offline starter catalog of estimated nutrition values, subject to attribution and source-quality labels. Not a laboratory-validated Turkish food database. No production integration performed.

## Source and license

- Download: https://quickcalo.app/kalori/kalori-tablosu.csv
- Publisher: https://quickcalo.app/kalori/
- Publisher labels the CSV CC BY 4.0. Preserve QuickCalo attribution, source URL, retrieval date, license link and modification notice when imported. License: https://creativecommons.org/licenses/by/4.0/
- SHA-256: 05d5aa0e1fbb4630f39575c9e0525752b3e299869cf91c9a6c80ad9f27f64cd2

## Whole-file checks

- 179 records: 118 recipe calculations, 61 direct USDA records.
- 15 fields including per-serving and per-100-g calories/protein/carbohydrate/fat, portion mass, method, source, FDC ID and URL.
- No blank required nutrition/name/source/URL fields. No duplicate case-folded names.
- All nutrition fields parse as finite non-negative numbers; portion masses are positive.
- All 61 direct records have an FDC ID; 118 recipe rows have no single FDC ID, as expected.
- Portion calories agree with per-100-g calories within 6 kcal or 3%; macro portions agree within 1 g or 5%. These tolerances allow publisher rounding, not measurement accuracy.
- No 4/4/9 macro-energy discrepancies above max(20 kcal/100 g, 20%). This is a screening check, not independent nutritional validation.

## Sample recipe arithmetic

| Food | Published ingredient kcal sum | Cooked mass g | Recomputed kcal/100 g | CSV kcal/100 g |
| --- | ---: | ---: | ---: | ---: |
| Mercimek çorbası | 1468 | 2300 | 63.83 | 64 |
| Mercimek köftesi | 2212 | 1200 | 184.33 | 184 |
| Kadınbudu köfte | 2493 | 850 | 293.29 | 293 |
| Karnıyarık | 2623 | 1900 | 138.05 | 138 |

Ingredient values above are the publisher's rounded figures; water is treated as zero kcal. Individual USDA ingredient identities/values have not been independently revalidated.

Sample pages: https://quickcalo.app/kalori/mercimek-corbasi/ ; https://quickcalo.app/kalori/mercimek-koftesi/ ; https://quickcalo.app/kalori/kadinbudu-kofte/ ; https://quickcalo.app/kalori/karniyarik/

## Issues and implementation requirements

- Mercimek çorbası page states raw total 2625 g, but listed ingredients sum to 2725 g. Its calorie calculation still agrees with its stated cooked mass. Do not import raw-total metadata uncritically.
- Portions and cooking yields/oil absorption are assumptions. Allow gram edits; label recipe estimates and distinguish cooking variants.
- CSV has one serving per food; additional serving/cooking variants on detail pages are not included in this export.
- No fiber, sugar, sodium, vitamins or minerals in the CSV. Missing nutrients must remain unknown, not zero.
- Turkish names only; English UI requires curated English display names while preserving Turkish search aliases.
- Compute servings from canonical per-100-g values to avoid mixing differently rounded columns. Retain unmodified source snapshot for traceability.
- Small starter catalog; personal foods/recipes and manual nutrition entry remain necessary.
