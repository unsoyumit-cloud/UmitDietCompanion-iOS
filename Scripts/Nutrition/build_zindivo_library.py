#!/usr/bin/env python3
"""Reproducible Zindivo food library. Only CC0 USDA facts + original recipe models.
No personal conversations or third-party nutrition tables enter the shipped database.
Recipes are reference estimates with explicit ingredient quantities and assumed yield.
"""
from pathlib import Path
import hashlib,importlib.util,json,re,sqlite3,unicodedata
ROOT=Path(__file__).resolve().parents[2]
HERE=Path(__file__).resolve().parent
OUT=ROOT/'UmitDietCompanion/Resources/Nutrition'
VERSION='2026.12.08.1'
spec=importlib.util.spec_from_file_location('research',HERE/'research_personal_foods.py')
r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r)
USDA={f['fdcId']:f for f in json.loads((HERE/'USDAReferenceFoods.json').read_text())}
COFID=json.loads((HERE/'CoFIDReferenceFoods.json').read_text())['foods']
USDA.update({f['fdcId']:f for f in COFID})
RECIPES=json.loads((HERE/'ReferenceRecipes.json').read_text())

# Amounts are edible ingredient weights; prepared ingredients retain their specified
# USDA states. These are original reference compositions, not household measurements.
def recipe(key,name,category,items,water=0,aliases=(),weight=1000,notes=''):
    RECIPES.append(dict(id='zindivo-recipe-'+key,name=name,category=category,aliases=list(aliases),
      final_weight_g=weight,water_g=water,ingredients=[dict(fdc_id=i,grams=g) for i,g in items.items()],
      method='ingredient_estimate',weight_basis='Assumed edible finished weight; not a measured household recipe.',
      assumptions='All listed added fat is retained. Cooking loss and nutrient retention are not measured. '+notes))

