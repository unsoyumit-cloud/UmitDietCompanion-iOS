## # Ümit Diet Companion — Hesaplama Envanteri ve L2'ye Geçiş Planı

- **İncelenen kaynak:** `UmitDietCompanion(20261029-143329).zip`
- **Belge türü:** Mevcut kod envanteri ve mimari geçiş belgesi
- **Durum:** İlk envanter — geçiş henüz uygulanmış değildir
- **Amaç:** Her hesaplamanın nerede bulunduğunu, kim tarafından kullanıldığını, hangi veriye dayandığını ve hedef L2 motoruna nasıl taşınacağını kayıt altına almak.

> **Kanıt kuralı:** Bu belge, incelenen ZIP içindeki Swift kaynak koduna dayanır. Bir dosyada hesaplama yapılması, onun bütün ekranlar tarafından kullanıldığı anlamına gelmez. Çağrı referansı kaynakta bulunamadığında bu durum açıkça belirtilmiştir. L1 veri kaynağı için “doğrudan” ifadesi, kodun ham kayıtları/HealthKit örneklerini okuduğunu; “dolaylı” ifadesi ise hesabın HealthStore, ViewModel, kullanıcı kaydı veya önceden hazırlanmış bir bağlamdan aldığı değerleri kullandığını belirtir.

## 1. Kabul edilen hedef mimari

```text
Apple Health / Garmin / uygulama içi kayıtlar
                    |
                    v
              L1Repository
          (ham ve kaynak kayıtları)
                    |
                    v
       Alan bazlı L2 hesaplama motorları
  L2SleepEngine | L2ActivityEngine | L2HeartEngine
     L2BodyEngine | L2NutritionEngine | L2LiquidsEngine
                    |
                    v
               L2Repository
       (standartlaştırılmış L2 sonuçları)
                    |
                    v
     ViewModel / ince sunum-koordinasyon katmanı
                    |
                    v
             SwiftUI ekranları
```

### Mimari kurallar

1. **L1Repository**, kaynaklardan gelen ham verilerin saklandığı ve yeniden okunabildiği katmandır. Ham veri, L2 hesaplama sonucu ile karıştırılmaz.
2. **L2 motorları**, kendi alanlarının metriklerini hesaplayan tek yetkili yer olacaktır. Ekranlar ve kartlar sağlık metriğini yeniden hesaplamaz.
3. **L2Repository**, L2 motorlarının ürettiği standart sonuçların ortak ve kalıcı deposudur. Her ekran veya kart için ayrı L2 repository açılmaz.
4. ViewModel'ler tarih aralığı, seçili görünüm (günlük/haftalık/aylık), yüklenme/hata durumu ve sunum modelini yönetebilir; metrik hesaplama kurallarının sahibi olmaz.
5. HealthStore geçiş boyunca mevcut ekranları kırmadan korunabilir. Hedefte ya ince bir koordinasyon/facade görevi kalır ya da sorumlulukları aşamalı olarak ViewModel/servislere ayrılır. **HealthStore, ikinci bir hesaplama motoru veya ikinci bir doğruluk kaynağı olarak kalmamalıdır.**
6. Bir Garmin endpoint'i otomatik olarak bir L2 motoru demek değildir. Motorlar endpoint adına göre değil, metrik alanına ve ortak hesaplama kurallarına göre düzenlenir.
7. Haftalık/aylık sonuçların tümü önceden kalıcılaştırılmak zorunda değildir. Toplulaştırma kuralları L2 alanına aittir; sonuçlar yalnızca yeniden kullanım, izlenebilirlik veya performans gerekçesi olduğunda ayrıca saklanır.
8. Bir metrik L2'ye taşınmadan önce mevcut davranış, birimler, zaman penceresi, kaynak önceliği ve eksik veri davranışı kayıt altına alınır. Eski hesaplama ancak tüm tüketiciler L2'ye yönlendirildikten ve doğrulandıktan sonra kaldırılır.

## 2. Mevcut veri katmanları ve servisler

