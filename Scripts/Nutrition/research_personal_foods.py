#!/usr/bin/env python3
"""Local research ledger; never modifies historical observations or the shipped catalog.

USDA data are CC0. Other web tables remain research candidates until identity and
redistribution rights are reviewed. Missing values stay NULL. No implicit g/ml conversion.
Run --fetch-web only with authorization for sending food names to the named host.
"""
import argparse
import collections
import concurrent.futures
import datetime
import hashlib
import html
import json
import re
import sqlite3
import subprocess
import time
import unicodedata
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PRIVATE = ROOT / 'LocalData/PersonelDiet'
RESEARCH = PRIVATE / 'Research'
TODAY = '2026-11-06'


def norm(text):
    text = text.lower().replace('ı', 'i')
    text = ''.join(c for c in unicodedata.normalize('NFKD', text) if not unicodedata.combining(c))
    return ' '.join(re.findall('[a-z]+', text))


def clean(text):
    text = re.sub(r'[0-9]+[\ufe0f\u20e3]', '', text)
    text = re.sub(r'^\s*\d+[).]\s*', '', text)
    text = re.sub(r'\([^)]*\)?', '', text)
    text = re.split(r'\s[–—:]\s?', text)[0]
    text = norm(text)
    prefixes = {'yarim', 'ceyrek', 'bir', 'orta', 'boy', 'kucuk', 'buyuk', 'tam', 'dolu', 'az', 'cok', 'ufak', 'minik', 'dilim', 'adet', 'porsiyon', 'tabak', 'kase', 'kasik', 'yemek', 'tatli', 'cay', 'avuc', 'ince', 'parca', 'bardak', 'kadeh', 'tek', 'duble', 'gram', 'gr', 'g', 'ml', 'cl', 'yaklasik'}
    words = text.split()
    while words and words[0] in prefixes:
        words.pop(0)
    while words and words[-1] in {'g','gr','gram','ml','cl'}:
        words.pop()
    return ' '.join(words)


