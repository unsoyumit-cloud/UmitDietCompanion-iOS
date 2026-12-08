#!/usr/bin/env python3
"""Verify the 29 additions directly against the official archive; no web tables."""
import hashlib,json,sys,zipfile
from pathlib import Path
root=Path(__file__).resolve().parents[2]
folder=root/'Scripts/Nutrition'
archive=Path(sys.argv[1])
metadata=json.loads((folder/'USDAReferenceSources.json').read_text())
assert hashlib.sha256(archive.read_bytes()).hexdigest()==metadata['download_sha256']
with zipfile.ZipFile(archive) as z:
 data=json.loads(z.read(next(n for n in z.namelist() if n.endswith('.json'))))
 original={f['fdcId']:f for f in data['SRLegacyFoods']}
selected=json.loads((folder/'EverydayFoodExpansion.json').read_text())
facts={f['fdcId']:f for f in json.loads((folder/'USDAReferenceFoods.json').read_text())}
keys={'kcal':1008,'protein':1003,'carbohydrate':1005,'fat':1004,'fiber':1079}
for selection in selected:
 fid=selection['fdcId']; record=original[fid]
 nutrients={n['nutrient']['id']:n.get('amount') for n in record['foodNutrients']}
 assert facts[fid]['description']==record['description']
 assert facts[fid]['nutrients']=={k:nutrients.get(v) for k,v in keys.items()}
print('PASS official archive SHA-256 and all',len(selected),'selected foods, including five nutrient values and exact source identity')
