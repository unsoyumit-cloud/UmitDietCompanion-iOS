#!/usr/bin/env python3
"""Read-only checks for the public catalog and an optional private diet import.

Run from the Xcode repository root. Does not call a nutrition server, change
the user's database, or treat unreviewed historical estimates as approved data.
"""
import argparse
import csv
import hashlib
import json
import math
import sqlite3
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--personal-db", type=Path, default=ROOT / "LocalData/PersonelDiet/Zindivo-Diet-History.sqlite")
args = parser.parse_args()
passed = 0
def check(label, ok):
    global passed
    if not ok:
        raise AssertionError(label)
    passed += 1
    print("PASS", label)

path = ROOT / "Documentation/Research/QuickCalo/quickcalo-2026-11-05.csv"
with path.open(encoding="utf-8-sig", newline="") as f:
    rows = list(csv.DictReader(f))
required = ["yiyecek", "porsiyon", "gram", "kcal", "protein_g", "karbonhidrat_g", "yag_g",
            "kcal_100g", "protein_100g", "karbonhidrat_100g", "yag_100g", "yontem", "kaynak", "url"]
check("QuickCalo: all expected nutrition and source fields exist", bool(rows) and all(k in rows[0] for k in required))
check("QuickCalo: 179 source rows", len(rows) == 179)
check("QuickCalo: required fields are populated", all(r[k].strip() for r in rows for k in required))
check("QuickCalo: names do not repeat", len({r["yiyecek"].casefold() for r in rows}) == len(rows))
numbers = required[2:11]
check("QuickCalo: finite nonnegative nutrition", all(math.isfinite(float(r[k])) and float(r[k]) >= 0 for r in rows for k in numbers))
check("QuickCalo: positive portion weights", all(float(r["gram"]) > 0 for r in rows))
check("QuickCalo: source types and coverage", Counter(r["yontem"] for r in rows) == {"tarif hesabı":118,"kayıt":61})
check("QuickCalo: USDA IDs are present for direct records", all(r["fdc_id"] for r in rows if r["yontem"] == "kayıt"))
check("QuickCalo: missing fiber is detectable, not a supplied zero", "fiber_100g" not in rows[0] and "lif_100g" not in rows[0])
check("QuickCalo: portion calories reconcile within rounding",
      all(abs(float(r["kcal"]) - float(r["kcal_100g"]) * float(r["gram"]) / 100) <= 2.500001 for r in rows))
for serving, base in [("protein_g","protein_100g"),("karbonhidrat_g","karbonhidrat_100g"),("yag_g","yag_100g")]:
    check("QuickCalo: portion " + serving + " reconciles within rounding",
          all(abs(float(r[serving]) - float(r[base])*float(r["gram"])/100) <= .500001 for r in rows))
# Known published examples independently pin arithmetic to canonical per-100-g data.
by_name = {r["yiyecek"]: r for r in rows}
for name, grams, expected in [("Mercimek çorbası",250,160),("Kadınbudu köfte",140,410.2),
                              ("Mercimek köftesi",120,220.8),("Karnıyarık",315,434.7)]:
    actual = float(by_name[name]["kcal_100g"]) * grams / 100
    check("Portion example: " + name, math.isclose(actual,expected,abs_tol=1e-8))
meal = sum(float(by_name[name]["kcal_100g"]) * grams / 100 for name, grams in [
    ("Kadınbudu köfte",140),("Mercimek çorbası",250),("Mercimek köftesi",120)])
check("Multi-food example: three known portions = 791 kcal", math.isclose(meal,791,abs_tol=1e-8))
print("INFO This is three explicit gram portions; no estimate for half a handful of mash was added.")

