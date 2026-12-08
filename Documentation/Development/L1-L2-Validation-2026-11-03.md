# L1–L2 doğrulama — 3 Kasım 2026

Temel commit: `11f5392`. Mevcut yerel kaynaklar incelendi. Uygulama kodu değiştirilmedi.

## Çalıştırılan kontroller

- Xcode 27.1 ile Debug / generic iOS Simulator derlemesi: **BUILD SUCCEEDED** (arm64 ve x86_64). İmzalama kapalı; cihaz/Release doğrulaması değildir.
- Gerçek L2DailyMetricsEngine ve L2Repository kaynakları, geçici bellek içi L1/persistence taklitleriyle derlenip çalıştırıldı. Bu kontroller SQLite, HealthKit veya Garmin bağlantısını doğrulamaz.
- Geçen altı kontrol: bağımsız kaynakların toplanmaması; boş günlük girdinin sonuç üretmemesi; NaN girdinin elenmesi; varsayılan Garmin uyku seçiminde eksik evrenin Apple verisinden doldurulmaması; açık Apple uyku tercihi; boş uyku kaydında nil sonuç.
- İki sınır gözlemi: sıfır süreli günlük örnek eleniyor; gece yarısını aşan toplam örneğin tamamı bitiş gününe yazılıyor. Beklenen ürün davranışıyla karşılaştırılmalı.

## Açık bulgular

1. **Aktivite geçişi kısmi.** HealthStore.applyUnambiguousL2ActivityReadback automatic seçiminde erken dönüyor ve provider sonucunu koruyor. Seçilmiş saatte L2 kullanılıyor; workout/dailyMovementCalories alanları provider modelinden taşınıyor.
2. **Eksik veri ve sıfır ayrımı kaybolabiliyor.** Aynı fonksiyonda seçili saat kaydı bulunamazsa adım/enerji/mesafe sıfır atanıyor. Dinlenme nabzı ve kilo ise yalnızca kayıt bulunduğunda güncelleniyor. Ekranların kullanılabilirlik davranışı ayrıca doğrulanmalı.
3. **Uyku tercihi ayrı.** L2Repository.loadSleepSummary varsayılanı garminFirst; çağıranlar PreferredHealthDevice ile otomatik eşlemiyor. Aktivite ve uyku farklı kaynak seçebilir. Bunun bilinçli ürün kararı olup olmadığı netleştirilmeli.
4. **Günlük zaman sınırı.** L2DailyMetricsEngine startDate < endDate istiyor ve örnekleri endDate - 1 ms gününe topluyor. Anlık ölçümler ve gece yarısını aşan enerji/adım örnekleri için doğruluk kontrolü gerekli.
5. **Geçmiş veri yenileme kapsamı.** Herhangi bir sleep-v2 kaydı varsa uyku/gece yeniden hesaplama penceresi yaklaşık son üç güne daralıyor. Daha eski geç senkronlanan/düzeltilen verilerin yeniden işlenmesi ayrıca doğrulanmalı.
6. **Eski sonuçların temizlenmesi.** saveL2MetricRecords yalnızca üretilen metrik/kaynak/dönem/sürüm anahtarını değiştiriyor. Kaybolan girdiler veya değişen oturum sınırları için eski sonuçları temizleyen genel bir yeniden işleme sözleşmesi bu yolda görünmüyor; silinme/düzeltme senaryosu açık.
7. **Kalan hesaplamalar.** HealthStore hâlâ HealthScoreCalculator çağırıyor. Beslenme/sıvı/skor geçişi bu doğrulamada tamamlandı sayılmadı.
8. **Eski canonical resolver.** L2CanonicalMetricResolver girdisi daily-metrics-v1, günlük motor daily-metrics-v2 üretiyor. HealthStore aktif akışında resolver çağrısı yok; bu dosya mevcut v2 kaynak seçiminin kanıtı sayılamaz.

## Derleme uyarıları

Kullanılmayan l2Request, kullanımdan kaldırılmış SwiftUI/Charts çağrıları ve HealthScoreCalculator içinde ulaşılamayan kod uyarısı mevcut. Derleme başarısını engellemiyor; ayrı incelenmeli.

## Kapanış için gerekli doğrulamalar

- Gerçek SQLite üzerinde yeniden işleme, silinen girdi, değişen oturum ve kaydetme/okuma eşitliği.
- Aynı tarih için eski/yeni hesaplama sonuçlarının karşılaştırılması; normal, eksik, anlık ve gün aşan girdiler.
- Fiziksel iPhone: Apple/Garmin/Automatic, seçili saatte veri yok, geçmiş gün, geç senkron, yenileme iptali ve süre ölçümü.
- Test target dosyası yalnızca örnek test içeriyor; anlamlı regresyon kapsamı henüz yok.