# Soups, solids, salads and breads are different recipes; oil-free variants are retained.
recipe('mercimek-corbasi','Mercimek çorbası','soup',{172421:350,170394:60,170000:50,170440:50,171413:20,170459:20},450,aliases=['lentil soup'])
recipe('ezogelin','Ezogelin çorbası','soup',{172421:250,170287:100,168878:50,170000:50,170459:30,171413:20},550)
recipe('yayla','Yayla çorbası','soup',{171284:300,168878:120,168894:20,171287:40,173410:20},500)
recipe('domates-corbasi','Domates çorbası','soup',{170050:500,172217:150,168894:25,173410:20,170000:30},275)
recipe('kabak-corbasi','Kabak çorbası (kremasız)','soup',{169292:500,172217:100,170000:60,170440:100,171413:20},220,aliases=['kabak corbasi'])
recipe('brokoli-corbasi','Brokoli çorbası (kremasız)','soup',{169967:450,172217:150,170440:100,170000:50,171413:20},230)
recipe('mantar-corbasi','Mantar çorbası','soup',{169252:350,172217:250,168894:25,173410:20,170000:50},305)
recipe('sebze-corbasi','Sebze çorbası','soup',{170394:150,170440:150,169292:150,169967:100,170000:50,171413:20},380)
recipe('dugun-corbasi','Düğün çorbası','soup',{168667:200,171284:150,168894:25,173410:20,171287:40,167747:15},550)
recipe('tavuk-sehriye-corbasi','Şehriyeli tavuk çorbası','soup',{171477:180,169737:150,170394:70,170000:30,171413:15,172884:300},255,aliases=['tavuklu sehriyeli corba'])
recipe('tarhana-corbasi','Tarhana çorbası (referans tarif)','soup',{168894:80,171284:100,170050:200,170000:40,170427:60,171413:20},500,notes='Fermented flour-yogurt-vegetable mixture approximated from its ingredients; not a branded dry tarhana.')
recipe('iskembe-corbasi','İşkembe çorbası','soup',{174769:300,171284:100,168894:25,173410:20,171287:35,167747:20},500)
recipe('acili-eksili-corba','Acılı ekşili çorba','soup',{171477:130,169252:100,170394:80,171287:80,169698:20,173469:20,171413:10},560)
# Main dishes
recipe('kiymali-kofte','Izgara köfte','main',{174034:800,174924:80,170000:70,171287:50},aliases=['kofte'])
recipe('kadinbudu','Kadınbudu köfte','main',{174034:500,168878:200,171287:120,168894:80,170000:50,171413:50},aliases=['kadin budu kofte'])
recipe('firin-kofte','Fırın köfte','main',{174034:720,174924:100,170000:100,171287:60,171413:20})
recipe('icli-kofte','İçli köfte (kızartılmış)','main',{170287:350,168894:100,174034:280,170000:120,170187:50,171413:100})
recipe('cig-kofte','Çiğ köfte (etsiz)','main',{170287:650,170459:100,170000:100,171413:60,170416:30,167747:60},aliases=['cigkofte'])
recipe('fellah-kofte','Fellah köftesi','main',{170287:650,168894:100,170050:150,171413:40,170459:30,170416:30})
recipe('eksili-kofte','Ekşili köfte','main',{174034:250,168878:100,170440:200,170394:100,170000:60,171413:20,167747:30},240)
recipe('adana','Adana kebap (et kısmı)','main',{172544:900,170106:40,170000:40,171400:20},aliases=['adana'])
recipe('urfa','Urfa kebap (et kısmı)','main',{172544:900,170427:40,170000:40,171400:20})
recipe('et-sote','Et sote','main',{168667:650,170050:150,170427:100,170000:70,171413:30})
recipe('tas-kebabi','Tas kebabı','main',{168667:550,170440:200,170000:70,170050:80,170459:20,171413:30},50)
recipe('tavuk-sote','Tavuk sote','main',{171477:600,170050:180,170427:100,170000:80,171413:40})
recipe('et-doner','Et döner (ekmeksiz referans)','main',{168667:700,172544:250,171413:30,170000:20},notes='Roasted beef/lamb reference, not a specific restaurant or branded doner.')
recipe('tavuk-doner','Tavuk döner (ekmeksiz referans)','main',{172388:800,171477:150,171413:30,170000:20})
recipe('iskender','İskender kebap','main',{168667:450,174915:220,171284:200,170050:80,173410:50})
recipe('beyti','Beyti kebap','main',{174034:450,174915:250,171284:180,170050:80,173410:40})
recipe('tantuni','Tantuni (dürüm)','main',{168667:450,174915:300,170050:100,170000:100,171413:50})
recipe('cag-kebabi','Cağ kebabı (et kısmı)','main',{172544:500,172510:450,171400:30,170000:20})
recipe('kuru-fasulye','Kuru fasulye (etsiz)','main',{175203:720,170050:100,170000:70,170459:30,171413:30},50)
recipe('etli-fasulye','Etli kuru fasulye','main',{175203:570,168667:200,170050:90,170000:60,170459:25,171413:25},30)
recipe('nohut-yemegi','Nohut yemeği','main',{173757:720,170050:100,170000:70,170459:30,171413:30},50)
recipe('barbunya-pilaki','Barbunya pilaki','main',{173736:650,170394:100,170050:100,170000:70,171413:40,170459:20},20)
recipe('kapuska','Kapuska (etsiz)','main',{169975:750,170050:100,170000:60,170459:30,171413:35},25)
recipe('kiymali-kapuska','Kapuska (kıymalı)','main',{169975:550,174034:200,170050:100,170000:70,170459:30,171413:25},25)
recipe('turulu','Türlü','main',{169292:200,169229:200,170440:200,169141:150,170050:130,170000:70,171413:35,170459:15})
recipe('biber-dolmasi','Biber dolması (zeytinyağlı)','main',{170427:400,168878:380,170000:80,170050:90,171413:40,170416:10})
recipe('kabak-dolmasi','Kabak dolması (kıymalı)','main',{169292:450,174034:200,168878:200,170000:50,170050:70,171413:30})
recipe('yaprak-sarma','Yaprak sarma (zeytinyağlı)','main',{169393:200,168878:600,170000:80,171413:70,167747:30,170416:20})
recipe('etli-yaprak-sarma','Etli yaprak sarma','main',{169393:200,168878:350,174034:300,170000:70,170050:50,171413:30},aliases=['etli yaprak dolmasi'])
recipe('karniyarik','Karnıyarık','main',{169229:550,174034:250,170050:100,170000:60,171413:40})
recipe('imam-bayildi','İmam bayıldı','main',{169229:600,170050:200,170000:120,171413:80})
recipe('musakka','Patlıcan musakka','main',{169229:550,174034:250,170050:100,170000:60,171413:40})
recipe('hunkar','Hünkar beğendi','main',{168667:400,169229:350,172217:150,168894:30,173410:30,170845:40})
recipe('alinazik','Ali nazik','main',{174034:400,169229:350,171304:200,173410:30,170050:20})
recipe('mucver','Mücver','main',{169292:500,171287:200,168894:150,170000:60,172233:20,171413:70})
recipe('manti','Mantı (yoğurtlu)','main',{169737:450,174034:180,171284:300,173410:35,170459:35},notes='Cooked pasta/ground-beef filling reference; ingredient weights include yogurt and butter sauce.')
recipe('manti-sossuz','Mantı (sossuz)','main',{169737:700,174034:260,170000:40})
recipe('falafel','Falafel','main',{173757:650,170000:150,170416:50,168894:60,171413:90})
recipe('pirinc-nohut','Nohutlu pilav','main',{168878:700,173757:250,173410:40},10)
recipe('sehriyeli-pilav','Şehriyeli pilav','main',{168878:750,169737:200,173410:40},10)
recipe('arpa-sehriye-pilav','Arpa şehriye pilavı','main',{169737:900,170050:50,173410:40},10,aliases=['eriste'])
recipe('firin-makarna','Fırın makarna','main',{169737:650,172217:200,170845:100,173410:30,168894:20})
recipe('patates-oturtma','Patates oturtma','main',{170440:550,174034:250,170000:80,170050:80,171413:40})
recipe('kumpir','Kumpir (peynirli temel)','main',{170440:800,173410:60,170845:140},notes='No sausage, mayonnaise or optional toppings included.')
recipe('karides-guvec','Karides güveç','main',{171971:600,170050:200,170427:80,170845:70,173410:50})
recipe('karides-tereyag','Tereyağlı karides','main',{171971:900,173410:80,167747:20})
recipe('hamsi-tava','Hamsi tava','main',{174182:800,168894:100,171413:100},notes='Raw fish ingredient reference; final weight is assumed. Bone removal and frying uptake vary.')
recipe('midye-tava','Midye tava','main',{174217:700,168894:160,171287:60,171413:80})
recipe('midye-dolma','Midye dolma (kabuksuz)','main',{174217:300,168878:550,170000:80,171413:60,167747:10})
recipe('arnavut-cigeri','Arnavut ciğeri','main',{168626:800,168894:100,171413:100})
recipe('susurluk-tost','Susurluk tostu (peynirli referans)','main',{174924:600,173420:300,173410:40,170459:60},aliases=['normal susurluk tostu'],notes='Feta is a cheese proxy; no sausage, salami or meat is included.')
recipe('hamburger','Hamburger (peynirsiz temel)','main',{174924:380,174034:400,170457:100,169249:50,170000:40,170459:30})
recipe('karisik-tost','Karışık tost (referans)','main',{174924:550,170845:230,170604:160,173410:30,170459:30})
# Original bread/pastry compositions; all yields and oil retention are assumptions.
recipe('lavas','Lavaş','bread',{168894:650,171413:20},330,weight=900,notes='Input mass 1000 g, assumed baked yield 900 g; includes water loss.')
recipe('bazlama','Bazlama','bread',{168894:600,171284:100,171413:20},280,weight=950)
recipe('simit','Simit','bread',{168894:580,169412:150,169655:25,171413:25},220,weight=850)
recipe('ramazan-pide','Ramazan pidesi','bread',{168894:600,171284:100,171287:50,169412:20},230,weight=900,aliases=['tirnak pide','pastane pidesi'])
recipe('lahmacun','Lahmacun','bread',{174915:500,174034:250,170050:100,170000:100,170427:30,170416:20},aliases=['findik lahmacun'])
recipe('kiymali-pide','Kıymalı pide','bread',{174915:500,174034:350,170050:70,170000:60,171413:20})
recipe('kasarli-pide','Kaşarlı pide (mozzarella referansı)','bread',{174915:600,170845:350,173410:50})
recipe('kusbasili-pide','Kuşbaşılı pide','bread',{174915:500,168667:350,170050:70,170427:50,171413:30})
recipe('peynirli-borek','Peynirli börek','bread',{172791:600,173420:220,171287:80,171413:100})
recipe('kiymali-borek','Kıymalı börek','bread',{172791:550,174034:300,170000:60,171413:90})
recipe('ispanakli-borek','Ispanaklı börek','bread',{172791:500,168463:300,173420:80,170000:40,171413:80})
recipe('patatesli-borek','Patatesli börek','bread',{172791:500,170440:350,170000:50,171413:100})
recipe('sigara-borek','Sigara böreği','bread',{172791:550,173420:300,171413:150},aliases=['kalem borek','ucgen borek'])
recipe('su-borek','Su böreği (referans)','bread',{169737:550,173420:250,171287:100,173410:100})
recipe('gozleme','Peynirli gözleme','bread',{174915:650,173420:300,173410:50})
recipe('patates-gozleme','Patatesli gözleme','bread',{174915:550,170440:350,170000:40,173410:60})
recipe('peynir-pogaca','Peynirli poğaça','bread',{168894:450,173420:150,171287:100,173410:150,172217:150},weight=900)
recipe('acma','Açma','bread',{168894:500,173410:150,172217:250,169655:50,171287:50},weight=900)
recipe('pisi','Pişi','bread',{168894:600,171284:100,171413:120},180,weight=900)
# Salads and breakfast
recipe('cacik','Cacık','salad',{171284:500,168409:300,171413:10},190)
recipe('kuru-cacik','Kuru cacık','salad',{171304:650,168409:320,171413:20,172233:10})
recipe('haydari','Haydari','salad',{171304:850,173420:70,171413:60,172233:20})
recipe('humus','Humus','salad',{173757:650,168604:150,171413:60,167747:90},50)
recipe('piyaz','Piyaz (tahinsiz)','salad',{175203:600,170457:180,170000:120,171413:40,167747:40,170416:20})
recipe('patlican-ezme','Köz patlıcan salatası','salad',{169229:700,170050:180,170000:60,171413:40,167747:20},aliases=['patlican ezme'])
recipe('acili-ezme','Acılı ezme','salad',{170457:550,170427:150,170000:150,170459:60,171413:40,167747:30,170416:20})
recipe('gavurdagi','Gavurdağı salatası','salad',{170457:450,168409:200,170000:100,170187:150,171413:50,167747:50})
recipe('kisir','Kısır','salad',{170287:650,170457:100,170000:70,170459:60,171413:60,170416:30,167747:30})
recipe('mercimek-koftesi','Mercimek köftesi','salad',{172421:500,170287:250,170000:100,171413:60,170459:40,170416:30,167747:20})
recipe('rus-salatasi','Rus salatası (mayonezli referans)','salad',{170440:400,170394:150,170420:150,171287:50,171413:150,167747:30,171284:70},notes='Mayonnaise approximated by egg/oil/lemon; not a branded product.')
recipe('pancar-sehriye-salata','Pancarlı şehriye salatası','salad',{169737:500,169146:300,170000:80,171413:50,167747:50,170416:20})
recipe('tuna-meze','Yoğurtlu ton balığı mezesi','salad',{173709:500,171304:400,171413:50,167747:30,172233:20})
recipe('menemen','Menemen','eggs',{171287:450,170050:350,170427:100,170000:50,171413:50})
recipe('omlet','Omlet (sade)','eggs',{171287:900,172217:50,173410:50})
recipe('mantarlı-omlet','Mantarlı omlet','eggs',{171287:700,169252:240,173410:60})
recipe('cilbir','Çılbır','eggs',{173424:450,171284:500,173410:50},aliases=['pose yumurta yogurtlu'])
recipe('sahanda-yumurta','Sahanda yumurta','eggs',{171287:950,173410:50})
# Desserts: original illustrative recipes, not brand-specific nutrition labels.
recipe('sutlac','Sütlaç','dessert',{172217:700,168878:180,169655:100,169698:20})
recipe('muhallebi','Muhallebi','dessert',{172217:800,169655:140,169698:60})
recipe('kazandibi','Kazandibi','dessert',{172217:750,169655:170,169698:70,173410:10})
recipe('tavuk-gogsu-tatli','Tavuk göğsü tatlısı','dessert',{172217:750,169655:150,169698:70,171477:30})
recipe('keskül','Keşkül','dessert',{172217:700,170567:80,169655:160,169698:60})
recipe('irmik-helva','İrmik helvası','dessert',{168933:300,169655:300,173410:150,172217:150},100)
recipe('kabak-tatlisi','Kabak tatlısı (cevizli referans)','dessert',{168449:650,169655:300,170187:50})
recipe('baklava','Baklava (cevizli referans)','dessert',{172791:350,170187:180,173410:180,169655:240},50)
recipe('fistikli-baklava','Baklava (fıstıklı referans)','dessert',{172791:350,170184:180,173410:180,169655:240},50)
recipe('kunefe','Künefe (referans)','dessert',{172791:300,170845:250,173410:150,169655:250},50,notes='Shredded wheat pastry approximated with phyllo ingredient; not measured kunefe.')
recipe('kadayif','Tel kadayıf (cevizli referans)','dessert',{172791:400,170187:150,173410:150,169655:250},50,notes='Shredded pastry approximated with phyllo ingredient.')
recipe('cekme-helva','Çekme helva (referans)','dessert',{168894:400,169655:400,173410:200})
recipe('asure','Aşure (referans)','dessert',{170287:250,173757:130,175203:100,169655:180,174665:60,171726:60,170187:40},180,notes='Cooked wheat approximated with cooked bulgur; not measured asure.')
recipe('revanı','Revani (referans)','dessert',{168933:250,171287:150,171284:150,169655:300,171413:100},50)
recipe('kek','Tam buğday kek (az şekerli referans)','dessert',{168893:300,171287:200,172217:250,169655:100,171413:150},weight=900)
recipe('yulaf-bal-kurabiye','Yulaflı ballı kurabiye','dessert',{169705:350,168894:200,169640:200,173410:150,171287:100},weight=900)
recipe('cikolatali-pasta','Çikolatalı pasta (referans)','dessert',{168894:220,171287:180,172217:200,169655:180,173410:120,169593:40,170859:60},weight=950)
recipe('lokma','Lokma (şerbetli referans)','dessert',{168894:350,169655:400,171413:150},100)

