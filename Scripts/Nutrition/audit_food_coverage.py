#!/usr/bin/env python3
"""Local inventory audit only. Does not invent nutrition values or modify shipped foods."""
from pathlib import Path
import json, collections, unicodedata
ROOT=Path(__file__).resolve().parents[2]
foods=json.loads((ROOT/'Documentation/Food-Library/Zindivo-Food-Library.json').read_text())
def norm(s):
 return ''.join(c for c in unicodedata.normalize('NFD',s.replace('ı','i').lower()) if unicodedata.category(c)!='Mn')
def matches(f,q):
 hay=norm(' '.join([f['name']]+f['aliases']))
 return all(w in hay for w in norm(q).split())
# A proposed everyday-food checklist, not a claim to encompass all Turkish cuisine.
candidates={
 'Ekmek ve tamamlayıcılar':['beyaz ekmek','tam buğday ekmeği','tombik','lavaş','bazlama','çavdar ekmeği','kepek ekmeği','tost ekmeği','sandviç ekmeği','hamburger ekmeği','galeta','grissini'],
 'Kahvaltı ve süt ürünleri':['beyaz peynir','kaşar peyniri','lor','tulum peyniri','labne','krem peynir','süzme peynir','yoğurt','süzme yoğurt','kefir','sucuk','pastırma','sucuklu yumurta','tahin pekmez'],
 'Tahıllar ve bakliyat':['yulaf','granola','müsli','mısır gevreği','kinoa','karabuğday','chia','keten tohumu','bulgur','pirinç','nohut','mercimek','kırmızı fasulye'],
 'Meyve ve atıştırmalık':['elma','muz','hurma','armut','şeftali','kayısı','erik','kivi','ananas','kuru kayısı','kuru üzüm','leblebi','patlamış mısır','pirinç patlağı','kabak çekirdeği','ay çekirdeği','fındık','ceviz'],
 'Sebze ve eklemeler':['domates','salatalık','biber','roka','tere','turp','pazı','enginar','bamya','patates kızartması','turşu','kornişon','ketçap','mayonez','hardal','nar ekşisi','pekmez','fındık ezmesi'],
 'Türk yemekleri':['bezelye','kuru fasulye','nohut yemeği','biber dolması','yaprak sarma','karnıyarık','imam bayıldı','mantı','tavuk döner','et döner','tavuk şiş','mercimek çorbası','ezogelin','tarhana','şehriye çorbası','bamya yemeği','enginar yemeği','türlü','sucuklu tost','tavuklu sandviç'],
 'Birleşik yemek şablonları':['tombik tavuk döner','ekmek arası köfte','tavuk dürüm','et dürüm','döner dürüm','peynirli sandviç','ton balıklı sandviç','kahvaltı tabağı']}
rows=[]
for group,queries in candidates.items():
 for q in queries:
  found=[f for f in foods if matches(f,q)]
  rows.append({'group':group,'query':q,'searchStatus':'match_requires_review' if found else 'not_found','matches':[{'id':f['id'],'name':f['name'],'method':f.get('method')} for f in found]})
counts=collections.Counter(f['category'] for f in foods)
methods=collections.Counter(f.get('method') for f in foods)
units=collections.Counter(f['unit'] for f in foods)
blank_alias=sum(not f['aliases'] for f in foods)
recipe_piece50=[f for f in foods if f.get('method')=='recipe_estimate' and f['unit']=='Piece' and f['gramsPerUnit']==50]
unknown_fiber=sum(f.get('fiberPer100g') is None for f in foods)
risks=[
 {'query':'erişte','problem':'Arpa şehriye pilavı kaydına bağlanan erişte adı, farklı bir yemeği seçtirebilir.','action':'Erişteyi bağımsız tarif olarak doğrula; bu aliası kaldır.'},
 {'query':'tulumlu salata','problem':'Feta referanslı peynirli salataya eşleniyor; tulum peynirinin doğrulandığı anlamına gelmez.','action':'Peynir türünü bileşen olarak seçtir veya yaklaşık eşleşmeyi açıkça etiketle.'},
 {'query':'dil peyniri / çeçil / tel peyniri','problem':'Mozzarella referanslı kaşar kaydının aliasları. Bunlar aynı ürün değildir.','action':'Ayrı referanslar araştır; kesin eşanlamlı olarak sunma.'},
 {'query':'normal Susurluk tostu','problem':'Yalnızca peynirli referansa yönleniyor; olası et/sucuk/sos içerikleri temsil edilmiyor.','action':'İçerikleri değiştirilebilir şablona dönüştür.'},
 {'query':'lavaş','problem':'Hem doğrudan pita referansı hem de ayrı lavaş tarif modeli var.','action':'Silmeden önce kapsam/isim ayrımını netleştir; gerçek alternatifleri koru.'}]