# A food form is explicitly named; cooked chicken is never silently assigned to a curry.
# Aliases identify candidates only: every historical mapping still needs review.
USDA = [
    ('Elma, kabuklu', 171688, ['elma']),
    ('Mandalina', 169105, ['mandalina']),
    ('Muz', 173944, ['muz']),
    ('Karpuz', 167765, ['karpuz']),
    ('Avokado', 171705, ['avokado']),
    ('Badem, çiğ', 170567, ['badem', 'cig badem']),
    ('Kaju, çiğ', 170162, ['kaju']),
    ('Ceviz içi', 170187, ['ceviz']),
    ('Kabak çekirdeği içi, kuru', 170556, ['kabak cekirdegi', 'tuzsuz kabak cekirdegi']),
    ('Hurma, Deglet Noor', 171726, ['hurma', 'kurutulmus hurma']),
    ('Kuru incir', 174665, ['kuru incir']),
    ('Yoğurt, sade tam yağlı', 171284, ['yogurt', 'ev yapimi yogurt']),
    ('Yumurta, haşlanmış', 173424, ['haslanmis yumurta']),
    ('Zeytinyağı', 171413, ['zeytinyagi']),
    ('Tereyağı, tuzlu', 173410, ['tereyagi']),
    ('Bal', 169640, ['bal']),
    ('Tavuk göğsü, derisiz, fırında', 171477, ['izgara tavuk', 'tavuk gogsu', 'airfryer tavuk gogsu']),
    ('Hindi göğsü, derisiz, fırında', 174516, ['hindi gogus', 'hindi gogsu']),
    ('Somon, Atlantik çiftlik, pişmiş', 175168, ['somon', 'izgara somon']),
    ('Somon, füme', 173687, ['fume somon', 'somon fume']),
    ('Levrek, pişmiş, karışık türler', 173694, ['levrek', 'izgara levrek', 'firinda levrek']),
    ('Mezgit, pişmiş, karışık türler', 175161, ['mezgit']),
    ('Ton balığı, suda konserve, süzülmüş', 173709, ['ton baligi']),
    ('Tam buğday ekmeği', 172688, ['tam bugday ekmek']),
    ('Beyaz ekmek', 174924, ['beyaz ekmek']),
    ('Bulgur, sade haşlanmış', 170287, ['bulgur']),
    ('Pirinç, sade haşlanmış', 168878, []),
    ('Nohut, tuzsuz haşlanmış', 173757, ['nohut']),
    ('Mercimek, tuzsuz haşlanmış', 172421, ['mercimek']),
    ('Bezelye, tuzsuz haşlanmış', 170420, []),
    ('Brokoli, haşlanmış', 169967, ['brokoli']),
    ('Karnabahar, haşlanmış', 170397, ['karnabahar']),
    ('Patates, kabuksuz haşlanmış', 170440, ['haslanmis patates']),
    ('Domates, çiğ', 170457, ['domates']),
    ('Salatalık, kabuklu çiğ', 168409, ['salatalik', 'hiyar']),
    ('Yeşil zeytin, salamura', 169096, ['yesil zeytin']),
    ('Siyah zeytin, konserve', 169094, ['siyah zeytin']),
    ('Süt, tam yağlı', 172217, ['sut']),
    ('Filtre kahve, şekersiz', 171890, ['filtre kahve', 'americano']),
    ('Kırmızı şarap', 173190, ['kirmizi sarap']),
    ('Bira, standart', 168746, ['bira']),
    ('Kuzu şiş, yağsız et, ızgara', 172510, ['kuzu sis']),
    ('Dana bonfile, ızgara', 170237, ['dana bonfile', 'bonfile']),
    ('Dana kıyma, %15 yağ, pişmiş', 174034, ['kiyma']),
    ('Tavuk, derili, fırında', 171450, ['tavuk cevirme', 'firin tavuk']),
    ('Tavuk but, derisiz, fırında', 172388, ['firin tavuk but']),
    ('Tavuk, derisiz, haşlanmış', 171451, ['haslanmis tavuk','didiklenmis tavuk']),
    ('Patates cipsi, sade tuzlu', 169677, ['cips']),
    ('Kuru dana eti', 170604, ['kuru et']),
    ('Yumurta, çırpılmış, pişmiş', 172187, ['cirpilmis yumurta']),
    ('Viski benzeri damıtılmış içki, %40 alkol', 174815, ['viski']),
    ('Whiskey sour, genel referans', 173662, ['whisky sour','whiskey sour']),
    ('Soğan çorbası, hazırlanmış', 174568, ['sogan corbasi']),
    ('Tavuk tender, pane kızarmış', 173321, ['kizarmis tavuk tender']),
    ('Reçel, genel referans', 169641, ['recel']),
]

