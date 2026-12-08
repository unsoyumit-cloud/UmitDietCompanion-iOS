# Zindivo yemek kütüphanesi kapsam incelemesi

Bu rapor yerel kütüphaneyi tarar. Yeni besin değeri üretmez ve uygulamadaki kayıtları değiştirmez. Liste günlük kullanım için önerilen bir kontrol listesidir; tüm Türk mutfağını kapsama iddiası taşımaz. Arama eşleşmesi bir besinin tam olarak mevcut veya doğrulanmış olduğu anlamına gelmez; tarif içinde geçen adlar da eşleşebilir.

## Mevcut dağılım

| Kategori | Kayıt |
|---|---:|
| bread | 25 |
| cereal | 1 |
| dairy | 6 |
| dessert | 21 |
| eggs | 7 |
| main | 112 |
| other | 1 |
| produce | 41 |
| salad | 33 |
| sides | 11 |
| soup | 15 |

Toplam: **273**. 155 kayıtta ek arama adı yok. 2 kayıtta lif bilinmiyor; sıfır kabul edilmemeli.
Kontrol listesindeki 103 sorgunun 60 tanesi mevcut ad/alias aramasında sonuç vermiyor. Sonuç veren 43 sorgu da birebir besin/tarif uyumu için gözden geçirilmeli.

## Önce düzeltilecek veri kalitesi konuları

1. **Porsiyonlar:** 38 tarifte “Piece” = 50 g. Simit, lahmacun, börek ve sütlü tatlılara aynı adet ağırlığını atamak güvenilir bir ev ölçüsü değildir. Yeni girişlerde gramı öne çıkar; ancak doğrulanmış ölçü varsa adet/dilim/kase ekle. Eski öğünlerin kaydedilmiş gramlarını geriye dönük değiştirme.
2. **Yaklaşık eşleşmeler:** Aşağıdaki adlar doğrudan eşanlamlı gibi görünmemeli.
3. **Tek yiyecek / yemek ayrımı:** Örneğin “pazı” araması yoğurtlu pazıyı bulur ama bağımsız pazı kaydı bulunduğu anlamına gelmez.
4. **Kategori dengesi:** Ana yemekler yoğun; süt ürünleri, tahıl çeşitleri ve ek sos/atıştırmalık kayıtları önce tamamlanmalı. İçecekler ayrı Liquids kütüphanesinde olduğundan bu envanterde süt/kefir eksikliği iki bölüm birlikte kontrol edilmeden kesin ürün eksikliği sayılmamalı.

| Arama / ad | Sorun | Öneri |
|---|---|---|
| erişte | Arpa şehriye pilavı kaydına bağlanan erişte adı, farklı bir yemeği seçtirebilir. | Erişteyi bağımsız tarif olarak doğrula; bu aliası kaldır. |
| tulumlu salata | Feta referanslı peynirli salataya eşleniyor; tulum peynirinin doğrulandığı anlamına gelmez. | Peynir türünü bileşen olarak seçtir veya yaklaşık eşleşmeyi açıkça etiketle. |
| dil peyniri / çeçil / tel peyniri | Mozzarella referanslı kaşar kaydının aliasları. Bunlar aynı ürün değildir. | Ayrı referanslar araştır; kesin eşanlamlı olarak sunma. |
| normal Susurluk tostu | Yalnızca peynirli referansa yönleniyor; olası et/sucuk/sos içerikleri temsil edilmiyor. | İçerikleri değiştirilebilir şablona dönüştür. |
| lavaş | Hem doğrudan pita referansı hem de ayrı lavaş tarif modeli var. | Silmeden önce kapsam/isim ayrımını netleştir; gerçek alternatifleri koru. |

## Eklenmesi veya ayrı kayıt olarak araştırılması gerekenler