| Dosya | Bugünkü sorumluluk / gözlenen davranış | L1/L2 ilişkisi | Hedef işlem |
|---|---|---|---|
| `Services/L1Repository.swift` | Apple Health örnekleri/workout/route kayıtları ile Garmin ham yanıtlarını ve günlük kayıtlarını saklar ve sorgular. | L1 kalıcı deposu. | Korunacak; tüm alan motorları için güvenilir okuma API'si olmalı. |
| `Services/L2Engine.swift` | Apple ve Garmin kaynaklı uyku kayıtlarını işler; uyku metrikleri için `sleep-v2` kayıtları üretir. | L1'den okur, L2Repository'ye yazılacak sonuçlar üretir. | Uyku alanının tek hesaplama motoru olarak netleştirilecek; gerekirse `L2SleepEngine` olarak adlandırılacak. |
| `Services/L2DailyMetricsEngine.swift` | HealthKit örneklerini gün ve kaynak/metric türü bazında toplar; `daily-metrics-v1` kayıtları üretir. | `loadAppleHealthRecords(from:to:)` üzerinden Apple Health L1 kayıtlarını okur. İncelenen akışta Garmin'in bağımsız raw endpoint JSON'larını genel bir şekilde L2'ye dönüştürmez. | Alan bazlı motorlara ayrılacak; aktivite ve kalp/vücut metrikleri kendi motorlarına taşınacak. |
| `Services/L2Repository.swift` | L2 kayıtlarını kaydeder/okur; uyku kayıtlarından kaynak/oturum bazlı özet seçer. | L2 kalıcı deposu. | Ortak repository olarak korunacak; tarih aralığı ve metrik anahtarı ile sorgulama API'leri netleştirilecek. |
| `Services/L2CanonicalMetricResolver.swift` | Günlük metrik adaylarını denetler; bazı metrikler için seçim/resolve mantığı tanımlar. | L2 kayıtlarını değerlendirir. `L2DailyMetricsEngine` içindeki gözlenen akış `audit(...)` çağırır; çözümlemenin sonuçları tüm UI yoluna merkezi kaynak olarak aktarılmış değildir. | Kaynak seçimi kuralları doğrulanıp motor akışında gerçekten kullanılmalı. |
| `Services/L2DailyMetricsReadbackAudit.swift` | Günlük L2 kayıtlarının yazma/okuma tutarlılığını denetler. | Denetim aracı; kullanıcı metriği hesaplama motoru değildir. | Geçiş testlerinde tutulacak. |
| `Services/L2RawSourceOverlapAudit.swift` | Ham kaynaklar arasında olası örtüşme/çakışma için tanılama yapar. | Denetim aracı; tek başına çakışmayı çözmez. | Kaynak doğrulama testlerinde kullanılacak. |
| `Services/HealthStore.swift` | Sağlayıcılardan veri alır, birçok metriği alanlarda tutar, refresh/backfill akışını yönetir; L2 motorlarını da çağırır. Uyku özetini L2Repository'den okur, birçok diğer değeri ise doğrudan sağlayıcı verilerinden besler. | Şu anda hem koordinasyon hem doğrudan veri sunumu, bazı hesaplamalar ve L2 tetikleme sorumlulukları taşıyor. | Kademeli olarak inceltilecek; ekranlara giden sağlık metriklerinin L2 sonuçlarından gelmesi sağlanacak. |
| `Services/Providers/AppleHealthProvider.swift` | HealthKit üzerinden adım, enerji, nabız, ağırlık ve diğer günlük ölçümleri sağlar; uyku işleme L2'ye yönlendirilmiş durumda. | Sağlayıcı ve doğrudan HealthStore yolu. | L1 toplama sorumluluğu korunacak; ekran için nihai hesaplama kaynağı olmaktan çıkarılacak. |
| `Services/HealthDataNormalizer.swift` | HealthMetricObservation kayıtlarından seçim yapar; eski kayıtlar arasında seçim kuralı uygular. | Normalizasyon/aday seçimi; mevcut bütün ekran metriklerinin tek kaynağı olduğu doğrulanmış değil. | Sorumluluğu ve tüketicileri netleştirilecek; L2 kaynak seçim kurallarıyla çakışmamalı. |
| `Services/HealthScoreCalculator.swift` | Sıvı, aktivite, uyku ve toplam sağlık puanını hesaplar. | HealthStore ve DashboardViewModel tarafından çağrılır; girdileri hazır metrik/değerlerdir. | Skorun tanımı bir kez merkezi hale getirilecek. Birden fazla alan girdisi kullandığı için ayrı bir `L2HealthScoreEngine` veya üst seviye hesaplama servisi olarak ele alınmalı. |
| `Services/HealthCalculator.swift` | İlerleme, uyku/su/kalori/nabız hedefi, kilo değişimi, BMI ve durum gibi yardımcı hesaplamalar yapar. | Bazı çağrıları DashboardViewModel ve WeightCard içinde görülür; girdiler çoğunlukla HealthStore/ViewModel değerleridir. | Her fonksiyon sınıflandırılacak: gerçek sağlık metriği hesabı L2'ye; yalnızca UI progress/format hesabı ViewModel/presentation katmanına. |

## 3. Uyku alanı

### 3.1 Mevcut hesaplama dosyaları