# Additional variants identified while reviewing the remaining historical labels.
recipe('kusleme','Küşleme (yağsız kuzu loin referansı)','main',{172492:980,171413:20},aliases=['kusleme'],notes='USDA lean lamb loin is a proxy for grilled lamb tenderloin; exact cut/fat varies.')
recipe('pizza-margherita','Pizza Margherita (referans)','main',{174915:500,170050:180,170845:270,171413:50},aliases=['napoli pizza'],notes='Baked bread/tomato/mozzarella composition; not a restaurant size or brand.')
recipe('pizza-mantar','Mantarlı pizza (referans)','main',{174915:450,170050:150,170845:230,169252:130,171413:40},aliases=['mantarli napoli pizza'])
recipe('sushi-somon','Somonlu suşi (referans)','main',{168878:650,175168:200,168409:80,173469:30,169655:40},aliases=['somonlu susi'],notes='Uses cooked salmon reference, no raw-fish identity claim; no tempura or mayonnaise.')
recipe('sushi-sebze','Sebzeli suşi (referans)','main',{168878:650,171705:150,168409:130,173469:30,169655:40},aliases=['sushi','susi'])
recipe('tulumlu-salata','Peynirli yeşil salata (feta referansı)','salad',{169249:300,170457:250,168409:200,173420:180,171413:40,167747:30},aliases=['tulumlu salata'],notes='Feta is only a cheese reference, not a measured tulum variety.')
recipe('otlu-yogurt','Yoğurtlu ıspanak-ot mezesi (referans)','salad',{168463:600,171284:380,171413:20},aliases=['yogurtlu ot yemegi'],notes='Known spinach variant only; does not identify unknown wild greens.')
recipe('coleslaw','Yoğurtlu lahana salatası','salad',{169975:500,170393:150,171284:300,171413:30,167747:20},aliases=['coleslaw','yogurtlu salata'])
recipe('terbiyeli-corba','Terbiyeli çorba (yoğurt-un-yumurta)','soup',{171284:300,168894:30,171287:60,173410:20,167747:20},570)
recipe('hindi-az-yag','Hindi göğsü (az yağlı)','main',{174516:980,171413:20},aliases=['zeytinyaginda pismis hindi gogus'])
recipe('cheddar-fume','Cheddarlı füme dana eti (referans)','main',{170604:700,170899:300},aliases=['cheddarli fume et'])
recipe('buharda-sebze','Haşlanmış sebze karışımı','produce',{169967:350,170397:350,170394:300},aliases=['sebze haslama'])
recipe('firin-patates','Fırın patates (az yağlı)','main',{170440:970,171413:30},aliases=['firin patates'])
recipe('zeytinyagli-ekmek','Zeytinyağlı ekmek','bread',{174924:900,171413:100})