report={'catalogCount':len(foods),'categories':dict(counts),'methods':dict(methods),'units':dict(units),'emptyAliases':blank_alias,'unknownFiber':unknown_fiber,'checklist':rows,'piece50RecipeIDs':[f['id'] for f in recipe_piece50],'aliasReview':risks}
out=ROOT/'Documentation/Food-Library/Audit';out.mkdir(exist_ok=True)
(out/'coverage-audit.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
missing=[r for r in rows if r['searchStatus']=='not_found']
lines=['# Zindivo yemek kütüphanesi kapsam incelemesi','',
 'Bu rapor yerel kütüphaneyi tarar. Yeni besin değeri üretmez ve uygulamadaki kayıtları değiştirmez. Liste günlük kullanım için önerilen bir kontrol listesidir; tüm Türk mutfağını kapsama iddiası taşımaz. Arama eşleşmesi bir besinin tam olarak mevcut veya doğrulanmış olduğu anlamına gelmez; tarif içinde geçen adlar da eşleşebilir.','',
 '## Mevcut dağılım','', '| Kategori | Kayıt |','|---|---:|']
lines += [f'| {k} | {v} |' for k,v in sorted(counts.items())]
lines += ['',f'Toplam: **{len(foods)}**. {blank_alias} kayıtta ek arama adı yok. {unknown_fiber} kayıtta lif bilinmiyor; sıfır kabul edilmemeli.',
 f'Kontrol listesindeki {len(rows)} sorgunun {len(missing)} tanesi mevcut ad/alias aramasında sonuç vermiyor. Sonuç veren {len(rows)-len(missing)} sorgu da birebir besin/tarif uyumu için gözden geçirilmeli.','',
 '## Önce düzeltilecek veri kalitesi konuları','',
 f'1. **Porsiyonlar:** {len(recipe_piece50)} tarifte “Piece” = 50 g. Simit, lahmacun, börek ve sütlü tatlılara aynı adet ağırlığını atamak güvenilir bir ev ölçüsü değildir. Yeni girişlerde gramı öne çıkar; ancak doğrulanmış ölçü varsa adet/dilim/kase ekle. Eski öğünlerin kaydedilmiş gramlarını geriye dönük değiştirme.',
 '2. **Yaklaşık eşleşmeler:** Aşağıdaki adlar doğrudan eşanlamlı gibi görünmemeli.',
 '3. **Tek yiyecek / yemek ayrımı:** Örneğin “pazı” araması yoğurtlu pazıyı bulur ama bağımsız pazı kaydı bulunduğu anlamına gelmez.',
 '4. **Kategori dengesi:** Ana yemekler yoğun; süt ürünleri, tahıl çeşitleri ve ek sos/atıştırmalık kayıtları önce tamamlanmalı. İçecekler ayrı Liquids kütüphanesinde olduğundan bu envanterde süt/kefir eksikliği iki bölüm birlikte kontrol edilmeden kesin ürün eksikliği sayılmamalı.','',
 '| Arama / ad | Sorun | Öneri |','|---|---|---|']
lines += [f"| {r['query']} | {r['problem']} | {r['action']} |" for r in risks]
lines += ['','## Eklenmesi veya ayrı kayıt olarak araştırılması gerekenler','',
 'Aşağıdakiler aramada bulunamadı. Veri eklenmeden önce ürün/tarif kimliği, pişmiş/çiğ ve yağlı/yağsız ayrımı, kaynak ve porsiyon tanımı doğrulanmalı. Benzer bir tarifin içeriğinde bulunabilirler.','']
for group in candidates:
 qs=[r['query'] for r in missing if r['group']==group]
 lines += [f'### {group}','', ', '.join(qs) if qs else 'Aramada sonuç vermeyen sorgu yok; eşleşme türlerini ayrıca incele.', '']
lines += ['## Öncelikli uygulama sırası','',
 '**P0 — Güvenilir giriş:** adet=50 g varsayımlarını incele; yaklaşık aliasları ayır; gram/porsiyon bilgisini seçim sırasında açık göster.','',
 '**P1 — Günlük temel besinler:** ekmek çeşitleri, peynir çeşitleri, yaygın meyveler, kuruyemişler ve soslar. İlk paket için yaklaşık 30–40 bağımsız kayıt hedeflenebilir; sayı uğruna yakın ürünleri aynı kabul etme.','',
 '**P2 — Birleşik yemekler:** tombik tavuk döner, dürüm ve sandviçleri düzenlenebilir bileşen şablonları olarak kur. Ekmeğin, etin ve sosun miktarları ayrı olsun; ayrıca birleşik yemek kalorisi ekleyip iki kez sayma.','',
 '**P3 — Kullanımdan öğrenme:** sonuçsuz aramaları cihazda tut; kullanıcıya listeyi görme/silme olanağı sağla. Bu raporda izleme eklenmedi.','',
 '**Her yeni kayıtta:** kalori, protein, karbonhidrat, yağ, varsa lif; 100 g temeli; kaynak bağlantısı; doğrudan veri / tarif tahmini / yaklaşık eşleşme ayrımı; doğrulanmışsa ek ölçüler. Bilinmeyenleri sıfırla doldurma.','',
 '## Porsiyon incelemesine alınan 50 g/adet tarifleri','']
lines += [f"- {f['name']}" for f in recipe_piece50]
(out/'Food-Library-Coverage-Review-2026-11-06.md').write_text('\n'.join(lines)+'\n')
assert len({r['query'] for r in rows})==len(rows)
assert sum(counts.values())==len(foods)
assert all(all(matches(next(f for f in foods if f['id']==m['id']),r['query']) for m in r['matches']) for r in rows)
print(json.dumps({'foods':len(foods),'checklistQueries':len(rows),'noSearchResult':len(missing),'emptyAliases':blank_alias,'unverified50gPieceRecipes':len(recipe_piece50),'categories':dict(counts)},ensure_ascii=False,indent=2))
