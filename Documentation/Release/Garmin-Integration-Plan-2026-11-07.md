# Zindivo — Garmin bağlantısı ve dağıtım planı

7 Kasım 2026 · Kaynak ve kod incelemesi. Hesapla giriş yapılmadı, anahtar üretilmedi, canlı API çağrısı yapılmadı. Mevcut bağlantı ve kayıtlar değiştirilmedi.

**Karar önerisi:** Kişisel anahtarı kişisel geliştirme seçeneği olarak değerlendir. Her kullanıcının kendi anahtarını girmesini genel dağıtım yetkisinin yerine koyma. İlk yayın için Garmin → Apple Health → Zindivo yolunu doğrula; doğrudan bağlantıyı Zindivo adına uygun Garmin erişimiyle ekle.

| Yol | Doğrulanan kapsam | Zindivo'da iş |
|---|---|---|
| Mevcut doğrudan bağlantı | Garmin mobil istemci kimliği ve DI OAuth/SSO; token bağlı hesaba özel. Zindivo'ya verilmiş dağıtım yetkisi doğrulanmadı. | Mevcut çalışma kişisel test için ayrılmalı. Mağaza sürümünde doğrudan bağlantı kapatılacaksa yalnız düğmeyi gizleme; bütün arka plan çağrılarını da engelle. |
| Resmî Personal API | Kendi hesabının verisi; kişisel anahtar ayrı bir erişim tokenına çevrilir. Garmin, çok kullanıcılı ticari uygulamalar için bunu hedeflemiyor. Ücretsiz çok kullanıcılı dağıtımın izinli olduğu sonucunu da bu belgeden çıkaramayız. | İstenirse ayrı kişisel test bağlantısı; anahtarı Keychain'de tut, URL/loga yazma, süre dolması ve iptalini yönet. Ayrı API uçları ve veri biçimleri için örnek yanıt testi gerekir. |
| Zindivo adına Developer Program | Başvuruyla Starter/Enterprise erişimi ve OAuth 2.0. Kullanıcı Garmin tarafında uygulamaya erişim verir. | Onaylı uygulama kimliği, izin kapsamı, veri teslimi, token ve bağlantı kesme akışını program belgelerine göre kur. Sağlık metrikleri ve geçmiş kapsamı seçilen erişim düzeyinde doğrulanmalı. |
| Apple Health aracılığıyla | Garmin, ayar ve cihaz desteğine göre adım, uyku, nabız, aktif/dinlenme enerjisi, kilo gibi verileri Apple Health'e aktarabilir. Garmin'in listesinde Body Battery yok. | Kullanıcı Garmin Connect'te paylaşımı açar; Zindivo HealthKit'ten okur. Zindivo'da Garmin şifresi istenmez. Aktarılan ölçümleri kaynak etiketiyle göster; gelmeyen metrikleri No data olarak bırak. |

## Doğrudan değiştirilebilecekler

1. **Hesapsız başlangıç:** Zindivo için ayrı hesap şartı olmadan yerel profil; Apple Health izni isteğe bağlı. İlk sürümde Garmin kullanıcılarına Apple Health paylaşım talimatı.
2. **Bağlantı durumu:** Settings'teki sabit Connected/Not Connected yazılarını değiştir. Garmin için gerçekten bağlı olma ve son başarılı senkronizasyon ayrı kavramlar. Apple Health için okuma reddiyle ölçüm eksikliğini aynı sayma.
3. **Bağlantıyı kaldır:** Mevcut `GarminConnectClient.disconnect()` yerel anahtarları temizliyor, fakat kullanıcı düğmesine bağlı değil. Devam eden istek/token yenilemesinin bağlantıyı yeniden canlandırmadığını doğrula. Yerel oturum temizliği ile Garmin tarafında yetki iptalini ayrı göster. Önceden alınan kayıtların ne olacağı açıkça belirtilmeli.
4. **Verileri sil:** Önceki Privacy & Data taslağındaki kapsamı uygula. Silme sonrası otomatik içe aktarım başlamamalı. Kaynak uygulamalardaki asıl verilere dokunma.
5. **Dağıtım sınırı:** Settings ekranı, `HealthStore.refresh` içindeki Garmin gece/günlük çağrıları ve Garmin'in test/backfill ekranları aynı izinli yapılandırmaya bağlı olmalı. Uygulamanın kişisel test davranışıyla dağıtım davranışı ayrılmalı.
6. **Kaynak dönüşümü:** Doğrudan API değişirse yeni yanıtları L1/L2 alanlarına dönüştür; günlük toplam, uyku, HRV, Body Battery ve eksik değerleri ayrı doğrula. Eski ve yeni kaynakları üst üste toplayıp kalori/adımı çift sayma. Hesap değişiminde önceki hesabın önbelleği yeni hesap verisi gibi sunulmamalı.

## Neden yalnız kullanıcı adını URL'ye eklemek yetmez?

Mevcut bazı Garmin uyku/nabız çağrıları zaten profil adını yol içinde kullanıyor; istek yetkisi Bearer tokenla geliyor. Kişisel API'nin Garmin örneğinde uyku, Body Battery ve günlük özet için ayrı uçlar belgelenmiş. Yeni tokenı eski mobil istemci URL'lerine takıp aynı verileri alacağımızı varsaymamalıyız. Body Battery'yi kişisel API'de belge üzerinden gördük; Zindivo'da canlı eşleşmesini test etmedik. Business Health API de Body Battery'yi listeliyor, ancak Starter planındaki kesin alanlar ve tarih aralığı Garmin'den teyit edilmeli.

Kod referansları: `GarminConnectClient.swift` (token/istemci ve disconnect), `GarminConnectView.swift` (SSO ve test kontrolleri), `GarminHealthClient.swift` (uyku/nabız/günlük özet), `HealthStore.swift` (yenileme ve Garmin kaynak seçimi), `L2BodyBatteryEngine.swift` (mevcut günlük özet kaynağı).

## Garmin'e başvurmadan önce yanıtlanacaklar

- Zindivo'nun küçük ölçekli dış test / App Store kullanımı için hangi program ve başvuru gerekiyor?
- Starter kapsamında Body Battery, gece HRV, adımlar, aktif/dinlenme kalorisi ve uyku evreleri var mı? Geçmiş veriler ve veri teslimi nasıl?
- Doğrudan iPhone uygulaması için hangi kayıt/geri dönüş adresi ve token yönetimi gerekiyor? Sunucu gerekiyorsa hangi koşullarda?
- Ücret, kullanıcı sınırı, marka gösterimi, bağlantı iptali ve veriyi saklama şartları neler?

## Kaynaklar

- [Garmin Personal API FAQ](https://developer.garmin.com/gc-developer-program/personal/personal-faq)
- [Garmin Developer Program erişim seçenekleri](https://developer.garmin.com/gc-developer-program/overview/)
- [Garmin Developer Program FAQ](https://developer.garmin.com/gc-developer-program/enterprise/program-faq/)
- [Garmin Health API](https://developer.garmin.com/gc-developer-program/enterprise/health-api/)
- [Garmin'in resmî Personal API örneği](https://github.com/garmin/connect-personal-api-python)
- [Garmin Connect → Apple Health paylaşımı](https://support.garmin.com/en-NZ/?faq=lK5FPB9iPF5PXFkIpFlFPA&productID=125677)