Aşağıdakiler aramada bulunamadı. Veri eklenmeden önce ürün/tarif kimliği, pişmiş/çiğ ve yağlı/yağsız ayrımı, kaynak ve porsiyon tanımı doğrulanmalı. Benzer bir tarifin içeriğinde bulunabilirler.

### Ekmek ve tamamlayıcılar

çavdar ekmeği, kepek ekmeği, tost ekmeği, sandviç ekmeği, hamburger ekmeği, galeta, grissini

### Kahvaltı ve süt ürünleri

tulum peyniri, labne, krem peynir, süzme peynir, kefir, sucuk, pastırma, sucuklu yumurta, tahin pekmez

### Tahıllar ve bakliyat

granola, müsli, mısır gevreği, kinoa, karabuğday, chia, keten tohumu, kırmızı fasulye

### Meyve ve atıştırmalık

armut, şeftali, kayısı, erik, kivi, ananas, kuru kayısı, kuru üzüm, leblebi, patlamış mısır, pirinç patlağı, ay çekirdeği

### Sebze ve eklemeler

roka, turp, enginar, bamya, patates kızartması, turşu, kornişon, ketçap, hardal, nar ekşisi, pekmez, fındık ezmesi

### Türk yemekleri

bamya yemeği, enginar yemeği, sucuklu tost, tavuklu sandviç

### Birleşik yemek şablonları

tombik tavuk döner, ekmek arası köfte, tavuk dürüm, et dürüm, döner dürüm, peynirli sandviç, ton balıklı sandviç, kahvaltı tabağı

## Öncelikli uygulama sırası

**P0 — Güvenilir giriş:** adet=50 g varsayımlarını incele; yaklaşık aliasları ayır; gram/porsiyon bilgisini seçim sırasında açık göster.

**P1 — Günlük temel besinler:** ekmek çeşitleri, peynir çeşitleri, yaygın meyveler, kuruyemişler ve soslar. İlk paket için yaklaşık 30–40 bağımsız kayıt hedeflenebilir; sayı uğruna yakın ürünleri aynı kabul etme.

**P2 — Birleşik yemekler:** tombik tavuk döner, dürüm ve sandviçleri düzenlenebilir bileşen şablonları olarak kur. Ekmeğin, etin ve sosun miktarları ayrı olsun; ayrıca birleşik yemek kalorisi ekleyip iki kez sayma.

**P3 — Kullanımdan öğrenme:** sonuçsuz aramaları cihazda tut; kullanıcıya listeyi görme/silme olanağı sağla. Bu raporda izleme eklenmedi.

**Her yeni kayıtta:** kalori, protein, karbonhidrat, yağ, varsa lif; 100 g temeli; kaynak bağlantısı; doğrudan veri / tarif tahmini / yaklaşık eşleşme ayrımı; doğrulanmışsa ek ölçüler. Bilinmeyenleri sıfırla doldurma.

## Porsiyon incelemesine alınan 50 g/adet tarifleri

- Lavaş
- Bazlama
- Simit
- Ramazan pidesi
- Lahmacun
- Kıymalı pide
- Kaşarlı pide (mozzarella referansı)
- Kuşbaşılı pide
- Peynirli börek
- Kıymalı börek
- Ispanaklı börek
- Patatesli börek
- Sigara böreği
- Su böreği (referans)
- Peynirli gözleme
- Patatesli gözleme
- Peynirli poğaça
- Açma
- Pişi
- Sütlaç
- Muhallebi
- Kazandibi
- Tavuk göğsü tatlısı
- Keşkül
- İrmik helvası
- Kabak tatlısı (cevizli referans)
- Baklava (cevizli referans)
- Baklava (fıstıklı referans)
- Künefe (referans)
- Tel kadayıf (cevizli referans)
- Çekme helva (referans)
- Aşure (referans)
- Revani (referans)
- Tam buğday kek (az şekerli referans)
- Yulaflı ballı kurabiye
- Çikolatalı pasta (referans)
- Lokma (şerbetli referans)
- Zeytinyağlı ekmek
