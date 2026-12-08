#!/usr/bin/env python3
"""Promote explicitly authorized custom FOOD records only; never preferences/IDs.
Conflicting existing product names require review rather than silent replacement.
"""
import argparse,hashlib,json,math,unicodedata
from pathlib import Path
HERE=Path(__file__).resolve().parent
FIELDS=['name','category','unit','gramsPerUnit','defaultQuantity','caloriesPer100g','proteinPer100g','carbohydratesPer100g','fatPer100g','fiberPer100g']
CATEGORIES={'soup','main','salad','dessert','eggs','dairy','bread','sides','cereal','produce','other'}
def key(name):return unicodedata.normalize('NFKC',name).casefold()
def main():
 p=argparse.ArgumentParser();p.add_argument('food_export',type=Path);args=p.parse_args()
 raw=json.loads(args.food_export.read_text());assert isinstance(raw,list)
 target=HERE/'UserFoodReferences.json'
 stored=json.loads(target.read_text()) if target.exists() else []
 count=0
 for item in raw:
  assert item.get('sourceName')=='Custom food','Not a custom-food export'
  f={k:item.get(k) for k in FIELDS}
  assert isinstance(f['name'],str) and f['name'].strip() and len(f['name'])<=160 and all(ord(c)>=32 for c in f['name'])
  assert f['category'] in CATEGORIES and f['unit']=='g'
  for k in ['gramsPerUnit','defaultQuantity']:
   assert isinstance(f[k],(int,float)) and math.isfinite(f[k]) and f[k]>0
  for k in ['caloriesPer100g','proteinPer100g','carbohydratesPer100g','fatPer100g','fiberPer100g']:
   if k=='fiberPer100g' and f[k] is None:continue
   assert isinstance(f[k],(int,float)) and math.isfinite(f[k]) and 0<=f[k]<=(1000 if k=='caloriesPer100g' else 100)
  f['name']=f['name'].strip()
  existing=next((v for v in stored if key(v['name'])==key(f['name'])),None)
  if existing:
   assert all(existing[k]==f[k] for k in FIELDS),'Conflicting product name: review before changing the shared library'
   continue
  digest=hashlib.sha256(json.dumps(f,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()).hexdigest()[:20]
  stored.append(dict(**f,id='zindivo-userref-'+digest,aliases=[],sourceName='Zindivo user-provided reference',sourceURL=None,
   method='user_provided',referenceNotes='User-entered nutrition per 100 g. Product variant and package label have not been independently verified. Values are preserved as entered.'))
  count+=1
 target.write_text(json.dumps(stored,ensure_ascii=False,indent=2)+'\n')
 print('Added',count,'user-provided food references; source IDs, account data and preferences excluded.')
if __name__=='__main__':main()
