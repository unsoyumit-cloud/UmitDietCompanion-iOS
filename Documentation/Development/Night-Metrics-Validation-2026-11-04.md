# Gece metrikleri ve cihaz logu takibi — 4 Kasım 2026

## Cihaz logundan doğrulananlar

Yenileme 4 Kasım 00:01 Türkiye saatinde yaklaşık 3 saniyede tamamlandı. Apple Health uyku girdisi 34/34, günlük L2 okuması 216/216 doğrulandı. Mevcut gün için uyku yokken gece metrikleri önceki oturumlardan seçilebiliyordu. Garmin HRV HTTP 204 yanıtı JSON ayrıştırma hatasına dönüşüyordu. Bunlar uygulama çökmesi veya SQLite yazma hatası değildi.

## Yapılan değişiklikler

- L2NightMetricSummary yalnızca istenen yerel uyanış gününü seçer. Gün boşsa geçmiş geceden değer döndürmez; geçmiş tarih ayrıca sorgulanabilir.
- Günlük gece grafikleri ve Garmin minimumu aynı gün sınırını kullanır. Günlük grafikte kaynak sırası özet sorgusuyla uyumludur: Apple Health, ardından Garmin.
- HealthStore dört gece metriği ve uyku için yenileme sırasında yakalanan tek tarihi kullanır. Gece yarısı geçişinde bağımsız Date() çağrıları günleri ayıramaz.
- Garmin gece HRV/uyku gövdeleri boşsa normal no-data logu üretilir. Boş olmayan bozuk JSON hata olarak kalır.
- Uyku L2 readback: calculated, readBackInRange, matched, missing, mismatched ve extra ayrı raporlanır. ID, değer, birim, kaynak, dönem, girdi izleri ve metadata karşılaştırılır. Ek kayıtlar tek başına hata sayılmaz.
- HealthStore loglarında yanlış kaçırılmış interpolasyonlar düzeltildi; tarih, sayılar, hata ve süre gerçekten yazdırılır.

## Doğrulama

Xcode iOS Simulator Debug: BUILD SUCCEEDED. Scripts/Validation/check_l2_sqlite.py: 22 kontrollü regresyon geçti. Gerçek üretim SQLite fonksiyonları, uyku motoru, gece özetleri ve grafik veri sağlayıcısı geçici bellek içi SQLite ile çalıştırılır. Garmin JSON yardımcısı üretim kaynağından alınır; ağ isteği taklit edilmez/çalıştırılmaz. Testte beklenen NaN yazma hatası transaction rollback kontrolünün parçasıdır.

Kapsanan ek senaryolar: önceki gecenin bugüne taşınmaması, geçmiş tarihte korunması, günlük grafikte önceki oturumun kullanılmaması, gün aşan uyku bağlamı, tarihe bağlı Garmin minimumu, iki günlük grafikte tarih ayrımı, boş/geçerli/bozuk Garmin JSON.

## Cihazda sonraki kontrol

Yeni pakette `L2 readback requested day` ile tarihi kontrol et. Uyku readback satırında missing=0 ve mismatched=0 beklenir; extra sıfır olmak zorunda değildir. Bugünün tamamlanmış gecesi yoksa önceki güne ait HRV/SpO2/solunum bugünün verisi olarak görünmemelidir. Garmin boş HRV yanıtında Unable to parse empty data yerine no data beklenir.

Fiziksel cihazdaki yeni çalıştırma henüz görülmedi. Önceki rapordaki L1 silinme senkronizasyonu, ayrı gece motorunun eski sonuç temizliği, kaynak tercihlerinin ortaklaştırılması ve kalan beslenme/sıvı/skor geçişleri bu yamanın dışında açık kalıyor.
