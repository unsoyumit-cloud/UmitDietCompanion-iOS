#!/usr/bin/env python3
"""Validate the shipping library against its source facts and recipe definitions."""
import hashlib,json,math,sqlite3,subprocess,sys
from pathlib import Path
root=Path(__file__).resolve().parents[2]
asset=root/'UmitDietCompanion/Resources/Nutrition/ZindivoFoodLibrary.sqlite'
source=root/'Scripts/Nutrition/USDAReferenceFoods.json'
snapshot={f['fdcId']:f for f in json.loads(source.read_text())}
cofid=json.loads((root/'Scripts/Nutrition/CoFIDReferenceFoods.json').read_text())
snapshot.update({f['fdcId']:f for f in cofid['foods']})
count=0
def check(label,condition):
 global count
 assert condition,label
 count+=1;print('PASS',label)
before=hashlib.sha256(asset.read_bytes()).hexdigest()
subprocess.run([sys.executable,str(root/'Scripts/Nutrition/build_zindivo_library.py')],check=True,capture_output=True)
check('reproducible SQLite from public ingredients and reference recipes',hashlib.sha256(asset.read_bytes()).hexdigest()==before)
db=sqlite3.connect(f'file:{asset}?mode=ro',uri=True);db.row_factory=sqlite3.Row
check('SQLite integrity',db.execute('PRAGMA integrity_check').fetchone()[0]=='ok' and not db.execute('PRAGMA foreign_key_check').fetchall())
foods=[json.loads(row[0]) for row in db.execute('SELECT payload FROM foods')]
export=json.loads((root/'Documentation/Food-Library/Zindivo-Food-Library.json').read_text())
check('all foods match the JSON export and declared count',len(foods)==int(db.execute("SELECT value FROM metadata WHERE key='food_count'").fetchone()[0]) and len(foods)>=393 and sorted(foods,key=lambda x:x['id'])==sorted(export,key=lambda x:x['id']))
check('unique food IDs and display names',len({f['id'] for f in foods})==len(foods)==len({f['name'].casefold() for f in foods}))
check('only source references and declared recipe estimates ship',all(f['method'] in {'reference_food','reference_proxy','recipe_estimate','manufacturer_label','user_provided'} for f in foods))
check('no competing nutrition database values or unlicensed web tables',all((f['sourceName'] in {'Zindivo reference recipe','USDA FoodData Central'} and f['sourceURL'].startswith('https://fdc.nal.usda.gov/')) or (f['sourceName']=='Public Health England CoFID 2021' and f['sourceURL']=='https://www.gov.uk/government/publications/composition-of-foods-integrated-dataset-cofid') or (f['method']=='manufacturer_label' and f['sourceName']=='Pınar manufacturer nutrition label' and f['sourceURL'].startswith('https://www.pinar.com.tr/')) or (f['sourceName']=='Zindivo user-provided reference' and f['sourceURL'] is None and f['method']=='user_provided') for f in foods))
check('library schema contains no personal-history tables',{row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}=={'metadata','foods','ingredients','recipe_definitions','aliases'})
check('no names, conversations or paths in public payloads',all(word not in json.dumps(foods,ensure_ascii=False) for word in ['Ümit','/Users/','source_blocks','@gmail','QuickCalo','dytseydaertas']))
field={'kcal':'caloriesPer100g','protein':'proteinPer100g','carbohydrate':'carbohydratesPer100g','fat':'fatPer100g','fiber':'fiberPer100g'}
for f in foods:
 check('finite nutrients and positive serving: '+f['id'],all(f[v] is None and k=='fiber' or isinstance(f[v],(int,float)) and math.isfinite(f[v]) and 0<=f[v]<=(1000 if k=='kcal' else 100) for k,v in field.items()) and f['gramsPerUnit']>0 and f['defaultQuantity']>0)
 if f['method']=='reference_food':
  ingredient=next(x['fdcId'] for x in cofid['foods'] if 'zindivo-cofid-'+x['sourceCode']==f['id']) if f['id'].startswith('zindivo-cofid-') else int(f['id'].rsplit('-',1)[-1])
  original=snapshot[ingredient]['nutrients']
  assert all((f[v] is None and original[k] is None) or (f[v] is not None and original[k] is not None and abs(f[v]-original[k])<=.00006) for k,v in field.items()),f['id']
 elif f['method']=='reference_proxy':
  original=snapshot[int(f['id'].rsplit('-',1)[-1]) if f['id'].startswith('zindivo-usda-') else 174915]['nutrients']
  assert 'proxy' in f['referenceNotes'].lower() and f['unit']=='g' and all(abs(f[v]-original[k]) <= .00006 for k,v in field.items()),f['id']
 elif f['method']=='manufacturer_label':
  labels=json.loads((root/'Scripts/Nutrition/ManufacturerFoodReferences.json').read_text())
  assert {k:v for k,v in f.items() if k not in {'reviewDate','reviewStatus'}}==next(x for x in labels if x['id']==f['id']) and f['fiberPer100g'] is None
 elif f['method']=='user_provided':
  authorized=json.loads((root/'Scripts/Nutrition/UserFoodReferences.json').read_text())
  expected=next(x for x in authorized if x['id']==f['id'])
  assert {k:v for k,v in f.items() if k not in {'reviewDate','reviewStatus'}}==expected
  assert 'not been independently verified' in f['referenceNotes']
 else:
  recipe=json.loads(db.execute('SELECT definition_json FROM recipe_definitions WHERE food_id=?',(f['id'],)).fetchone()[0])
  assert recipe['final_weight_g']>0 and recipe['assumptions'] and recipe['weight_basis']
  input_mass=sum(i['grams'] for i in recipe['ingredients'])+recipe['water_g']
  assert .7<=recipe['final_weight_g']/input_mass<=1.3,(f['id'],'undocumented yield')
  for k,v in field.items():
   values=[snapshot[i['fdc_id']]['nutrients'][k] for i in recipe['ingredients']]
   if any(x is None for x in values):assert f[v] is None,(f['id'],k)
   else:
    expected=sum(snapshot[i['fdc_id']]['nutrients'][k]*i['grams']/recipe['final_weight_g'] for i in recipe['ingredients'])
    assert abs(f[v]-expected)<.00006,(f['id'],k,f[v],expected)