Sonuç: Derleme geçti ve sınırlı mantık kontrolleri geçti. Migration doğrulaması henüz kapanmadı; canlı veri doğruluğu kanıtlanmış sayılmaz.

## İkinci tur — gerçek SQLite ile yeniden işleme

Tekrarlanabilir kontrol: `python3 Scripts/Validation/check_l2_sqlite.py`.
Üretimdeki saveL2MetricRecords/loadL2MetricRecords ve bağlama fonksiyonları değiştirilmeden alınır; gerçek L2Repository kullanılır. DatabaseManager yerine geçici bellek içi SQLite bağlantısı vardır. Uygulamanın veya kullanıcının veritabanına erişmez. Şema, mevcut L2 tablo şemasıyla aynıdır. Uygulama açılışı, migration ve kaynak toplama bu kontrolün kapsamı dışındadır.

**Geçen kontroller:**
- ID, değer, girdi izleri ve metadata SQLite yazma/okuma eşitliği.
- Aynı metrik/kaynak/dönem/sürüm yeniden hesaplandığında tek kayıt kalması ve değerin güncellenmesi.
- Farklı kaynak kayıtlarının ayrı korunması.

**Tekrar üretilen sorunlar:**
- Boş sonuç kaydı eski satırları temizlemiyor. İşleme motorları da boş sonuçta silme çağırmıyor; silinen girdiye ait eski L2 çıktısı kalabilir.
- Uyku oturum başlangıcı düzeltildiğinde eski/yeni dönem anahtarları farklı olduğundan iki total satırı kalıyor. Testte eski 25000 saniyelik ve düzeltilmiş 20000 saniyelik oturum birlikte kaldı; gerçek loadSleepSummary eski, uzun olan 25000 saniyelik oturumu seçti. Bu, geçmiş veri doğruluğunu etkileyen somut bir engeldir.
- SELECT koşulu `period_end >= startDate` olduğundan ertesi gün sorgusu tam gece yarısında biten önceki günün satırlarını da döndürüyor. Testte iki önceki gün satırı döndü. Tüm tüketiciler ek gün filtresi uygulamıyorsa sınır etkisi doğurabilir; her ekran için etki henüz kanıtlanmadı.

**Sonraki düzeltme sırası:** Önce alan/kaynak/sürüm ve yetkili yeniden işleme penceresine göre eski çıktıları güvenli değiştirme sözleşmesi kurulmalı. Veri toplama hatası ile doğrulanmış boş girdi ayrılmadan geniş silme yapılmamalı. Ardından dönem sorgusu sınırı, geçmiş veri backfill ve ekran kaynak seçimleri ele alınmalı. Bu turda uygulama kodu değiştirilmedi; sorunlar yalnızca doğrulandı.

## Düzeltme — uyku sonuçlarını atomik değiştirme

Değişen Swift dosyaları: PersistenceService.swift, L2Repository.swift, L2Engine.swift.

- Uyku motoru yerel gün sınırlarına genişletilmiş L1 girdisini ve iki gün önceki gece bağlamını yükler. Bağlam için okunan eski günler yazma kapsamına alınmaz.
- Geçerli toplam üreten kaynak/uyanış günü için eski sleep-v2 oturum ve evreleri tek transaction içinde değiştirir. Oturum saati düzeltmeleri ve kaldırılan evreler eski satır bırakmaz.
- SQLite yazma/commit hatasında tüm değişiklik geri alınır. Başarısız işleme yeni sonuç yayımlamaz.
- L2 zaman sorguları yarı açık aralık kullanır; tam başlangıçta biten önceki gün satırlarını dışarıda bırakır.
- replaceSleepResults içindeki confirmedEmptyDays yalnızca bağımsız olarak doğrulanmış boş L1 günleri için açık bir sözleşmedir. Mevcut otomatik toplama akışı bu onayı üretmediğinden boş girdide silme yapılmaz. Kaynak bağlantı hataları sonuçları silmez.

Önemli kapsam sınırı: L1 kaynak kayıtlarının silinme/düzeltme senkronizasyonu ve gece metriklerinin ayrı motoru bu yamada değiştirilmedi. Kaynaktan silinen verinin L1'e güvenilir biçimde yansıtılması ayrıca tamamlanmalıdır. Bu yama mevcut L1'den yeniden üretilen uyku L2 sonuçlarının değiştirilmesini düzeltir.

Doğrulama: iOS Simulator Debug derlemesi başarılı; gerçek SQLite ve üretim uyku motoruyla kontrollü regresyonlar geçti. Kayıt/okuma, idempotency, kaynak ayrımı, oturum düzeltmesi, eksik evre, boş girdi koruması, doğrulanmış boş gün, transaction rollback, gün sınırı ve gece bağlamı kapsandı. Fiziksel cihaz testi henüz yapılmadı.