ALIASES = {
    'kiymali bezelye': 'etli-bezelye', 'firinda bezelyeli et': 'etli-bezelye',
    'lavas': 'firinlanmis-lavas-ekmegi', 'tam bugday lavas': 'kepekli-lavas',
    'simit': 'sokak-simiti', 'lor': 'az-yagli-lor-peyniri', 'lor peyniri': 'az-yagli-lor-peyniri',
    'tereyagi': 'tereyagi', 'zeytin': 'siyah-zeytin', 'somon fume': 'somon-baligi-fume',
    'fume somon': 'somon-baligi-fume', 'somon': 'somon-baligi-pismis', 'mezgit': 'mezgit-baligi',
    'tavuk gogsu': 'tavuk-gogus-derisiz-izgara', 'izgara tavuk': 'tavuk-gogus-derisiz-izgara',
    'haslanmis tavuk': 'tavuk-gogus-haslama-derisiz', 'didiklenmis tavuk': 'tavuk-gogus-haslama-derisiz',
    'pirinc pilavi': 'pirinc-pilavi-yagli', 'pilav': 'pirinc-pilavi-yagli',
    'kuru fasulye': 'domatesli-kuru-fasulye', 'piyaz': 'kuru-fasulye-piyazi',
    'sogan mezesi': 'sogan-piyazi', 'ton baligi': 'ton-baligi-konservesi',
    'mercimek yemegi': 'yesil-mercimek-yemegi', 'zeytinyagli fasulye': 'zeytinyagli-taze-fasulye',
    'kabak corbasi': 'yesil-kabak-corbasi', 'domates corbasi': 'kremali-domates-corbasi',
    'tel peyniri': 'cecil-peyniri', 'kadin budu kofte': 'kadinbudu-kofte',
    'kiymali kabak': 'kiymali-kabak-yemegi', 'kofteler': 'kofte', 'cigkofte': 'cig-kofte',
    'izgara levrek': 'firinda-levrek', 'levrek': 'firinda-levrek',
    'tavuk gogsu tatlisi': 'yalanci-tavuk-gogsu',
    'pirinc pilavi': 'pirinc-pilavi-sivi-yagli',
    'ezogelin corba': 'ezogelin-corbasi',
    'dugun corbasi': 'dugun-corba',
    'sehriyeli corba': 'sehriye-corbasi',
    'tavuklu sehriyeli corba': 'tavuklu-arpa-sehriye-corbasi',
    'tavuklu tel sehriye corbasi': 'tavuklu-arpa-sehriye-corbasi',
    'antrikot': 'izgara-antrikot',
    'cag kebap': 'cag-kebabi',
    'doner': 'ev-usulu-et-doner',
    'et doner': 'ev-usulu-et-doner',
    'cigkofte': 'cig-kofte-etsiz',
    'cig kofte': 'cig-kofte-etsiz',
    'etli yaprak dolmasi': 'etli-asma-yaprak-sarmasi',
    'ispanakli ev boregi': 'ispanakli-borek',
    'kaju': 'kaju-fistigi-hint-fistigi-kavrulmamis',
    'peynir tatlisi': 'kolay-canakkale-peynir-helvasi',
    'cekme helva': 'saray-helvasi-cekme-helva',
    'cin mantisi': 'sebzeli-cin-mantisi',
    'nesfit cilekli bar': 'nesfit-tam-tahilli-cilekli-bar',
    'somonlu susi': 'somonlu-sushi',
    'tel peynir': 'cecil-peyniri',
    'sarma kadayif': 'burma-kadayif',
}
AMBIGUOUS = {'et', 'sebze', 'sebzeler', 'salata', 'corba', 'meze', 'mezeler', 'tatli', 'tatlilar', 'balik', 'peynir', 'yag', 'sos', 'meyve', 'pasta', 'borek', 'kahve', 'patates', 'tavuk', 'hindi', 'kiymali', 'etli', 'helva', 'su', 'eksili corba'}


def source_index():
    root = ET.parse(RESEARCH / 'dietitian-nutrition-sitemap.xml')
    urls = [n.text for n in root.findall('.//{http://www.sitemaps.org/schemas/sitemap/0.9}loc') if '/besin/' in n.text]
    return {norm(u.rsplit('/', 1)[-1]): u for u in urls}


def match(name, index):
    n, cleaned = norm(name), clean(name)
    if cleaned in AMBIGUOUS:
        return None, 'ambiguous_food'
    candidates = [(k, u, 'name_match_requires_review') for k, u in index.items()
                  if k not in AMBIGUOUS and ' ' + k + ' ' in ' ' + n + ' ']
    candidates += [(k, index[norm(v)], 'alias_requires_review') for k, v in ALIASES.items()
                   if norm(v) in index and ' ' + k + ' ' in ' ' + n + ' ']
    if not candidates:
        return None, 'no_source_match'
    best = max(candidates, key=lambda t: (len(t[0].split()), len(t[0]), t[2] == 'alias_requires_review'))
    if len(best[0].split()) == 1 and any(w in n.split() for w in ['kiymali', 'yogurtlu', 'zeytinyagli', 'corbasi', 'yemegi', 'salatasi', 'kizartmasi', 'soslu', 'tatlisi', 'pilavi']):
        return None, 'preparation_mismatch'
    return best[1], best[2]