| Dosya / bileşen | Hesaplama veya davranış | Girdi / L1 dayanağı | Gözlenen tüketiciler ve notlar | Hedef |
|---|---|---|---|---|
| `Services/L2Engine.swift` | Apple uyku örneklerinden uyku oturumu, toplam uyku, derin/REM/core/light evreleri, uyanıklık, yatakta kalma süresi/verimlilik ve prime-sleep ile ilgili sonuçlar üretir; Garmin `dailySleepDTO` yanıtlarını da işler. | `L1Repository.loadPersistedSleepRecords(...)` ile saklanmış Apple sleep örnekleri ve Garmin sleep JSON kayıtları. | `HealthStore.refresh`/işleme akışında çağrılır. `L2Repository.loadSleepSummary(...)` ile UI'ye dönen uyku özeti vardır. | Uyku hesaplamalarının tek sahibi olacak. |
| `Screens/Sleep/SleepMetricsCalculator.swift` | HealthKit uyku kategorilerini/örneklerini yorumlayan uyku hesaplama kuralları; uyku evresi, uykuya ait örnek sınıflandırma ve prime sleep hesaplamaları içerir. | Kaynak kodunda `HealthKitService.swift` içinde `SleepMetricsCalculator()` çağrısı görülür; hesaplama girdisi HealthKit uyku örnekleridir. | `L2Engine.swift` içinde mevcut davranışla eşleşme/parite yorumları bulunur; bu da aynı mantığın iki yerde tutulması riskini gösterir. | Formüller ve semantik karşılaştırılarak `L2SleepEngine`'e taşınacak; eski çağrılar sonra kaldırılacak. |
| `Services/DataProviders/SleepDurationCalculator.swift` | `HKCategorySample` örneklerinden uyku süresi ve uyku evreleri çıkarmaya yönelik yardımcı hesaplama. | HealthKit kategori örnekleri. | ZIP içinde başka dosyalarda doğrudan çağrı referansı bulunamadı; kullanılmıyor olduğu kesinleştirilmeden silinmemeli. | Referans/target üyeliği kontrolü; gerekliyse L2 uyku motoruna birleştirilecek. |
| `Screens/Sleep/SleepStatusCalculator.swift` | Uyku metriklerinden uyku durumunu/etiketini hesaplar. | Çağrı noktasına göre önceden hesaplanmış uyku metrikleri; doğrudan L1 okuduğu doğrulanmadı. | ZIP kaynak taramasında açık çağrı referansı bulunamadı. | Kullanım/target membership doğrulandıktan sonra ilgili L2 uyku/yorumlama kuralına taşınacak veya gereksizse kaldırılacak. |
| `Screens/Sleep/SleepMetrics.swift`, `Screens/Sleep/L2SleepSummary.swift`, `Screens/Sleep/SleepStatus.swift` | Uyku verisi/özet/durum modelleri. | Hesaplama değil, veri modeli. | Ekran ve L2 kodları arasında tür sözleşmeleri olabilir. | Model görevleri korunacak; hesaplama mantığı model/view içine konmayacak. |
| `Screens/Sleep/SleepQualityDetailView.swift`, `DeepSleepDetailView.swift`, `CoreSleepDetailView.swift`, `REMSleepDetailView.swift`, `AwakeDetailView.swift`, `SleepDetailView.swift` | Uyku metriklerini ve detayları görselleştirir. | Bugünkü akışta HealthStore/L2 uyku özeti ve ekranın mevcut model bağımlılıkları. | Bu ekranların tamamının tek tip günlük/haftalık/aylık L2 sorgusuna taşınması gerekiyor. | ViewModel üzerinden L2Repository sonuçlarını tüketecek; formül içermeyecek. |
| `Screens/Sleep/NightMetricsView.swift`, `HRVDetailView.swift`, `SpO2DetailView.swift`, `RespiratoryRateDetailView.swift`, `NightMetricsCard.swift` | Gece HRV, gece ortalama nabız, SpO₂, solunum gibi metrikleri gösterir. | Şu an HealthStore/sağlayıcı alanları; Garmin NightMetrics de HealthStore refresh yolunda doğrudan alınabiliyor. | Uyku süresi/evreleri ile gece fizyolojik metrikleri aynı veri alanı değildir; ayrı ama birbiriyle ilişkili L2 motor sorumlulukları olabilir. | Gece metrikleri `L2HeartEngine`/`L2NightMetricsEngine` gibi net bir alana taşınacak. |
| `Services/HealthKitService.swift` | HealthKit erişim/uyku verisi toplama akışında `SleepMetricsCalculator()` çağrısı vardır. | HealthKit örnekleri. | Sağlayıcı/toplama katmanında hesaplama bulunması, hedef mimaride sorumlulukların ayrılması gerektiğini gösterir. | HealthKit'ten L1 ham veriyi toplama ve kaydetme sorumluluğu korunacak; L2 hesaplama burada yapılmayacak. |