recipe('et-sis','Et şiş (dana bonfile referansı)','main',{170237:970,171413:20,170000:10})
# Review every existing definition, then add Turkish cooked-dish reference compositions.
update_spec=importlib.util.spec_from_file_location('turkish_update',HERE/'turkish_library_update.py')
update_module=importlib.util.module_from_spec(update_spec);update_spec.loader.exec_module(update_module)
update_module.update(RECIPES)

# Direct USDA references: category, display names and search aliases are ours.
BASICS=[]
for name,fdc,aliases in r.USDA:
    if fdc in {172217,171890,173190,168746,174815,173662,174568}:continue
    cat='main'
    if any(x in name.lower() for x in ['elma','mandalina','muz','karpuz','avokado','badem','kaju','ceviz','çekirdeği','hurma','incir','domates','salatalık','brokoli','karnabahar']):cat='produce'
    if 'Yoğurt' in name:cat='dairy'
    if 'Yumurta' in name:cat='eggs'
    if any(x in name for x in ['Zeytinyağı','Tereyağı','Bal','zeytin','Reçel']):cat='sides'
    if 'ekme' in name:cat='bread'
    name={171284:'Yoğurt',173424:'Haşlanmış yumurta',169096:'Yeşil zeytin',168409:'Salatalık',170457:'Domates',172688:'Tam buğday ekmeği',174924:'Beyaz ekmek'}.get(fdc,name)
    BASICS.append((name,fdc,cat,aliases))