def strip(text):
    return html.unescape(re.sub('<[^>]+>', ' ', text)).strip()


def parse_table(raw):
    values, basis = {}, None
    for table in re.findall(r'<table\b.*?</table>', raw, re.S | re.I):
        heads = [strip(x) for x in re.findall(r'<th\b[^>]*>(.*?)</th>', table, re.S | re.I)]
        if len(heads) < 2 or not re.fullmatch(r'100\s*(g|gr|gram|ml)', heads[1], re.I):
            continue
        basis = '100_ml' if 'ml' in heads[1].lower() else '100_g'
        for row in re.findall(r'<tr\b[^>]*>(.*?)</tr>', table, re.S | re.I):
            cells = [strip(x) for x in re.findall(r'<td\b[^>]*>(.*?)</td>', row, re.S | re.I)]
            if len(cells) < 2:
                continue
            key = {'kalori kcal': 'kcal', 'karbonhidrat g': 'carbohydrate', 'protein g': 'protein', 'yag g': 'fat', 'lif g': 'fiber'}.get(norm(cells[0]))
            if key:
                v = cells[1].replace(',', '.')
                values[key] = float(v) if re.fullmatch(r'\d+(?:\.\d+)?', v) else None
        if values:
            break
    title = re.search(r'<h1\b[^>]*>(.*?)</h1>', raw, re.S | re.I)
    return strip(title.group(1)) if title else None, basis, values


def nutrition_issues(basis, nutrients):
    issues=[]
    if not basis:
        issues.append('missing_explicit_100_unit')
    if {'kcal','protein','carbohydrate','fat','fiber'}-set(nutrients):
        issues.append('missing_nutrients')
    if any(v is None for v in nutrients.values()):
        issues.append('unknown_nutrient')
    if any(v is not None and not 0 <= v <= (1000 if k=='kcal' else 100) for k,v in nutrients.items()):
        issues.append('out_of_range')
    if all(nutrients.get(k) is not None for k in ['kcal','protein','carbohydrate','fat']):
        estimate=4*(nutrients['protein']+nutrients['carbohydrate'])+9*nutrients['fat']
        # Screening only, not a replacement for source energy: fiber and alcohol differ.
        if abs(estimate-nutrients['kcal']) > max(25,.3*nutrients['kcal']):
            issues.append('energy_macro_mismatch_requires_review')
    return issues