### 3.2 Uyku alanı için geçiş koşulları

- `L2SleepEngine`, Apple ve Garmin uyku kayıtlarını ortak bir sözleşmeyle işleyebilmeli.
- Aynı uyku oturumu için kaynaklar birleştirilecekse kurallar açıkça tanımlanmalı; kaynaklar körlemesine toplanmamalı.
- Günlük uyku sonuçları tek bir L2 şemasında saklanmalı.
- Haftalık/aylık görünüm, tanımlı L2 toplulaştırma kurallarını kullanmalı.
- `HealthStore` ve ekranların eski uyku hesaplaması yolları ancak sonuç eşitliği/uygunluğu doğrulandıktan sonra kaldırılmalı.
- Gece HRV/nabız/SpO₂/solunum metriklerinin kaynağı ve zaman penceresi uyku evrelerinden bağımsız biçimde belgelenmeli.

## 4. Aktivite, mesafe ve enerji

| Dosya / bileşen | Hesaplama veya davranış | Girdi / L1 dayanağı | Gözlenen tüketiciler ve notlar | Hedef |
|---|---|---|---|---|
| `Services/L2DailyMetricsEngine.swift` | Günlük adım, yürüyüş/koşu mesafesi, bisiklet mesafesi, aktif enerji ve dinlenme enerjisi toplamları; kalp ve vücut ölçümlerinde ortalama/latest gibi agregasyonlar. Workout kayıtlarını da işler. | `L1Repository.loadAppleHealthRecords(from:to:)` içinden gelen Apple Health örnekleri/workout'ları. | `HealthStore` tarafından çağrılır; readback audit L2 kayıtlarını denetler. | Aktivite hesapları `L2ActivityEngine`'e, kalp/vücut hesapları ilgili motorlara ayrılacak. |
| `Services/L2CanonicalMetricResolver.swift` | `activity.steps`, `activity.distance_walking_running`, `energy.active`, `energy.resting` gibi anahtarlar için adayları gruplar ve kaynak seçimi kuralları içerir. | `L2Repository` içindeki günlük L2 kayıtları. | Şu an audit ve resolve yetenekleri olsa da tüm ekran akışında tek kanonik değeri kullandığı doğrulanmış değil. | Kaynak seçimi motor akışına dahil edilmeli ve test edilmeli. |
| `Screens/Activities/ActivitiesViewModel.swift`, `ActivitiesView.swift` | Aktivite özetini ve kartları hazırlar/gösterir. | HealthStore ve mevcut activity model alanları. | Adım/enerji gibi değerlerin L2'den okunmasına taşınacak. | Görselleştirme ve tarih seçimi dışında hesaplama yapmamalı. |
| `Screens/Activities/StepsDetailView.swift` | Adım detayı. | HealthStore/aktivite verisi. | Günlük/haftalık/aylık sorgu yolu doğrulanmalı. | `L2ActivityEngine` + `L2Repository`. |
| `Screens/Activities/ActiveCaloriesDetailView.swift`, `RestingCaloriesDetailView.swift` | Aktif/dinlenme enerjisi detayları. | HealthStore/HealthKit değerleri. | Enerji toplamlarının kapsamı ve kaynak çakışması netleştirilmeli. | `L2ActivityEngine` veya enerji alt alanı. |
| `Screens/Activities/WorkoutDetailView.swift` | Workout bilgilerini gösterir. | L1 workout kayıtları ve mevcut activity state. | Workout süre/mesafe/enerji verilerinin günlük toplamlara iki kez katılmaması kontrol edilmeli. | Workout normalizasyonu ve günlük agregasyon L2'de; ekran yalnızca gösterim. |
| `Services/HealthStore.swift` | Günlük ve tarihsel aktivite verilerini sağlayıcıdan alıp `steps`, `activeEnergy`, `restingEnergy`, `activitiesData` gibi alanlara atar. | AppleHealthProvider ve HealthStore refresh/backfill akışı. | Aynı alanlar L2DailyMetricsEngine tarafından da hesaplanıyor; paralel yollar var. | L2 sonuçları tek kaynak olduktan sonra doğrudan ekran besleme yolu kaldırılacak. |

## 5. Kalp ve gece fizyolojisi metrikleri

