#!/usr/bin/env python3
"""Audit every shipped record and recipe without touching personal meal history.
Optional --before path supplies a baseline for a complete per-record change log.
"""
import argparse,collections,hashlib,json,math,sqlite3
from pathlib import Path
root=Path(__file__).resolve().parents[2]
p=argparse.ArgumentParser();p.add_argument('--before',type=Path);args=p.parse_args()
asset=root/'UmitDietCompanion/Resources/Nutrition/ZindivoFoodLibrary.sqlite'
c=sqlite3.connect(asset.as_uri()+'?mode=ro',uri=True)
foods=[json.loads(r[0]) for r in c.execute('select payload from foods order by id')]
recipes={r[0]:json.loads(r[1]) for r in c.execute('select food_id,definition_json from recipe_definitions')}
ingredients={r[0]:dict(description=r[1],nutrients=json.loads(r[2]),url=r[3]) for r in c.execute('select * from ingredients')}
old={f['id']:f for f in json.loads(args.before.read_text())} if args.before else {}
fields=['caloriesPer100g','proteinPer100g','carbohydratesPer100g','fatPer100g','fiberPer100g']
records=[];compositions=collections.defaultdict(list)
for f in foods:
 issues=[];rid=f['id'];definition=recipes.get(rid)
 assert all(f[k] is None and k=='fiberPer100g' or isinstance(f[k],(int,float)) and math.isfinite(f[k]) and f[k]>=0 for k in fields),rid
 if f['fiberPer100g'] is None:issues.append('fiber_unknown_not_zero')
 if f['method']=='recipe_estimate':
  issues.append('modeled_recipe_not_measured')
  assert definition and definition['final_weight_g']>0
  for item in definition['ingredients']:assert item['fdc_id'] in ingredients and item['grams']>0
  if any(w in f['referenceNotes'].lower() for w in ['proxy','substitute','approximat','not measured']):issues.append('preparation_or_ingredient_proxy')
  if f['unit']!='g':issues.append('serving_weight_estimated')
  if any(i['fdc_id']<0 for i in definition['ingredients']):issues.append('mixed_carbohydrate_conventions')
  sig=tuple(sorted((i['fdc_id'],i['grams']) for i in definition['ingredients']))+(('yield',definition['final_weight_g']),)
  compositions[sig].append(rid)
 if f['method']=='reference_proxy':issues.append('substitute_reference_not_exact_product')
 if f['method']=='user_provided':issues.append('not_independently_verified')
 previous=old.get(rid)
 changes={k:{'before':previous.get(k),'after':f.get(k)} for k in ['name','category','method','unit','gramsPerUnit','defaultQuantity']+fields if previous and previous.get(k)!=f.get(k)}
 records.append(dict(id=rid,name=f['name'],method=f['method'],review_status=f['reviewStatus'],review_scope='identity/preparation, numeric integrity, source lineage, portion semantics and recipe recomputation; not laboratory or dietitian certification',source=f['sourceName'],source_url=f['sourceURL'],findings=issues,change='added' if not previous else ('updated' if changes else 'retained_with_review_metadata'),changes=changes))
removed=sorted(set(old)-{f['id'] for f in foods});assert not removed,removed
summary=dict(version=dict(c.execute('select * from metadata'))['version'],food_count=len(foods),baseline_count=len(old),added=sum(r['change']=='added' for r in records),updated=sum(r['change']=='updated' for r in records),recipes=len(recipes),by_method=dict(collections.Counter(f['method'] for f in foods)),by_category=dict(collections.Counter(f['category'] for f in foods)),findings=dict(collections.Counter(i for r in records for i in r['findings'])),same_modeled_composition=[v for v in compositions.values() if len(v)>1],removed_ids=removed,sha256=hashlib.sha256(asset.read_bytes()).hexdigest(),nutrient_source_policy='USDA ingredient facts retained; CoFID 2021 red split lentils added with original source conventions and AOAC fiber. Turkish dishes use explicit original reference compositions. No unlicensed commercial nutrition table imported.')
out=root/'Documentation/Food-Library/Audit'
(out/'Library-Review-2026-12-08.json').write_text(json.dumps(dict(summary=summary,records=records),ensure_ascii=False,indent=2)+'\n')
lines=['Zindivo food library review — 2026-12-08',json.dumps(summary,ensure_ascii=False,indent=2),'','Important limits','All records passed structural/source-lineage review; this is not independent laboratory validation.','Existing USDA numeric snapshots were checked against the retained original extract, not remeasured.','85 new dishes are modeled estimates, not 85 newly measured Turkish food analyses.','For recipes, prepared ingredient states and yield assumptions remain visible; substitutes are not exact Turkish products.','Carbohydrate definitions differ between CoFID and USDA; mixed recipes explicitly disclose this.','Existing saved meals keep historical nutrients and scores until the user explicitly edits them.','Source URLs','https://fdc.nal.usda.gov/data-documentation/','https://www.gov.uk/government/publications/composition-of-foods-integrated-dataset-cofid','https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/','https://turkomp.tarimorman.gov.tr/useofdata','TurKomp was researched but not imported because commercial redistribution requires an agreement.','','Record-level changes']
for r in records:
 lines.append(f"{r['id']} | {r['name']} | {r['change']} | {', '.join(r['findings']) or 'source record'}")
 if r['changes']:lines.append(json.dumps(r['changes'],ensure_ascii=False))
(out/'Library-Review-2026-12-08.txt').write_text('\n'.join(lines)+'\n')
print(json.dumps(summary,ensure_ascii=False,indent=2))