check('every direct food equals its official USDA snapshot; every recipe recomputes',True)
byid={f['id']:f for f in foods}
for required in ['zindivo-recipe-kiymali-bezelye','zindivo-recipe-etli-bezelye','zindivo-usda-170420','zindivo-recipe-kadinbudu','zindivo-recipe-yogurtlu-semizotu','zindivo-recipe-yaprak-sarma','zindivo-recipe-pizza-mantar']:
 check('required food coverage: '+required,required in byid)
check('unknown fiber is still unknown',byid['zindivo-recipe-yogurtlu-semizotu']['fiberPer100g'] is None)
check('USDA olive and egg serving weights',byid['zindivo-usda-169096']['gramsPerUnit']==2.7 and byid['zindivo-usda-173424']['gramsPerUnit']==50)
check('gram view uses explicit 100-g scaling',math.isclose(db.execute("SELECT kcal FROM per_gram WHERE id='zindivo-recipe-kiymali-bezelye'").fetchone()[0],byid['zindivo-recipe-kiymali-bezelye']['caloriesPer100g']/100))
check('oil-free salad has a different, lower-fat composition',byid['zindivo-recipe-coban-salata-yagsiz']['fatPer100g']<byid['zindivo-recipe-coban-salata']['fatPer100g'])
check('all first-package additions are present',all('zindivo-usda-'+str(x['fdcId']) in byid for x in json.loads((root/'Scripts/Nutrition/EverydayFoodExpansion.json').read_text())))
check('all new generic foods use grams without invented piece weights',all(byid['zindivo-usda-'+str(x['fdcId'])]['unit']=='g' and byid['zindivo-usda-'+str(x['fdcId'])]['gramsPerUnit']==1 for x in json.loads((root/'Scripts/Nutrition/EverydayFoodExpansion.json').read_text())))
check('unsafe recipe/product synonyms removed',not any(a in {'eriste','tulumlu salata','dil peyniri','cecil','tel peyniri'} for f in foods for a in f['aliases']))
check('source snapshot checksum',hashlib.sha256(source.read_bytes()).hexdigest()==json.loads((root/'Scripts/Nutrition/USDAReferenceSources.json').read_text())['snapshot_sha256'])
old=root/'UmitDietCompanion/Resources/Nutrition/FoodCatalog.json'
check('retired QuickCalo JSON does not ship',not old.exists())
private=root/'LocalData/PersonelDiet/Research/review-259-decisions.json'
if private.exists():
 decisions=json.loads(private.read_text())
 check('every one of the 259 remaining history records has a review disposition',len(decisions)==len({d['observation_id'] for d in decisions})==259 and all(d['reason'] and d['disposition'] for d in decisions))
 check('review links point only to shipped food IDs',all(not d['food_id'] or d['food_id'] in byid for d in decisions))
print('RESULT',count,'library checks passed')

check('every food has an explicit review disposition',all(f['reviewDate']=='2026-12-08' and f['reviewStatus'] for f in foods))
check('cashew butter is not mislabeled peanut butter',byid['zindivo-usda-168597']['name']=='Kaju ezmesi (tuzlu)')
check('boiled eggplant is not mislabeled roasted',byid['zindivo-usda-169229']['name']=='Patlıcan, tuzsuz haşlanmış')
check('no invented universal pastry/dessert piece',all(f['unit']=='g' or f.get('referenceNotes','').find('Serving weight is an estimate')>=0 for f in foods if f['method']=='recipe_estimate' and f['category'] in {'bread','dessert'}))
check('CoFID red split lentil identity and fibre remain exact',byid['zindivo-cofid-13-658']['fiberPer100g']==6.3 and byid['zindivo-cofid-13-658']['proteinPer100g']==8.1)
red=json.loads(db.execute("SELECT definition_json FROM recipe_definitions WHERE food_id='zindivo-recipe-mercimek-corbasi'").fetchone()[0])
check('red lentil soup uses a red split lentil reference',any(i['fdc_id']==-13658 for i in red['ingredients']) and not any(i['fdc_id']==172421 for i in red['ingredients']))
check('added soups, legumes and Turkish sandwich coverage',all(k in byid for k in ['zindivo-recipe-etli-nohut','zindivo-recipe-yogurtlu-nohut-corbasi','zindivo-recipe-tavuk-doner-tombik','zindivo-recipe-orman-kebabi','zindivo-recipe-roka-salata']))
print('FINAL RESULT',count,'checks passed')