| Dosya / bileşen | Mevcut işlem | Girdi / L1 dayanağı | Hedef L2 alanı |
|---|---|---|---|
| `Services/L2DailyMetricsEngine.swift` | Ortalama nabız, dinlenik nabız, HRV SDNN, SpO₂, solunum, yürüyüş nabzı ve 1 dakikalık nabız toparlanması için agregasyon tanımları var. | Apple Health örnekleri; `HKQuantityTypeIdentifier...` kayıtları. | `L2HeartEngine` / `L2NightMetricsEngine` |
| `Services/HealthStore.swift` | Garmin NightMetrics'i doğrudan çekip HRV, gece nabzı, SpO₂ ve solunuma atar; Apple verileri için de fallback yolu bulunur. | Garmin endpoint yanıtları ve Apple Health verileri. | L1'e kaydedilmiş her kaynağın L2 tarafından işlenmesi; UI'nin doğrudan Garmin/Apple sağlayıcısından nihai değer almaması. |
| `Screens/Sleep/HRVDetailView.swift`, `NightMetricsView.swift`, `SpO2DetailView.swift`, `RespiratoryRateDetailView.swift` | Gece/kalp metriklerini görselleştirir. | Bugünkü HealthStore metrikleri. | L2Repository'den seçilen tarih aralığına ait sonuçları okuyacak. |
| `Screens/Dashboard/DashboardViewModel.swift` | Nabız/HRV/SpO₂/solunum gibi değerleri dashboard'a taşır ve bazı ilerleme/özet hesaplarını çağırır. | HealthStore alanları. | Metrik değerleri L2'den, yalnızca ekran durumunu ViewModel'den almalı. |

## 6. Vücut ölçümleri ve kilo

| Dosya / bileşen | Mevcut işlem | Girdi / L1 dayanağı | Hedef işlem |
|---|---|---|---|
| `Services/L2DailyMetricsEngine.swift` | Ağırlık ve vücut yağ yüzdesi için `latest` agregasyonu tanımlar. | Apple Health `BodyMass` ve `BodyFatPercentage` kayıtları. | `L2BodyEngine` içine taşınmalı; tarih aralığı ve geçerli ölçüm seçimi belirlenmeli. |
| `Services/HealthCalculator.swift` | Kilo kaybı, hedefe kalan kilo, kilo ilerlemesi ve BMI hesapları içerir. | Hazır ağırlık/height/goal değerleri; doğrudan L1 okuması yok. | Gerçek sağlık/ilerleme hesapları L2 body/goal alanına; salt UI progress gösterimi presentation katmanına ayrılmalı. |
| `Components/WeightCard.swift` | BMI hesaplama çağrısı vardır. | Kartın aldığı kilo/boy değerleri; ham L1 okuması gösterilmemiştir. | BMI formülü karttan çıkarılmalı; merkezi L2 body sonucu tüketilmeli. |
| `Screens/SettingsView.swift` / Settings ile ilgili bileşenler | Kilo ve kullanıcı hedefi gibi kullanıcı profili değerlerini yönetir/gösterir. | Kullanıcı profili/ayarları. | Kullanıcı hedefleri kaynak veri olarak korunmalı; sağlık metriği hesabı ekran içinde çoğaltılmamalı. |

## 7. Sıvı tüketimi, beslenme ve manuel kayıtlar

Bu alanlar da aynı “hesaplama tek yerde, ekranlar sonuç tüketir” prensibine tabidir. Ancak bunların ham veri kaynağı her zaman Apple Health/Garmin değildir; uygulama içi kullanıcı girişleri ve besin analiz kayıtları olabilir. L1/L2 sınırı bu kaynaklar için mevcut kalıcı depolar incelenerek ayrıca tanımlanmalıdır.