BASICS += [
 ('Beyaz peynir (feta referansı)',173420,'dairy',['beyaz peynir']),('Lor peyniri (ricotta referansı)',170851,'dairy',['lor']),
 ('Kaşar tipi peynir (mozzarella referansı)',170845,'dairy',['kasar peyniri','dil peyniri','cecil','tel peyniri']),
 ('Cheddar peyniri',170899,'dairy',['cheddar']),('Süzme yoğurt',171304,'dairy',[]),
 ('Fındık',170581,'produce',[]),('Yer fıstığı',172430,'produce',[]),('Antep fıstığı',170184,'produce',[]),
 ('Portakal',169097,'produce',[]),('Üzüm',174683,'produce',[]),('Kavun',169092,'produce',[]),('Çilek',167762,'produce',[]),
 ('Mango',169910,'produce',[]),('Nar',169134,'produce',[]),('Havuç',170393,'produce',[]),('Soğan',170000,'produce',[]),
 ('Yeşil biber',170427,'produce',[]),('Maydanoz',170416,'produce',[]),('Dereotu',172233,'produce',[]),
 ('Marul',169249,'produce',[]),('Lahana',169975,'produce',[]),('Pancar (haşlanmış)',169146,'produce',[]),
 ('Semizotu',169274,'produce',[]),('Ispanak (haşlanmış)',168463,'produce',[]),('Mantar (haşlanmış)',169252,'produce',[]),
 ('Patlıcan, tuzsuz haşlanmış',169229,'produce',['haslanmis patlican']),('Bezelye (haşlanmış)',170420,'produce',[]),
 ('Taze fasulye (haşlanmış)',169141,'produce',[]),('Bakla (haşlanmış)',173753,'produce',[]),('Börülce (haşlanmış)',173759,'produce',[]),
 ('Yulaf ezmesi',169705,'cereal',[]),('Toz şeker',169655,'sides',[]),('Tahin',168604,'sides',[]),
 ('Kaju ezmesi (tuzlu)',168597,'sides',['cashew butter']),('Limon suyu',167747,'sides',[]),('Sirke',173469,'sides',[]),
 ('Çikolata (sütlü)',167587,'dessert',[]),('Bitter çikolata (%70–85)',170273,'dessert',[]),
 ('Dondurma (vanilyalı)',167575,'dessert',[]),('Haşlanmış makarna',169737,'main',[]),
 ('Karides (haşlanmış)',171971,'main',[]),('Kalamar (kızartılmış)',171982,'main',[]),
 ('Tavuk kanat (fırında, derili)',173630,'main',[]),('Kuzu pirzola (yağsız loin referansı)',172492,'main',[]),
 ('Haşlanmış mısır',169999,'main',[]),('Lavaş (USDA pita referansı)',174915,'bread',[]),
 ('Ekşi maya tipi ekmek (USDA French bread referansı)',172675,'bread',['eksi maya ekmek']),
]