def fetch(url):
    assert url.startswith('https://www.dytseydaertas.com/besin/')
    cache = RESEARCH / 'pages'
    cache.mkdir(exist_ok=True)
    path = cache / (hashlib.sha256(url.encode()).hexdigest() + '.html')
    if not path.exists():
        time.sleep(.5)
        r = subprocess.run(['curl', '--silent', '--show-error', '--fail', '--location', '--max-time', '25', url], capture_output=True)
        if r.returncode:
            return {'url': url, 'error': r.stderr.decode(errors='replace')[:150]}
        path.write_text(r.stdout.decode('utf-8', errors='replace'))
    raw = path.read_text()
    title, basis, nutrients = parse_table(raw)
    issues = nutrition_issues(basis,nutrients)
    return dict(url=url, title=title, basis=basis, nutrients=nutrients, issues=issues,
                sha256=hashlib.sha256(raw.encode()).hexdigest(), retrieved_at=TODAY)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fetch-web', action='store_true')
    args = ap.parse_args()
    index = source_index()
    db = sqlite3.connect(PRIVATE / 'Zindivo-Diet-History.sqlite')
    db.row_factory = sqlite3.Row
    rows = list(db.execute("SELECT id,name FROM observations WHERE kind='food_candidate' AND duplicate_of IS NULL ORDER BY id"))
    records = []
    for row in rows:
        url, status = match(row['name'], index)
        records.append(dict(observation_id=row['id'], original_name=row['name'], normalized_name=clean(row['name']), source_url=url, match_status=status))
    urls = sorted({r['source_url'] for r in records if r['source_url']})
    (RESEARCH / 'personal-food-matches.json').write_text(json.dumps(records, ensure_ascii=False, indent=2))
    results_path = RESEARCH / 'web-nutrient-results.json'
    if args.fetch_web:
        results = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            for i, result in enumerate(pool.map(fetch, urls), 1):
                results.append(result)
                # Save progress after every result; interruption must not lose research.
                results_path.write_text(json.dumps(results, ensure_ascii=False, indent=2))
                if i % 20 == 0:
                    print(f'Researched {i}/{len(urls)}', flush=True)
    results = json.loads(results_path.read_text()) if results_path.exists() else []
    for result in results:
        if 'nutrients' in result:
            result['issues']=nutrition_issues(result.get('basis'),result['nutrients'])
    usda = {f['fdcId']: f for f in json.loads((RESEARCH / 'usda-foods.json').read_text())}
    foods = []
    for name, fdc_id, aliases in USDA:
        food = usda[fdc_id]
        nutrients = {n['nutrient']['id']: n.get('amount') for n in food['foodNutrients']}
        foods.append(dict(id=f'usda-{fdc_id}', name=name, basis='100_g',
            kcal=nutrients.get(1008), protein=nutrients.get(1003), carbohydrate=nutrients.get(1005), fat=nutrients.get(1004), fiber=nutrients.get(1079),
            source_name='USDA FoodData Central, SR Legacy', source_url=f'https://fdc.nal.usda.gov/food-details/{fdc_id}/nutrients',
            source_description=food['description'], license='CC0-1.0', status='source_verified', aliases=aliases))
    recipes = json.loads((ROOT/'Scripts/Nutrition/ReferenceRecipes.json').read_text())
    recipe_results = []
    for recipe in recipes:
        assert recipe['final_weight_g'] > 0
        assert abs(sum(i['grams'] for i in recipe['ingredients']) + recipe['water_g'] - recipe['final_weight_g']) < .001
        totals = dict.fromkeys(['kcal','protein','carbohydrate','fat','fiber'], 0.0)
        ingredient_evidence = []
        for ingredient in recipe['ingredients']:
            source = usda[ingredient['fdc_id']]
            n = {v['nutrient']['id']:v.get('amount') for v in source['foodNutrients']}
            per100 = {k:n.get(i) for k,i in [('kcal',1008),('protein',1003),('carbohydrate',1005),('fat',1004),('fiber',1079)]}
            assert ingredient['grams'] > 0
            for key,value in per100.items():
                totals[key] = None if value is None or totals[key] is None else totals[key] + value * ingredient['grams']/100
            ingredient_evidence.append(dict(**ingredient,description=source['description'],per100g=per100,
                source_url=f"https://fdc.nal.usda.gov/food-details/{ingredient['fdc_id']}/nutrients"))
        per100 = {k:round(v*100/recipe['final_weight_g'],4) if v is not None else None for k,v in totals.items()}
        foods.append(dict(id=recipe['id'],name=recipe['name'],basis='100_g',**per100,
            source_name='Zindivo reference recipe · USDA ingredient calculation',
            source_url='https://fdc.nal.usda.gov/download-datasets/',
            source_description=recipe['weight_basis']+' '+recipe['assumptions'],
            license='CC0 ingredients; Zindivo reference composition',status='ingredient_estimate',aliases=recipe['aliases']))
        recipe_results.append(dict(**recipe,ingredient_evidence=ingredient_evidence,nutrients_per100g=per100))
    (RESEARCH/'calculated-recipes.json').write_text(json.dumps(recipe_results,ensure_ascii=False,indent=2))
    for r in results:
        if 'error' in r:
            continue
        n = r['nutrients']
        foods.append(dict(id='web-' + hashlib.sha256(r['url'].encode()).hexdigest()[:16], name=r['title'], basis=r['basis'],
            **{k: n.get(k) for k in ['kcal', 'protein', 'carbohydrate', 'fat', 'fiber']}, source_name='Dyt. Şeyda Ertaş',
            source_url=r['url'], source_description=r['title'], license='redistribution_not_verified',
            status='source_needs_review' if r['issues'] else 'table_complete_identity_review', aliases=[]))
    additional_path=RESEARCH/'additional-source-values.json'
    if additional_path.exists():
        foods.extend(json.loads(additional_path.read_text()))
    # Derived data have separate tables. Historical estimates and provenance are untouched.
    with db:
        db.executescript('''
        CREATE TABLE IF NOT EXISTS researched_foods(
          id TEXT PRIMARY KEY,name TEXT NOT NULL,basis TEXT CHECK(basis IN ('100_g','100_ml') OR basis IS NULL),
          kcal REAL,protein REAL,carbohydrate REAL,fat REAL,fiber REAL,
          source_name TEXT NOT NULL,source_url TEXT NOT NULL,source_description TEXT,
          license TEXT NOT NULL,status TEXT NOT NULL,researched_at TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS food_research_matches(
          observation_id INTEGER PRIMARY KEY REFERENCES observations(id),normalized_name TEXT,
          source_url TEXT,match_status TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS researched_food_aliases(
          food_id TEXT NOT NULL REFERENCES researched_foods(id),alias TEXT NOT NULL,
          PRIMARY KEY(food_id,alias));
        CREATE TABLE IF NOT EXISTS researched_recipe_definitions(
          food_id TEXT PRIMARY KEY REFERENCES researched_foods(id),recipe_json TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS researched_source_evidence(
          food_id TEXT PRIMARY KEY REFERENCES researched_foods(id),evidence_json TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS personal_food_resolution(
          observation_id INTEGER PRIMARY KEY REFERENCES observations(id),food_id TEXT REFERENCES researched_foods(id),
          status TEXT NOT NULL,reason TEXT NOT NULL);
        CREATE VIEW IF NOT EXISTS personal_unique_foods AS
          SELECT f.*,count(r.observation_id) AS matched_record_count
          FROM researched_foods f JOIN personal_food_resolution r ON r.food_id=f.id GROUP BY f.id;
        CREATE VIEW IF NOT EXISTS researched_foods_per_unit AS
          SELECT id,name,CASE basis WHEN '100_g' THEN 'g' WHEN '100_ml' THEN 'ml' END AS unit,
          kcal/100.0 AS kcal,protein/100.0 AS protein,carbohydrate/100.0 AS carbohydrate,
          fat/100.0 AS fat,fiber/100.0 AS fiber,source_name,source_url,status
          FROM researched_foods WHERE basis IS NOT NULL;
        ''')
        # These are script-owned derived tables. Rebuild atomically so corrected
        # matches cannot leave obsolete source rows or aliases in the current ledger.
        for table in ['personal_food_resolution','researched_source_evidence','researched_recipe_definitions',
                      'researched_food_aliases','food_research_matches','researched_foods']:
            db.execute(f'DELETE FROM {table}')
        for f in foods:
            cols=['id','name','basis','kcal','protein','carbohydrate','fat','fiber','source_name','source_url','source_description','license','status']
            db.execute('INSERT OR REPLACE INTO researched_foods VALUES (' + ','.join('?' for _ in range(14)) + ')',[f[k] for k in cols] + [TODAY])
            for alias in f['aliases']:
                db.execute('INSERT OR IGNORE INTO researched_food_aliases VALUES (?,?)',(f['id'],alias))
        for r in records:
            db.execute('INSERT OR REPLACE INTO food_research_matches VALUES (?,?,?,?)',
                       (r['observation_id'],r['normalized_name'],r['source_url'],r['match_status']))
        for recipe in recipe_results:
            db.execute('INSERT OR REPLACE INTO researched_recipe_definitions VALUES (?,?)',
                       (recipe['id'],json.dumps(recipe,ensure_ascii=False)))
        for result in results:
            if 'error' not in result:
                food_id='web-'+hashlib.sha256(result['url'].encode()).hexdigest()[:16]
                db.execute('INSERT OR REPLACE INTO researched_source_evidence VALUES (?,?)',
                           (food_id,json.dumps(result,ensure_ascii=False)))
        by_url={f['source_url']:f['id'] for f in foods if f['id'].startswith('web-')}
        for record in records:
            original=norm(record['original_name'])
            exact=record['normalized_name']
            options=[]
            for food in foods:
                if food['status']=='ingredient_estimate':
                    for alias in food['aliases']:
                        if ' '+alias+' ' in ' '+original+' ':
                            options.append((len(alias),food['id']))
                elif food['id'].startswith('usda-'):
                    for alias in food['aliases']:
                        if exact==alias:
                            options.append((len(alias),food['id']))
                elif food['id'].startswith('primary-'):
                    for alias in food['aliases']:
                        if ' '+alias+' ' in ' '+original+' ':
                            options.append((len(alias),food['id']))
            selected=max(options)[1] if options else by_url.get(record['source_url'])
            if selected and 'yagsiz' in original.split():
                oil_free=next((recipe['id'] for recipe in recipes if recipe.get('oil_free_variant_of')==selected),None)
                if oil_free:
                    selected=oil_free
            status=('ingredient_estimate' if selected.startswith('zindivo-') else 'source_candidate') if selected else 'unresolved'
            reason=('Explicit reference composition; not measured household food' if status=='ingredient_estimate'
                    else 'Historical food identity, recipe and preparation require review' if selected else record['match_status'])
            db.execute('INSERT OR REPLACE INTO personal_food_resolution VALUES (?,?,?,?)',
                       (record['observation_id'],selected,status,reason))
    (RESEARCH/'researched-foods.json').write_text(json.dumps(foods,ensure_ascii=False,indent=2))
    summary=dict(observations=len(records),distinct_original_names=len({r['original_name'] for r in records}),
        source_pages=len(urls),matched_observations=sum(bool(r['source_url']) for r in records),
        pending_observations=sum(not r['source_url'] for r in records),
        fetched_pages=len(results),source_foods=len(foods),
        complete_five_nutrients=sum(all(f[k] is not None for k in ['kcal','protein','carbohydrate','fat','fiber']) for f in foods),
        statuses=dict(collections.Counter(f['status'] for f in foods)),
        resolution=dict(db.execute('SELECT status,count(*) FROM personal_food_resolution GROUP BY status').fetchall()),
        distinct_food_references_used=db.execute('SELECT count(*) FROM personal_unique_foods').fetchone()[0],
        historical_rows_unchanged=True,shipped_catalog_unchanged=True)
    (RESEARCH/'research-summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2))
    unresolved=[dict(row) for row in db.execute('''SELECT m.observation_id,o.name,m.normalized_name,r.reason
        FROM personal_food_resolution r JOIN food_research_matches m USING(observation_id)
        JOIN observations o ON o.id=r.observation_id WHERE r.status='unresolved' ORDER BY m.normalized_name''')]
    (RESEARCH/'unresolved-foods.json').write_text(json.dumps(unresolved,ensure_ascii=False,indent=2))
    print(json.dumps(summary,ensure_ascii=False,indent=2),flush=True)


if __name__ == '__main__':
    main()