| Dosya / bileşen | Mevcut hesaplama | Girdi | Tüketici / gözlenen çağrı | Hedef |
|---|---|---|---|---|
| `Screens/Liquids/LiquidNutritionCalculator.swift` | Su dışındaki içecek türleri için sıvı/besin değerleri hesaplar (kahve, çay, soft drink, enerji içeceği, alkol vb.). | Uygulama içi içecek kaydı ve tür/miktar bilgisi. | `Screens/Liquids/LiquidsStore.swift` içinde çağrılır. | `L2LiquidsEngine` veya sıvı alanı hesaplama servisine taşınacak; kullanıcı girişinin saklama kaynağı korunacak. |
| `Screens/Liquids/LiquidsStore.swift` | Sıvı kayıtlarını yönetir ve `LiquidNutritionCalculator` kullanır. | Kullanıcı tarafından girilen sıvı kayıtları. | Sıvı ekranları. | Veri erişimi ile hesaplama ayrılacak; ekranlar hesaplanmış sıvı sonuçlarını tüketmeli. |
| `Screens/Liquids/WaterDetailView.swift` | Su/sıvı ayrıntılarını gösterir. | Store/HealthStore'dan gelen sıvı state'i. | Gösterim mantığı L2 sonucu kullanacak. |
| `Screens/Nutrition/MealQualityCalculator.swift` | Öğün kalite skorunu; protein ve lif gibi alt puanları hesaplar. | Öğün analizi/makro besin değerleri. | `Screens/Nutrition/MealAnalyzer.swift` içinde çağrılır. | `L2NutritionEngine` alanına taşınacak; mevcut formül ve sonuçlar testle korunacak. |
| `Screens/Nutrition/NutritionScoreCalculator.swift` | Toplam beslenme puanı ile kalori/protein/lif/yağ/karbonhidrat skorlarını hesaplar. | Öğün/günlük beslenme değerleri ve hedefler. | ZIP'te bu sınıfa başka dosyalardan doğrudan çağrı referansı bulunamadı. | Kullanım ve Xcode target üyeliği doğrulanmalı; kullanılıyorsa L2NutritionEngine'e taşınmalı, değilse ancak doğrulama sonrası temizlenmeli. |
| `Screens/Nutrition/NutritionTargetCalculator.swift` | BMR, aktivite faktörü, kalori ve makro hedeflerini hesaplar. | Profil, ağırlık, boy, yaş, hedef ve aktivite seviyesi. | ZIP'te bu sınıfa doğrudan çağrı referansı bulunamadı. | Kullanım doğrulaması; hedef hesapları ürün kararı gerektirir, otomatik olarak silinmemeli. |
| `Screens/Nutrition/MealAnalyzer.swift` | Öğün analizi ve kalite hesaplamasını koordine eder. | Kullanıcı/AI öğün analizi ve besin değerleri. | `MealQualityCalculator` çağrısı görülür. | Analiz/veri toplama ile L2 beslenme hesapları ayrılmalı. |
| `Services/HealthScoreCalculator.swift` | Sıvı, aktivite, uyku ve toplam skorları hesaplar. | Günlük metrikler ve hedefler. | HealthStore ve DashboardViewModel çağırır. | Çok alanlı skor motoru olarak merkezileştirilecek; alt alanların L2 sonuçlarını kullanacak. |

## 8. Health Score, sağlık durumu ve koçluk hesapları

Bütün “calculator” veya “engine” dosyaları ham sağlık metriği hesaplamaz. Bazıları sağlık metriklerinden çıkarım, öneri puanlama veya mesaj üretimi yapar. Bunların hepsini doğrudan `L2SleepEngine` gibi temel metrik motorlarına taşımak doğru değildir; görevlerine göre ayrılmalıdır.

| Dosya / bileşen | Sorumluluk | Girdi / L1 ilişkisi | Hedef konum |
|---|---|---|---|
| `Services/HealthScoreCalculator.swift` | Sağlık skorları. | HealthStore/ViewModel tarafından sağlanan hazır değerler. | `L2HealthScoreEngine` veya tanımlı üst seviye hesaplama servisi; L2 alan metriklerini tüketir. |
| `Services/HealthCalculator.swift` | BMI, kilo ilerlemesi ve hedef/progress gibi genel yardımcı hesaplar. | Hazır profil/metric değerleri. | Sağlık metriği hesapları ilgili L2 alanına; UI progress hesapları presentation/ViewModel katmanına. |
| `Models/Coach/Context/SleepNeedCalculator.swift` | Uyku ihtiyacı/ilerleme değerlendirmesi. | Koçluk bağlamındaki uyku verileri ve hedefler. | L2 uyku metriğini tüketen koçluk/need hesaplama katmanı; temel uyku hesabını tekrar etmemeli. |
| `Models/Coach/Context/RecoveryNeedCalculator.swift` | Uyku, Body Battery, HRV gibi girdilerle toparlanma ihtiyacını hesaplar. | Koçluk bağlamına taşınmış metrikler. | L2'nin HRV/uyku/Body Battery sonuçlarını tüketen recovery/coach katmanı. |
| `Models/Coach/Context/WaterNeedCalculator.swift` | Sıvı ihtiyacı/ilerlemesi. | Kullanıcı ve sıvı bağlamı. | L2 sıvı sonuçlarını tüketen koçluk katmanı. |
| `Models/Coach/Context/MovementNeedCalculator.swift` | Hareket ihtiyacı/ilerlemesi. | Adım/aktivite bağlamı. | L2 aktivite sonuçlarını tüketen koçluk katmanı. |
| `Models/Coach/Context/NutritionNeedCalculator.swift` | Beslenme ihtiyacı, öğün uyumu/kalitesi ve kalori ilerlemesi. | Beslenme bağlamı ve öğün değerleri. | L2 beslenme sonuçlarını tüketen koçluk katmanı. |
| `Models/Coach/Engine/ObservationEngine.swift` | Sağlık alanlarından gözlem/uyarı üretir. | `HealthObservation` üretmek için hazır sağlık metrikleri. | L2 sonuçlarını tüketen üst seviye analiz motoru; temel metrik hesaplaması yapmamalı. |
| `Models/Coach/Engine/InsightEngine.swift` | Gözlemlerden insight üretir. | `HealthObservation` koleksiyonu. | L2'nin üzerinde kalan analiz katmanı. |
| `Models/Coach/Engine/RecommendationEngine.swift` | Öneriler üretir. | Gözlem/koçluk bağlamı. | L2 metriklerini dolaylı tüketen üst seviye koçluk katmanı. |
| `Models/Coach/Engine/BehaviourEngine.swift`, `ReasoningEngine.swift`, `PersonalityEngine.swift` | Davranış, gerekçe ve mesaj tonu/çıktısı. | Koçluk bağlamı, gözlemler ve öneriler. | Temel L2 metriği hesaplaması değildir; L2 sonuçlarından beslenmeye devam eder. |
| `Services/AICoachService.swift` | Observation, insight, recommendation ve personality motorlarını koordine eder. | Sağlık/koçluk bağlamı. | L2'den gelen tekil ve güvenilir metrikleri tüketen üst katman olarak kalır. |