# Verified additions selected from the same official USDA release.
for addition in json.loads((HERE/'EverydayFoodExpansion.json').read_text()):
    BASICS.append((addition['name'], addition['fdcId'], addition['category'], addition['aliases']))


def category_for(recipe):
    if recipe.get('category'):return recipe['category']
    if recipe['id']=='zindivo-recipe-tahinli-piyaz':return 'salad'
    n=r.norm(recipe['name'])
    if 'corba' in n:return 'soup'
    if any(w in n for w in ['salata','yogurtlu','tarator','atom']):return 'salad'
    return 'main'


def build():
    OUT.mkdir(parents=True,exist_ok=True)
    foods=[];ingredients={};recipe_meta=[]
    def evidence(fdc):
        f=USDA[fdc];ingredients[fdc]=f
        return f
    def common(fid,name,cat,n,method,source,url,aliases,notes):
        assert n['kcal'] is not None and all(n[k] is not None for k in ['protein','carbohydrate','fat'])
        assert all(v is None or 0<=v<=(1000 if k=='kcal' else 100) for k,v in n.items()),name
        return dict(id=fid,name=name,category=cat,aliases=list(dict.fromkeys(aliases)),unit='g',gramsPerUnit=1,defaultQuantity=100,
          caloriesPer100g=round(n['kcal'],4),proteinPer100g=round(n['protein'],4),carbohydratesPer100g=round(n['carbohydrate'],4),fatPer100g=round(n['fat'],4),fiberPer100g=round(n['fiber'],4) if n['fiber'] is not None else None,
          sourceName=source,sourceURL=url,method=method,referenceNotes=notes)
    for name,fdc,cat,aliases in {entry[1]:entry for entry in BASICS}.values():
        f=evidence(fdc)
        food=common('zindivo-usda-'+str(fdc),name,cat,f['nutrients'],'reference_food','USDA FoodData Central',f'https://fdc.nal.usda.gov/food-details/{fdc}/nutrients',aliases,f['description']+'. Edible weight; not a branded or household measurement.')
        if fdc==173424:food.update(unit='Piece',gramsPerUnit=50,defaultQuantity=1)
        if fdc==169096:food.update(unit='Piece',gramsPerUnit=2.7,defaultQuantity=5)
        if fdc in {173420,170851,170845,172492,174915,172675}:
            food['method']='reference_proxy'
            food['referenceNotes']+=' Proxy for the named Turkish product/cut; not its measured composition.'
        if fdc==169677:food['category']='other'
        if fdc in {170287,168878,170440,169737,169999}:food['category']='sides'
        foods.append(food)
    for f in COFID:
        evidence(f['fdcId'])
        food=common('zindivo-cofid-'+f['sourceCode'],f['name'],'main',f['nutrients'],'reference_food',f['sourceName'],f['sourceURL'],['red split lentils cooked'] if f['sourceCode']=='13-658' else ['red split lentils dry'],f['description']+'. '+f['sampleDescription']+'. '+f['carbohydrateBasis']+' Fibre: '+f['fiberBasis']+'.')
        foods.append(food)
    # Explicit generic proxy: not a verified Turkish bakery recipe or assumed piece weight.
    f=evidence(174915)
    foods.append(common('zindivo-proxy-tombik-bread','Tombik ekmek (pita referansı)','bread',
        f['nutrients'],'reference_proxy','USDA FoodData Central',
        'https://fdc.nal.usda.gov/food-details/174915/nutrients',
        ['tombik','tombik ekmegi','doner ekmegi','döner ekmeği','pita','gobit','göbit'],
        'Generic white pita proxy, not a measured tombik recipe. Enter weighed grams; no fixed piece weight is assumed.'))
    for recipe in RECIPES:
        totals=dict.fromkeys(['kcal','protein','carbohydrate','fat','fiber'],0.0)
        detail=[]
        for item in recipe['ingredients']:
            f=evidence(item['fdc_id']);assert item['grams']>0
            for k,v in f['nutrients'].items():totals[k]=None if v is None or totals[k] is None else totals[k]+v*item['grams']/100
            detail.append(dict(**item,source_description=f['description']))
        assert recipe['final_weight_g']>0
        per100={k:v*100/recipe['final_weight_g'] if v is not None else None for k,v in totals.items()}
        cat=category_for(recipe)
        notes=recipe['weight_basis']+' '+recipe['assumptions']
        if any(i['fdc_id']<0 for i in recipe['ingredients']):notes+=' Ingredient nutrients include Public Health England CoFID 2021 (OGL v3.0); source carbohydrate conventions differ.'
        food=common(recipe['id'],recipe['name'],cat,per100,'recipe_estimate','Zindivo reference recipe','https://fdc.nal.usda.gov/download-datasets/',recipe['aliases'],notes)
        if cat=='soup':food.update(unit='Bowl',gramsPerUnit=250,defaultQuantity=1)
        elif cat in {'main','salad'}:food.update(unit='Plate',gramsPerUnit=200,defaultQuantity=1)
        # Do not invent a universal 50-g piece for bread, pastry and desserts.
        elif cat in {'dessert','bread'}:food.update(unit='g',gramsPerUnit=1,defaultQuantity=100)
        if recipe.get('serving_grams'):food.update(unit=recipe['serving_unit'],gramsPerUnit=recipe['serving_grams'],defaultQuantity=1)
        if food['unit']!='g':food['referenceNotes']+=' Serving weight is an estimate; weighing in grams is preferred.'
        if recipe['id']=='zindivo-recipe-kadinbudu':food.update(unit='Piece',gramsPerUnit=70,defaultQuantity=1)
        foods.append(food);recipe_meta.append({**recipe,"ingredients":detail})
    label_foods=json.loads((HERE/'ManufacturerFoodReferences.json').read_text())
    for food in label_foods:
        assert food['method']=='manufacturer_label' and food['sourceURL'].startswith('https://www.pinar.com.tr/')
        assert food['unit']=='g' and food['gramsPerUnit']==1 and food['fiberPer100g'] is None
        assert food['name'].startswith('Pınar ') and food['id'].startswith('zindivo-label-')
    foods.extend(label_foods)
    # Similar foods must not masquerade as synonyms of a different recipe/product.
    unsafe_aliases={'eriste','tulumlu salata','dil peyniri','cecil','tel peyniri'}
    for food in foods:
        food['aliases']=[a for a in food['aliases'] if r.norm(a) not in unsafe_aliases]

    user_path=HERE/'UserFoodReferences.json'
    user_foods=json.loads(user_path.read_text()) if user_path.exists() else []
    for food in user_foods:
        assert food['method']=='user_provided' and food['sourceName']=='Zindivo user-provided reference' and food['sourceURL'] is None
        assert food['id'].startswith('zindivo-userref-')
        for key in ['caloriesPer100g','proteinPer100g','carbohydratesPer100g','fatPer100g','fiberPer100g']:
            assert food[key] is None and key=='fiberPer100g' or isinstance(food[key],(int,float)) and 0<=food[key]<=(1000 if key=='caloriesPer100g' else 100)
    foods.extend(user_foods)
    for food in foods:
        food['reviewDate']='2026-12-08'
        food['reviewStatus']={'reference_food':'source_record_checked','reference_proxy':'substitute_reference','recipe_estimate':'modeled_reference','manufacturer_label':'label_reference','user_provided':'user_supplied_unverified'}[food['method']]
        if food['method']=='recipe_estimate':
            food['recipeIngredientSources']=sorted({USDA[i['fdc_id']].get('sourceName','USDA FoodData Central') for i in next(r for r in RECIPES if r['id']==food['id'])['ingredients']})
    assert len(foods)==len({f['id'] for f in foods})
    assert len({r.norm(f['name']) for f in foods})==len(foods)
    # Public JSON export and the payload read by the app are generated together.
    exported=ROOT/'Documentation/Food-Library';exported.mkdir(exist_ok=True)
    (exported/'Zindivo-Food-Library.json').write_text(json.dumps(foods,ensure_ascii=False,indent=2)+'\n')
    path=OUT/'ZindivoFoodLibrary.sqlite';tmp=path.with_suffix('.building')
    if tmp.exists():tmp.unlink()
    db=sqlite3.connect(tmp)
    db.executescript('''PRAGMA user_version=1; PRAGMA foreign_keys=ON;
      CREATE TABLE metadata(key TEXT PRIMARY KEY,value TEXT NOT NULL);
      CREATE TABLE foods(id TEXT PRIMARY KEY,name TEXT NOT NULL,category TEXT NOT NULL,method TEXT NOT NULL,
        kcal_per100g REAL NOT NULL,protein_per100g REAL NOT NULL,carbohydrate_per100g REAL NOT NULL,fat_per100g REAL NOT NULL,fiber_per100g REAL,
        serving_unit TEXT NOT NULL,grams_per_serving REAL NOT NULL,default_quantity REAL NOT NULL,payload TEXT NOT NULL);
      CREATE TABLE ingredients(fdc_id INTEGER PRIMARY KEY,description TEXT NOT NULL,nutrients_json TEXT NOT NULL,source_url TEXT NOT NULL);
      CREATE TABLE recipe_definitions(food_id TEXT PRIMARY KEY REFERENCES foods(id),definition_json TEXT NOT NULL);
      CREATE TABLE aliases(food_id TEXT NOT NULL REFERENCES foods(id),alias TEXT NOT NULL,PRIMARY KEY(food_id,alias));
      CREATE VIEW per_gram AS SELECT id,name,kcal_per100g/100 AS kcal,protein_per100g/100 AS protein,
        carbohydrate_per100g/100 AS carbohydrate,fat_per100g/100 AS fat,fiber_per100g/100 AS fiber FROM foods;
    ''')
    for f in foods:
        db.execute('INSERT INTO foods VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',(f['id'],f['name'],f['category'],f['method'],f['caloriesPer100g'],f['proteinPer100g'],f['carbohydratesPer100g'],f['fatPer100g'],f['fiberPer100g'],f['unit'],f['gramsPerUnit'],f['defaultQuantity'],json.dumps(f,ensure_ascii=False,separators=(',',':'))))
        db.executemany('INSERT INTO aliases VALUES (?,?)',[(f['id'],a) for a in f['aliases']])
    for fdc,f in sorted(ingredients.items()):
        db.execute('INSERT INTO ingredients VALUES (?,?,?,?)',(fdc,f['description'],json.dumps(f['nutrients']),f.get('sourceURL',f'https://fdc.nal.usda.gov/food-details/{fdc}/nutrients')))
    db.executemany('INSERT INTO recipe_definitions VALUES (?,?)',[(p['id'],json.dumps(p,ensure_ascii=False)) for p in recipe_meta])
    meta={'version':VERSION,'owner':'Zindivo','food_count':str(len(foods)),'recipe_count':str(len(recipe_meta)),
      'user_provided_count':str(len(user_foods)),
      'manufacturer_label_count':str(len(label_foods)),
      'data_license':'USDA facts: CC0-1.0; CoFID 2021: Open Government Licence v3.0 (contains public sector information); original Zindivo recipe estimates; attributed manufacturer facts; user-provided references.',
      'source_release':'USDA SR Legacy April 2018; Public Health England CoFID 2021 red split lentils','personal_records_included':'false','research_tables_included':'false',
      'units':'All nutrient values per 100 g edible food. No implicit g/ml conversion.',
      'recipe_notice':'Recipe nutrition and serving weights are estimates, not measured household recipes.'}
    db.executemany('INSERT INTO metadata VALUES (?,?)',sorted(meta.items()));db.commit()
    assert db.execute('PRAGMA integrity_check').fetchone()[0]=='ok'
    assert not db.execute('PRAGMA foreign_key_check').fetchall()
    db.execute('VACUUM');db.close();tmp.replace(path)
    (exported/'library-summary.json').write_text(json.dumps(dict(**meta,sha256=hashlib.sha256(path.read_bytes()).hexdigest()),indent=2)+'\n')
    print(json.dumps(meta,ensure_ascii=False,indent=2))
    return foods

if __name__=='__main__':build()