if args.personal_db.exists():
    db = sqlite3.connect(args.personal_db.resolve().as_uri() + "?mode=ro", uri=True)
    db.row_factory = sqlite3.Row
    check("Personal archive: SQLite integrity", db.execute("PRAGMA integrity_check").fetchone()[0] == "ok")
    check("Personal archive: foreign keys", not db.execute("PRAGMA foreign_key_check").fetchall())
    check("Personal archive: three source documents", db.execute("SELECT count(*) FROM documents").fetchone()[0] == 3)
    check("Personal archive: finite valid nutrient intervals",
          all(math.isfinite(r[0]) and math.isfinite(r[1]) and 0<=r[0]<=r[1]
              for r in db.execute("SELECT min_value,max_value FROM nutrients")))
    check("Personal archive: all records retain source evidence",
          db.execute("SELECT count(*) FROM observations WHERE evidence IS NULL OR length(trim(evidence))=0").fetchone()[0] == 0)
    duplicates_ok = True
    for a in db.execute("SELECT * FROM observations WHERE duplicate_of IS NOT NULL").fetchall():
        b = db.execute("SELECT * FROM observations WHERE id=?",(a["duplicate_of"],)).fetchone()
        a_values = [tuple(r) for r in db.execute("SELECT nutrient,min_value,max_value,unit,qualifier FROM nutrients WHERE observation_id=? ORDER BY nutrient",(a["id"],))]
        b_values = [tuple(r) for r in db.execute("SELECT nutrient,min_value,max_value,unit,qualifier FROM nutrients WHERE observation_id=? ORDER BY nutrient",(b["id"],))]
        duplicates_ok &= a["name"].casefold()==b["name"].casefold() and a["portion"].casefold()==b["portion"].casefold() and a["basis"]==b["basis"] and a_values==b_values
    check("Personal archive: duplicate references preserve normalized names, portions and nutrient values", duplicates_ok)
    check("Personal archive: no duplicate IDs in candidate view",
          db.execute("SELECT count(*) FROM food_candidates WHERE duplicate_of IS NOT NULL").fetchone()[0] == 0)
    check("Personal archive: totals and meals are excluded from food candidates",
          db.execute("SELECT count(*) FROM food_candidates WHERE kind!='food_candidate'").fetchone()[0] == 0)
    check("Personal archive: unreviewed records are not approved",
          db.execute("SELECT count(*) FROM approved_foods").fetchone()[0] == 0)
    check("Personal archive: unknown fiber remains NULL",
          db.execute("""SELECT count(*) FROM nutrition_table v WHERE v.fiber_min IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM nutrients n WHERE n.observation_id=v.id AND n.nutrient='fiber')""").fetchone()[0] == 0)
    check("Personal archive: source image bytes are intact",
          all((args.personal_db.parent/r["filename"]).exists()
              and hashlib.sha256((args.personal_db.parent/r["filename"]).read_bytes()).hexdigest()==r["sha256"]
              for r in db.execute("SELECT filename,sha256 FROM images")))
    check("Personal archive: image links stay within source document",
          db.execute("""SELECT count(*) FROM observation_images l
              JOIN observations o ON o.id=l.observation_id JOIN images i ON i.id=l.image_id
              WHERE o.document_id!=i.document_id""").fetchone()[0] == 0)
    check("Personal archive: proximity links are not confirmed matches",
          db.execute("SELECT count(*) FROM observation_images WHERE match_status!='proximity_only_unconfirmed'").fetchone()[0] == 0)
    for name, kcal, protein in [("120 g ızgara tavuk",180,25),("Yoğurt (100 g kabul edelim)",60,6)]:
        r = db.execute("SELECT * FROM nutrition_table WHERE name=?",(name,)).fetchone()
        check("Historical source example: "+name, r is not None and r["kcal_min"]==kcal and r["protein_min"]==protein and r["fiber_min"] is None)
    summary = {
        "observations":db.execute("SELECT count(*) FROM observations").fetchone()[0],
        "food_portion_candidates":db.execute("SELECT count(*) FROM food_candidates").fetchone()[0],
        "complete_calorie_and_macro_rows":db.execute("""SELECT count(*) FROM nutrition_table WHERE kcal_min IS NOT NULL
            AND protein_min IS NOT NULL AND carb_min IS NOT NULL AND fat_min IS NOT NULL""").fetchone()[0],
        "known_fiber_rows":db.execute("SELECT count(*) FROM nutrition_table WHERE fiber_min IS NOT NULL").fetchone()[0],
        "unconfirmed_photo_links":db.execute("SELECT count(*) FROM observation_images").fetchone()[0]
    }
    print("COVERAGE",json.dumps(summary))
else:
    print("SKIP private archive not present; public catalog checks still ran")

print(f"RESULT {passed} passed")

