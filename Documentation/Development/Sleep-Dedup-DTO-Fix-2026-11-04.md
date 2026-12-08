# Uyku tekrarları ve Garmin DTO düzeltmesi — 4 Kasım 2026

## Değişiklikler

L2Engine aynı kaynak, evre ve kesin başlangıç/bitiş zamanına sahip HealthKit uyku aralıklarını farklı UUID taşısalar da bir kez sayar. Orijinal L1 satırları ve tüm UUID izleri korunur. Bu yama farklı zaman aralıklarıyla kısmen çakışan veya çelişen evreler için yeni bir öncelik politikası getirmez.

Garmin uyku hesaplaması hem günlük indeksteki düz DTO'yu hem dailySleepDTO nesne/dizi biçimini destekler. Uyku alanı olmayan koçluk nesneleri geçerli endpoint yanıtını engellemez. Aynı uyanış günü için en yeni geçerli pozitif uyku toplamı seçilir; eşit zaman damgasında daha zengin alanlar tercih edilir. DTO calendarDate alanı varsa istek/indeks tarihi yerine kullanılır. Bir günün birden fazla kopyası hesaplamaya ayrı ayrı girmez.

HealthStore yeni onarım anahtarıyla ilk başarılı yenilemede mevcut 28 günlük L1 verisini yeniden işler. Bu iş için 28 günlük kaynak indirmesi başlatılmaz. Sonraki yenilemeler son üç günlük pencereye döner. Anahtar, boş veya readback doğrulaması başarısız işleme sonunda yazılmaz. Standart bugünkü kaynak toplaması normal şekilde devam eder.

## Doğrulama

- Xcode iOS Simulator Debug: BUILD SUCCEEDED.
- Scripts/Validation/check_l2_sqlite.py: 30 kontrollü regresyon geçti. Önceki 22 kontrol korunuyor; yeni kontroller farklı UUID ile aynı aralık, bağımsız kaynak ayrımı, düz/iç içe/dizi Garmin DTO, koçluk indeksinden endpoint fallback, güncelleme seçimi ve DTO tarihini kapsıyor.
- Güncel iPhone veritabanı kopyasından ayrı bir test veritabanı oluşturuldu. Orijinal kopya salt okunur açıldı; SHA-256 test öncesi/sonrası aynı.
- Gerçek L2Engine ve üretim SQLite fonksiyonlarıyla onarım tekrarı: calculated=657, matched=657, missing=0, mismatched=0, extra=0.
- Aynı L1 girdisini ikinci kez işlemek kayıt sayısını artırmadı; yine 657 satır.

## Garmin ekranlarıyla karşılaştırılmış örnek günler

| Gün | Onarım sonrası seçilen kaynak | Toplam uyku | Garmin Connect eşitliği |
|---|---|---:|---|
| 1 Kasım | GarminConnect | 25772 sn | Eşit |
| 2 Kasım | GarminConnect | 22080 sn (6 sa 8 dk) | Eşit |
| 3 Kasım | GarminConnect | 22620 sn (6 sa 17 dk) | Eşit |

2 Kasım Apple Health kaynaklı alternatif sonuç ayrıca 44158'den 22079 saniyeye indi; deep=5640 ve REM=1980 saniye. Apple aktarımındaki bir saniyelik sınır farkı korunuyor; tercih edilen doğrudan Garmin toplamı 22080 saniye.

657 satırın kayıt/okuma eşitliği, her tarih için Garmin ekranına karşı sonuç eşitliği kanıtı değildir. Canlı web karşılaştırması 1–3 Kasım örneklemidir.

## Cihazdaki sonraki adım

Çalışma klasöründeki Swift dosyaları güncel. Xcode ile build/run ve tek Dashboard yenilemesi gerekir. İlk yenilemede `L2 sleep repair completed from persisted L1` ve `missing=0, mismatched=0` beklenir. 2 Kasım'ın uyku grafiği yaklaşık 6 sa 8 dk göstermeli. Cihazdaki yeni sürüm henüz bu turda çalıştırılmadı; gerçek veri tekrarı ayrı kopyada yapıldı.

Açık kalan kapsam: kaynakta silinmiş/düzeltilmiş L1 girdilerinin uzlaştırılması, farklı zamanlarla çakışan evreler, bağımsız gece motorunun eski sonuç temizliği, ortak cihaz tercihi politikası ve kalan beslenme/sıvı/skor geçişleri.
