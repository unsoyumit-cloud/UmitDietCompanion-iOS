"""2026-12 Turkish coverage and source-semantics review.
New dishes are original cooked-ingredient reference compositions, not measured recipes.
All quantities below are edible grams; no foreign prepared-dish values are relabeled.
"""
def update(recipes):
    byid={r['id']:r for r in recipes}
    # Red split lentils have their own measured CoFID record instead of generic whole lentils.
    for key in ['mercimek-corbasi','ezogelin','mercimek-koftesi']:
        recipe=byid['zindivo-recipe-'+key]
        for i in recipe['ingredients']:
            if i['fdc_id']==172421:i['fdc_id']=-13658
        recipe['assumptions']+=' Red split lentils use CoFID 2021 code 13-658. Carbohydrate is a mixture of source conventions, not an exact standardized total.'
    # Exact product/preparation mismatches found by reviewing all source descriptions.
    for key in ['hunkar','alinazik','patlican-ezme','yogurtlu-patlican']:
        recipe=byid['zindivo-recipe-'+key]
        recipe['assumptions']+=' Boiled eggplant is a nutrient proxy for roasted eggplant; roasting water loss is not measured.'
    # Mayonnaise was previously approximated with oil/egg although a true reference is available.
    byid['zindivo-recipe-rus-salatasi']['ingredients']=[{'fdc_id':i,'grams':g} for i,g in {170440:400,170394:150,170420:150,171009:220,168558:80}.items()]
    byid['zindivo-recipe-rus-salatasi']['assumptions']='Cooked vegetables, reference mayonnaise and drained pickle; actual brand and recipe vary.'
    # Approximate cooked starch is no longer described as the true traditional dough.
    for key in ['manti','manti-sossuz','su-borek','kunefe','kadayif','asure']:
        byid['zindivo-recipe-'+key]['assumptions']+=' Substitute ingredient model: pasta/phyllo/bulgur is not the authentic dough, kadayif or wheat. Treat as approximate.'
    additions=[]
    def add(key,name,cat,items,water=0,aliases=(),portion=200,notes=''):
        assert key not in {r['id'].removeprefix('zindivo-recipe-') for r in recipes+additions},key
        mass=sum(items.values())+water
        additions.append(dict(id='zindivo-recipe-'+key,name=name,category=cat,aliases=list(aliases),final_weight_g=mass,water_g=water,
          ingredients=[dict(fdc_id=i,grams=g) for i,g in items.items()],method='ingredient_estimate',
          weight_basis='Original finished-dish composition from edible ingredients in the stated preparation. Finished weight equals ingredient weights plus retained water.',
          assumptions='Reference estimate, not a laboratory analysis or an official standard recipe. Prepared meat, grains and pulses use cooked weights. Added fat is fully retained. No extra bread, sauces or accompaniments. '+notes,
          review_status='modeled_reference',serving_unit='Bowl' if cat=='soup' else 'Plate',serving_grams=portion))
    # Soups: boiled pulses/grains and retained water, not dry weights treated as cooked.
    add('yesil-mercimek-corbasi','Yeşil mercimek çorbası','soup',{172421:350,170000:60,170394:70,170459:20,171413:20},480,portion=250)
    add('eristeli-yesil-mercimek-corbasi','Erişteli yeşil mercimek çorbası','soup',{172421:300,169737:120,170000:50,170459:20,171413:20},490,portion=250,notes='Cooked pasta is an erişte proxy.')
    add('pirinc-corbasi','Pirinç çorbası','soup',{168878:300,170050:120,170000:50,171413:20},510,portion=250)
    add('bulgur-corbasi','Bulgur çorbası','soup',{170287:300,170050:120,170000:50,170459:20,171413:20},490,portion=250)
    add('sehriye-corbasi','Şehriye çorbası','soup',{169737:300,170050:120,170459:20,171413:20},540,portion=250)
    add('yogurtlu-nohut-corbasi','Yoğurtlu nohut çorbası','soup',{173757:250,171284:300,168878:100,173410:15},335,portion=250)
    add('yogurtlu-bugday-corbasi','Yoğurtlu buğday çorbası (bulgur referansı)','soup',{170287:250,171284:350,173757:100,173410:15},285,portion=250,aliases=['ayran asi','ayran aşı'],notes='Cooked bulgur proxies whole wheat; not an exact aşurelik wheat recipe.')
    add('ispanak-corbasi','Ispanak çorbası','soup',{168463:350,172217:150,170000:50,168894:20,171413:20},410,portion=250)
    add('pazi-corbasi','Pazı çorbası','soup',{170401:350,171284:200,168878:100,170000:50,171413:20},280,portion=250)
    add('havuc-corbasi','Havuç çorbası','soup',{170394:400,172217:150,170000:50,171413:20},380,portion=250)
    add('patates-corbasi','Patates çorbası','soup',{170440:350,172217:150,170000:50,173410:20},430,portion=250)
    add('karnabahar-corbasi','Karnabahar çorbası','soup',{170397:400,172217:150,170000:50,171413:20},380,portion=250)
    add('kereviz-corbasi','Kereviz çorbası','soup',{169987:350,170440:100,172217:150,170000:50,171413:20},330,portion=250)
    add('misir-corbasi','Mısır çorbası','soup',{169999:350,172217:200,170000:50,173410:20},380,portion=250)
    add('tavuk-suyu-corbasi','Tavuk suyu çorbası (pirinçli)','soup',{171477:150,168878:180,172884:500,170394:80,171413:10},80,portion=250)
    add('nohutlu-sebze-corbasi','Nohutlu sebze çorbası','soup',{173757:220,170394:100,169292:100,170050:100,170000:50,171413:20},410,portion=250)
    # Everyday Turkish vegetable dishes, meat/olive-oil variants explicitly distinct.
    for key,name,vegetable in [('pirasa','Pırasa',168426),('ispanak','Ispanak',168463),('pazi','Pazı',170401),('kereviz','Kereviz',169987),('brokoli','Brokoli',169967),('mantar','Mantar',169252)]:
        add('kiymali-'+key,name+' yemeği (kıymalı)','main',{vegetable:650,174034:160,170000:70,170050:80,171413:20,170459:20})
    add('bezelye-etsiz','Bezelye yemeği (etsiz)','main',{170420:650,170440:120,170394:80,170000:60,170459:30,171413:30},30)
    add('etli-nohut','Etli nohut','main',{173757:580,168667:180,170050:100,170000:70,170459:20,171413:25},25)
    add('tavuklu-nohut','Tavuklu nohut','main',{173757:580,171477:180,170050:100,170000:70,170459:20,171413:25},25)
    add('etli-barbunya','Etli barbunya','main',{173736:580,168667:180,170050:100,170000:70,170459:20,171413:25},25)
    add('kiymali-mercimek','Yeşil mercimek yemeği (kıymalı)','main',{172421:600,174034:150,170050:100,170000:70,170459:25,171413:25},30)
    add('etli-taze-fasulye','Etli taze fasulye','main',{169141:600,168667:180,170050:100,170000:70,171413:25,170459:25})
    add('etli-kabak','Etli kabak yemeği','main',{169292:600,168667:180,170050:100,170000:70,171413:25,170459:25})
    add('etli-pirasa','Etli pırasa','main',{168426:600,168667:180,170394:100,170000:70,171413:25},25)
    add('etli-karnabahar','Etli karnabahar','main',{170397:600,168667:180,170050:100,170000:70,171413:25,170459:25})
    add('zeytinyagli-enginar','Zeytinyağlı enginar','main',{168386:600,170420:120,170394:100,170000:70,171413:40,167747:30},40)
    add('zeytinyagli-bakla','Zeytinyağlı bakla (kuru bakla referansı)','main',{173753:700,170000:120,170050:80,171413:40,167747:30,172233:10},20,notes='Cooked mature fava beans; not fresh green fava pods.')
    add('borulce-yemegi','Börülce yemeği (kuru börülce)','main',{173759:700,170050:130,170000:90,171413:30,170459:30},20)
    add('pirincli-kabak','Kabak yemeği (pirinçli)','main',{169292:600,168878:150,170050:100,170000:70,171413:30,170459:20},30)
    add('firin-sebze','Fırında karışık sebze','main',{169292:250,170397:200,170394:200,170440:200,170427:100,171413:50})
    add('patlican-kebabi','Patlıcan kebabı (referans)','main',{169229:500,172544:300,170050:100,170427:60,171413:40})
    add('orman-kebabi','Orman kebabı','main',{168667:350,170440:250,170420:200,170394:100,170000:60,171413:25,170459:15})
    add('coban-kavurma','Çoban kavurma','main',{168667:650,170050:150,170427:100,170000:70,171413:30})
    add('sac-kavurma','Saç kavurma (dana eti)','main',{168667:750,170000:90,170427:80,170050:50,171413:30},aliases=['sac kavurma','saç kavurma'])
    add('et-haslama','Et haşlama (sebzeli)','main',{168667:400,170440:250,170394:150,170000:80,172884:120})
    add('tavuk-haslama','Tavuk haşlama (sebzeli)','main',{171451:400,170440:250,170394:150,170000:80,172884:120})
    add('tavuk-kapama','Tavuk kapama (pilavlı referans)','main',{171450:400,168878:450,170000:70,173410:30,172884:50})
    add('tavuklu-turlu','Tavuklu türlü','main',{171477:300,169292:180,169141:150,170440:150,170050:100,170000:70,171413:30,170459:20})
    add('etli-turlu','Etli türlü','main',{168667:300,169292:180,169141:150,170440:150,170050:100,170000:70,171413:30,170459:20})
    add('mantarli-et','Mantarlı et sote','main',{168667:500,169252:300,170050:100,170000:70,171413:30})
    # Rice, bulgur and pasta accompaniments.
    for key,name,items in [
      ('domatesli-pilav','Domatesli pirinç pilavı',{168878:750,170050:200,173410:30,170000:20}),
      ('sebzeli-bulgur','Sebzeli bulgur pilavı',{170287:650,170050:120,170427:80,170000:60,171413:40,170459:20,170394:30}),
      ('yesil-mercimekli-bulgur','Yeşil mercimekli bulgur pilavı',{170287:600,172421:300,170000:60,171413:40}),
      ('patlicanli-pilav','Patlıcanlı pirinç pilavı',{168878:650,169229:250,170050:40,170000:30,171413:30}),
      ('mantarli-pilav','Mantarlı pilav',{168878:650,169252:250,170000:60,173410:40}),
      ('domatesli-makarna','Domates soslu makarna',{169737:750,170050:180,171413:30,170000:40}),
      ('kiymali-makarna','Kıymalı makarna',{169737:600,174034:200,170050:120,170000:50,171413:30}),
      ('peynirli-makarna','Peynirli makarna (feta referansı)',{169737:750,173420:200,173410:50}),
      ('yogurtlu-makarna','Yoğurtlu makarna',{169737:650,171284:320,173410:30}),
      ('sebzeli-makarna','Sebzeli makarna',{169737:650,169292:100,169967:100,170050:100,171413:30,170000:20}),
      ('patates-puresi','Patates püresi (sütlü)',{170440:800,172217:150,173410:50})]: add(key,name,'sides',items)
    # Salads, mezze, breakfast and bread-based meals.
    add('roka-salata','Roka salatası','salad',{169387:500,170457:250,170000:100,171413:40,167747:80},30)
    add('yesil-salata','Yeşil salata (yağsız)','salad',{169249:400,169387:200,168409:250,170416:50,167747:100})
    add('nohut-salata','Nohut salatası','salad',{173757:600,170457:150,168409:100,170000:60,170416:30,171413:30,167747:30})
    add('yesil-mercimek-salata','Yeşil mercimek salatası','salad',{172421:600,170457:150,168409:100,170000:60,170416:30,171413:30,167747:30})
    add('patates-salata','Patates salatası (mayonezsiz)','salad',{170440:700,170000:120,170416:50,171413:40,167747:60,170427:30})
    add('yogurtlu-havuc','Yoğurtlu havuç salatası (mayonezsiz)','salad',{170394:550,171284:400,171413:30,172233:20})
    add('yogurtlu-pancar','Yoğurtlu pancar salatası','salad',{169146:550,171284:420,171413:20,172233:10})
    add('yogurtlu-brokoli','Yoğurtlu brokoli','salad',{169967:600,171284:370,171413:20,172233:10})
    add('yogurtlu-karnabahar','Yoğurtlu karnabahar','salad',{170397:600,171284:370,171413:20,172233:10})
    add('cevizli-biber','Cevizli biber ezmesi (referans)','salad',{170427:400,170187:250,174924:150,170459:80,171413:80,167747:40},notes='Sweet pepper/tomato paste reference, not a measured muhammara or acuka.')
    add('cevizli-haydari','Cevizli haydari','salad',{171304:750,170187:120,173420:70,171413:40,172233:20})
    add('tahinli-kabak','Tahinli kabak mezesi','salad',{169292:650,171284:200,168604:100,167747:40,172233:10})
    add('biberli-yumurta','Biberli yumurta','eggs',{171287:600,170427:350,171413:50},portion=150)
    add('peynirli-omlet','Peynirli omlet (feta referansı)','eggs',{171287:750,173420:200,173410:50},portion=150)
    add('ispanakli-omlet','Ispanaklı omlet','eggs',{171287:650,168463:300,173410:50},portion=150)
    add('patatesli-yumurta','Patatesli yumurta','eggs',{171287:500,170440:450,171413:50},portion=150)
    add('peynirli-menemen','Peynirli menemen (feta referansı)','eggs',{171287:350,170050:300,170427:100,170000:50,173420:150,171413:50},portion=200)
    add('yumurtali-ekmek','Yumurtalı ekmek','bread',{174924:500,171287:350,172217:100,171413:50},portion=100)
    add('tavuk-doner-tombik','Tombik ekmekte tavuk döner (pita referansı)','main',{172388:450,174915:350,170457:100,169249:50,171413:30,170000:20},portion=250,aliases=['tombik tavuk doner','tavuk döner ekmek arası'],notes='Bread and döner are generic proxies. No mayonnaise, fries or extra sauce.')
    add('et-doner-durum','Et döner dürüm (pita referansı)','main',{168667:450,174915:350,170457:100,169249:50,171413:30,170000:20},portion=250)
    add('tavuk-doner-durum','Tavuk döner dürüm (pita referansı)','main',{172388:450,174915:350,170457:100,169249:50,171413:30,170000:20},portion=250)
    add('kofte-ekmek','Köfte ekmek (referans)','main',{174034:400,174924:350,170457:120,169249:70,170000:50,171413:10},portion=250)
    add('tavuklu-sandvic','Tavuklu sandviç (mayonezsiz)','main',{171477:400,172688:350,170457:150,169249:100},portion=250)
    add('peynirli-sandvic','Beyaz peynirli sandviç (feta referansı)','main',{172688:400,173420:250,170457:200,168409:150},portion=200)
    add('patatesli-gozleme-peynir','Patatesli peynirli gözleme (referans)','bread',{174915:500,170440:250,173420:200,173410:50},portion=150,notes='Pita is a dough proxy, not measured gözleme dough.')
    add('ispanakli-gozleme','Ispanaklı gözleme (referans)','bread',{174915:550,168463:300,173420:100,173410:50},portion=150,notes='Pita is a dough proxy.')
    add('un-helvasi','Un helvası (referans)','dessert',{168894:300,173410:180,169655:300},220,portion=100)
    add('irmik-tatlisi','Sütlü irmik tatlısı','dessert',{172217:700,168933:100,169655:140},60,portion=150)
    recipes.extend(additions)
    for r in recipes:
        r.setdefault('review_status','modeled_reference')
        r.setdefault('review_date','2026-12-08')
        r.setdefault('carbohydrate_basis','Source conventions retained; USDA by difference, CoFID monosaccharide equivalents where used.')
    return additions
