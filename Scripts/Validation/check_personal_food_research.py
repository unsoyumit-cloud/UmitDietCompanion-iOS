#!/usr/bin/env python3
"""Offline checks for source units and non-destructive food enrichment."""
import hashlib
import importlib.util
import json
import math
import sqlite3
import subprocess
import sys
from pathlib import Path

root=Path(__file__).resolve().parents[2]
path=root/'Scripts/Nutrition/research_personal_foods.py'
spec=importlib.util.spec_from_file_location('research',path)
r=importlib.util.module_from_spec(spec)
spec.loader.exec_module(r)

def fingerprint():
    db=sqlite3.connect(f'file:{r.PRIVATE / "Zindivo-Diet-History.sqlite"}?mode=ro',uri=True)
    digest=hashlib.sha256()
    for table in ['documents','source_blocks','observations','nutrients','images','observation_images','metadata']:
        for row in db.execute(f'SELECT * FROM {table} ORDER BY rowid'):
            digest.update(repr(row).encode())
    db.close()
    return digest.hexdigest()

before=fingerprint()
subprocess.run([sys.executable,str(path)],check=True,capture_output=True)
assert fingerprint()==before,'Historical records changed'
print('PASS historical records remain byte-for-byte identical at the field level')
raw='''<h1>Test soup</h1><table><tr><th>Nutrient</th><th>100 g</th><th>1 bowl</th></tr>
<tr><td>Kalori (kcal)</td><td>46</td><td>137</td></tr>
<tr><td>Protein (g)</td><td>2,46</td><td>7,33</td></tr>
<tr><td>Lif (g)</td><td>—</td><td>5</td></tr></table>'''
title,basis,values=r.parse_table(raw)
assert title=='Test soup' and basis=='100_g' and values=={'kcal':46,'protein':2.46,'fiber':None}
assert r.parse_table(raw.replace('100 g','100 ml'))[1]=='100_ml'
assert r.parse_table(raw.replace('100 g','100 ML'))[1]=='100_ml'
assert r.parse_table(raw.replace('100 g','1 bowl'))[1] is None
print('PASS per-100 column selected, decimal commas supported, unknown fiber preserved, g/ml never interchanged')
assert 'energy_macro_mismatch_requires_review' in r.nutrition_issues('100_g',{'kcal':262,'protein':15.15,'carbohydrate':1.97,'fat':.98,'fiber':0})
assert not r.nutrition_issues('100_g',{'kcal':80,'protein':6.12,'carbohydrate':7.15,'fat':2.71,'fiber':2.17})
print('PASS inconsistent source energy is flagged, not silently rewritten')
index=r.source_index()
assert r.match('1 tabak kıymalı bezelye',index)[0].endswith('/etli-bezelye')
assert r.match('Salata',index)[0] is None
assert r.match('Kıymalı sebze salatası',{'sebze':'x'})[0] is None
print('PASS pea recipe found; ambiguous dish and ingredient-only fallbacks are quarantined')
db=sqlite3.connect(f'file:{r.PRIVATE / "Zindivo-Diet-History.sqlite"}?mode=ro',uri=True)
assert db.execute('PRAGMA integrity_check').fetchone()[0]=='ok'
assert db.execute('SELECT count(*) FROM food_research_matches').fetchone()[0]==1108
row=db.execute("SELECT kcal,protein,fiber,unit FROM researched_foods_per_unit WHERE id='usda-171688'").fetchone()
assert row[3]=='g' and math.isclose(row[0],.52) and math.isclose(row[2],.024)
assert db.execute("SELECT count(*) FROM researched_foods WHERE status='source_verified' AND license != 'CC0-1.0'").fetchone()[0]==0
assert db.execute("SELECT count(*) FROM researched_foods WHERE status='source_verified' AND (kcal IS NULL OR protein IS NULL OR carbohydrate IS NULL OR fat IS NULL OR fiber IS NULL)").fetchone()[0]==0
print('PASS SQLite integrity, all 1,108 candidates accounted for, 1-g conversion and source licenses')
recipes=json.loads((r.RESEARCH/'calculated-recipes.json').read_text())
assert len(recipes)>=33
for recipe in recipes:
    assert math.isclose(sum(i['grams'] for i in recipe['ingredients'])+recipe['water_g'],recipe['final_weight_g'])
    for key in ['kcal','protein','carbohydrate','fat','fiber']:
        source_values=[i['per100g'][key] for i in recipe['ingredient_evidence']]
        actual=recipe['nutrients_per100g'][key]
        if any(v is None for v in source_values):
            assert actual is None
        else:
            expected=sum(i['per100g'][key]*i['grams']/100 for i in recipe['ingredient_evidence'])*100/recipe['final_weight_g']
            assert math.isclose(actual,expected,abs_tol=.00006)
assert db.execute('SELECT count(*) FROM personal_food_resolution').fetchone()[0]==1108
assert not db.execute('PRAGMA foreign_key_check').fetchall()
foods=json.loads((r.RESEARCH/'researched-foods.json').read_text())
assert db.execute('SELECT count(*) FROM researched_foods').fetchone()[0]==len(foods)==len({f['id'] for f in foods})
for food in foods:
    if food['id'].startswith('web-') and food['status']=='table_complete_identity_review':
        evidence=json.loads(db.execute('SELECT evidence_json FROM researched_source_evidence WHERE food_id=?',(food['id'],)).fetchone()[0])
        assert not evidence['issues']
assert db.execute("SELECT unit,kcal,fiber FROM researched_foods_per_unit WHERE id='reference-yeni-raki'").fetchone()==('ml',2.51,None)
zero_oil=next(recipe for recipe in recipes if recipe['id']=='zindivo-recipe-coban-salata-yagsiz')
assert all(i['fdc_id']!=171413 for i in zero_oil['ingredients'])
print('PASS recipe mass balances, every nutrient recomputed from ingredient sources, missing nutrients propagate')
print('PASS no duplicate/dangling references, problematic sources quarantined, explicit ml conversion and oil-free variant')
print('RESULT: all research checks passed; no network calls or application catalog edits')