## 9. Dashboard ve diğer tüketiciler

| Dosya / alan | Bugünkü gözlenen davranış | Geçiş hedefi |
|---|---|---|
| `Screens/Dashboard/DashboardViewModel.swift` | `HealthScoreCalculator` için liquid/activity/sleep/total score çağrıları yapar; `HealthCalculator.heartRateProgress` gibi yardımcı hesaplar da kullanır. | Skor hesaplamalarını merkezileştirmek; ViewModel'i L2 sonuçlarını seçip UI state'e dönüştüren katmana indirgemek. |
| `Screens/Dashboard/DashboardView.swift` | Dashboard kartlarını gösterir; Garmin L1 expanded collection çağrısı da bu dosyada görülür. | Ekran sadece state gösterir; veri toplama tetiklemesi uygulama koordinasyonuna taşınmalı. |
| `Components/SleepCard.swift`, `Components/HeartCard.swift`, `Components/EnergyCard.swift`, `Components/WeightCard.swift` | Sağlık metriklerini özet kartlarda gösterir; `WeightCard` içinde BMI hesabı vardır. | Kartlar L2 kaynaklı model/state tüketmeli; sağlık metriği formülü içermemeli. |
| `Components/Cards/ScoreCard.swift` | Skor görselleştirme bileşeni. | Sunum bileşeni olarak kalmalı. |
| `ViewModels/MetricDetailViewModel.swift` | Genel metrik detaylarının sunumunu yönetir. | L2Repository'den sorgulanan sonuçları sunmalı; metriğe özel formülleri içermemeli. |
| `Services/DailyHealthMetrics.swift`, `Services/DailyHealthSnapshot.swift` | Günlük metrik/snapshot veri modelleri. | Bunların hesaplama mı, aktarım modeli mi olduğu dosya içeriğine göre ayrı tutulmalı; L2 sonucu ile HealthStore state'i arasında ikinci bir doğruluk kaynağı yaratmamalı. |

## 10. Mevcut L2'de görülen önemli boşluklar

1. **Uyku diğer alanlardan daha ileride.** L2 uyku kayıtları üretiliyor ve HealthStore uyku özetini L2Repository'den okuyabiliyor.
2. **Günlük metrikler hesaplanıp yazılıyor, ancak birçok ekran hâlâ HealthStore/sağlayıcı alanlarından besleniyor.** Bu durum paralel hesaplama ve veri yolu oluşturuyor.
3. **`L2DailyMetricsEngine`'in mevcut tanımları Apple Health kayıtlarını işler.** Garmin'in bağımsız endpoint ham JSON verileri için genel bir Garmin→L2 işleme hattı bu dosyada görünmüyor.
4. **Kaynak resolver'ı denetim yapıyor; kaynak seçimi tüm ekranların kullandığı kanonik sonuç olarak bağlanmış değil.**
5. **Bazı calculator dosyalarının çağrı referansı ZIP içindeki Swift metninde bulunamadı.** Bunları doğrudan “ölü kod” saymak doğru olmaz; Xcode target membership, SwiftUI reflection/dinamik çağrı olasılıkları ve proje ayarları kontrol edilmeden silinmemeli.
6. **L1'de ham verinin saklanması, her endpoint'in L2'ye işlendiği anlamına gelmez.** Her alan motoru hangi L1 kayıt türlerini okuduğunu açıkça tanımlamalı.
7. **HealthStore'un büyüklüğü tek başına performans ölçütü değildir.** Asıl performans riski tekrar eden hesaplama, geniş tarih aralığı okumaları, ana thread'deki I/O ve gereksiz SwiftUI invalidation'lardır. L2'ye geçiş ölçülerek doğrulanmalıdır.

