#!/usr/bin/env python3
"""Extract two explicit red-lentil records from the official CoFID 2021 workbook.
Read-only XLSX XML extraction: no formulas or workbook editing.
Usage: python3 extract_cofid_references.py /path/to/official.xlsx
"""
import hashlib,json,re,sys,zipfile,xml.etree.ElementTree as ET
from pathlib import Path
ns={'m':'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}
p=Path(sys.argv[1]); z=zipfile.ZipFile(p)
strings=[''.join(x.itertext()) for x in ET.fromstring(z.read('xl/sharedStrings.xml')).findall('m:si',ns)]
selected={'13-658':('Kırmızı mercimek, tuzsuz haşlanmış',-13658),'13-657':('Kırmızı mercimek, kuru',-13657)}
foods=[]
for row in ET.fromstring(z.read('xl/worksheets/sheet4.xml')).findall('.//m:row',ns):
 d={}
 for c in row.findall('m:c',ns):
  v=c.find('m:v',ns);value=v.text if v is not None else ''
  if c.get('t')=='s':value=strings[int(value)]
  d[re.sub(r'\d','',c.get('r'))]=value
 if d.get('A') not in selected:continue
 name,local_id=selected[d['A']]
 foods.append(dict(fdcId=local_id,sourceCode=d['A'],name=name,description=d['B'],sampleDescription=d['C'],
  sourceName='Public Health England CoFID 2021',sourceURL='https://www.gov.uk/government/publications/composition-of-foods-integrated-dataset-cofid',
  license='Open Government Licence v3.0',sourceSheet='1.3 Proximates',sourceRow=row.get('r'),
  nutrients={k:float(d[col]) for k,col in {'kcal':'M','protein':'J','fat':'K','carbohydrate':'L','fiber':'Z'}.items()},
  carbohydrateBasis='CoFID carbohydrate as monosaccharide equivalents; distinct from USDA carbohydrate by difference.',fiberBasis='AOAC fibre',
  note='Negative integer is an internal ingredient key, not a USDA FDC identifier. Values retained in the original source convention.'))
assert len(foods)==2
out=Path(__file__).with_name('CoFIDReferenceFoods.json')
out.write_text(json.dumps({'release':'2021','workbook_sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'download_url':'https://assets.publishing.service.gov.uk/media/60538b91e90e07527df82ae4/McCance_Widdowsons_Composition_of_Foods_Integrated_Dataset_2021..xlsx','foods':foods},ensure_ascii=False,indent=2)+'\n')
print('Extracted',len(foods),'official red-lentil references')