## 11. Önerilen geçiş sırası ve tamamlanma ölçütleri

### Aşama 0 — Envanter ve davranış sözleşmesi
- [x] Mevcut ZIP için ilk hesaplama envanteri oluşturuldu.
- [ ] Her hesaplama için formül, birim, zaman penceresi, kaynak önceliği ve eksik veri davranışı testlerle belgelenmeli.
- [ ] Çağrılmıyor görünen dosyalar Xcode target membership ve tüm referanslar üzerinden doğrulanmalı.

### Aşama 1 — Uyku
- [ ] `L2Engine` uyku alanının tek hesaplama motoru olacak şekilde netleştirilsin.
- [ ] `SleepMetricsCalculator` ve `SleepDurationCalculator` davranışları karşılaştırılsın; kopya formüller tekleştirilsin.
- [ ] Uyku detay ekranları günlük/haftalık/aylık sorgularını L2Repository üzerinden alsın.
- [ ] Eski doğrudan hesaplama yolu kaldırılmadan önce aynı test girdilerinde sonuç eşitliği doğrulansın.

### Aşama 2 — Aktivite ve enerji
- [ ] `L2ActivityEngine` oluşturulsun ve adım/mesafe/aktif enerji/dinlenme enerjisi/workout hesaplamaları bu motorun sahibi olsun.
- [ ] Apple/Garmin kaynak çakışması ve olası çift sayım kuralları tanımlansın.
- [ ] Dashboard ve Activities ekranları L2Repository'ye geçirilsin.

### Aşama 3 — Kalp/gece metrikleri ve vücut
- [ ] `L2HeartEngine` veya `L2NightMetricsEngine`: nabız, HRV, SpO₂, solunum ve recovery metrikleri.
- [ ] `L2BodyEngine`: kilo, vücut yağ yüzdesi, BMI ve kilo trendi.
- [ ] Kaynak ve zaman penceresi her metrik için açıkça tanımlansın.

### Aşama 4 — Sıvı/beslenme ve skorlar
- [ ] Uygulama içi sıvı/öğün kayıtlarının kalıcı kaynağı L1/L2 sözleşmesine göre belirlensin.
- [ ] `LiquidNutritionCalculator` ve `MealQualityCalculator` hesaplamaları ilgili alan motorlarına taşınsın.
- [ ] `HealthScoreCalculator` tek bir merkezi skor hesabı olarak L2 alan sonuçlarını tüketsin.
- [ ] Koçluk motorları L2 metriklerini kullansın; temel metrikleri yeniden hesaplamasın.

### Aşama 5 — Temizlik ve performans doğrulaması
- [ ] Tüm ekranların L2'ye geçtiği referans taramasıyla doğrulansın.
- [ ] Eski hesaplama yolları yalnızca tüm tüketiciler taşındıktan sonra kaldırılsın.
- [ ] Build ve alan bazlı regresyon testleri çalıştırılsın.
- [ ] Refresh süresi, L1 okuma süresi, L2 hesaplama süresi ve UI güncelleme davranışı ölçülsün.

## 12. Bir motoru “tamamlandı” sayma kriterleri

Bir alan motoru ancak aşağıdaki maddeler karşılandığında tamamlanmış sayılmalıdır:

- [ ] Ham verisini L1Repository'den okuyor.
- [ ] Birim, zaman aralığı, kaynak seçimi ve eksik veri kuralları tanımlı.
- [ ] Sonuçları ortak L2 şemasında üretiyor ve L2Repository'ye yazıyor.
- [ ] Günlük/haftalık/aylık sonuçların semantiği tanımlı.
- [ ] En azından temel normal, eksik veri, kaynak çakışması ve yeniden işleme senaryoları test edilmiş.
- [ ] Ekranlar sonucu motoru çağırarak her seferinde yeniden hesaplamıyor; L2Repository üzerinden tüketiyor.
- [ ] Eski hesaplama yolu tüm tüketicilerden kaldırılmış veya geçici uyumluluk katmanı olduğu açıkça belgelenmiş.
- [ ] Build ve regresyon doğrulaması yapılmış.

---

**Bu belge bir hedef mimari ve geçiş envanteridir; listedeki geçişlerin uygulandığı anlamına gelmez.** Her aşamada mevcut davranışı koruyarak ilerlenmeli, eski hesaplamalar ancak yeni L2 yolu doğrulandıktan sonra kaldırılmalıdır.
