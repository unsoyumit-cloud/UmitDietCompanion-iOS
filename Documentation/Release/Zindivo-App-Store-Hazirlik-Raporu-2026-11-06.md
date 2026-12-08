# Zindivo — App Store hazırlık raporu

**İnceleme tarihi:** 6 Kasım 2026  
**Karar:** **Henüz App Store gönderimine hazır değil.** Çalışan bir test uygulamamız ve doğrulanmış bir yemek kütüphanemiz var. Gizlilik, yeni kullanıcı akışı ve Garmin dağıtım yetkisi tamamlanmadan mağazaya göndermeyi önermiyorum.

Bu bir Apple kararı veya kabul garantisi değil; mevcut kod ve oluşturulan Release paketi üzerinden yaptığım hazırlık değerlendirmesi. İmzalı arşiv yüklemesi, App Store Connect hesabı ve yeni cihazdaki bütün kullanım senaryoları bu incelemede doğrulanmadı. Uygulamanın davranışını bu çalışma sırasında değiştirmedim.

## 1. Durum tablosu

**Hazır:** incelenen kapsamda kanıt var. **Kısmen:** çalışan temel var, tamamlanacak işler var. **Eksik:** kod/pakette somut eksik bulundu. **Doğrulanmalı:** dış hesap, sözleşme veya cihaz testi gerekiyor.

| Alan | Durum | Sonuç |
|---|---|---|
| Release derlemesi | Hazır | İmzasız iPhoneOS Release derlemesi başarılı. Bu, mağaza doğrulaması değildir. |
| Yemek girişi ve hesaplar | Hazır — test kapsamıyla sınırlı | Yerel kütüphane, öğün düzenleme ve hesap kontrolleri mevcut. |
| Paket içinde kişisel arşiv | Hazır | İncelenen pakette kişisel dışa aktarım dosyaları yok. |
| Gizlilik politikası / destek bilgisi | Eksik | Uygulamada erişilebilir politika ve destek bağlantısı bulunamadı. |
| Privacy manifest | Eksik | UserDefaults kullanımına rağmen pakette PrivacyInfo.xcprivacy yok. |
| Mağazadaki veri beyanları | Doğrulanmalı | App Store Connect ekranlarına erişilip kontrol edilmedi. |
| Garmin dağıtım yetkisi | Doğrulanmalı — yüksek öncelik | Zindivo’ya ait onay/istemci kaydı doğrulanmadı; mevcut mobil istemci kimlikleri var. |
| İlk kullanım / kişiselleştirme | Eksik | Yeni kurulumda geliştiriciye ait örnek profil yaratılıyor. |
| Veri silme / Garmin bağlantısını kaldırma | Eksik | Kullanıcıya açık bütüncül akış bulunamadı. |
| Zindivo hesabı silme | Şimdilik uygulanmıyor | Uygulamada Zindivo hesabı oluşturma akışı bulunamadı. Garmin hesabı ayrı. |
| HealthKit temeli | Kısmen | Yetki ve okuma akışı var; açıklama/kapsam/izin verilmemesi testleri eksik. |
| Sağlık skorları ve coach açıklaması | Kısmen | Hesaplar var; kullanıcıya yöntem ve sınırlar daha açık anlatılmalı. |
| Porsiyon güvenilirliği | Kısmen | 38 eski tarifte 50 g/adet varsayımı inceleme bekliyor. |
| Ayarlardaki çalışan kontroller | Eksik | Sabit durumlar, boş butonlar ve değişmeyen anahtarlar var. |
| Veri güvenliği / yedekleme / loglar | Kısmen | Keychain olumlu; sağlık verisi yaşam döngüsü tamamlanmalı. |
| Fotoğraf/AI özelliği | Mevcut v1 akışında bağımlılık görünmedi | Eski servisler kodda duruyor; yayımlanacak kapsamdan ayıklanmalı. |
| Ödeme / abonelik | Şimdilik uygulanmıyor | Aktif satın alma akışı bulunamadı; ücretsiz v1 varsayımı. |
| iPad ve sürüm kapsamı | Doğrulanmalı | Paket iPad’i de hedefliyor; temiz iPad testi yok. Minimum iOS 26.5. |
| İmzalı arşiv ve App Store doğrulaması | Doğrulanmalı | Yapılmadı. |

## 2. Gönderim öncesi kritik işler

### A01 — Privacy manifest yok — P0 / somut eksik

Kodda UserDefaults ve AppStorage kullanılıyor. Kaynakta ve oluşturulan Release paketinde privacy manifest bulunamadı. Apple, ilgili API kategorileri için gerekçe beyanını ister; eksik beyan gönderimi engelleyebilir. [Apple: Required reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)

**Yapılacak:** Uygulamanın gerçek kullanımını kapsayan PrivacyInfo.xcprivacy eklenmeli; UserDefaults yanında diğer gerekçe gerektiren API’ler taranmalı. Gerekçe kodları tahmin edilmemeli. Manifestin Release paketine girdiği ve App Store doğrulamasından geçtiği kontrol edilmeli.

**Kanıt:** [ContentView — UserDefaults](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/ContentView.swift:11); [FoodCatalog — yerel kalıcılık](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Screens/Nutrition/FoodCatalog.swift:272). Paket manifest sayısı: **0**.

**Bitti sayma koşulu:** Manifest pakette var; gerekçeler kullanılan API’lerle eşleşiyor; yükleme doğrulamasında eksik API beyanı yok.

### A02 — Uygulama içi gizlilik politikası ve destek — P0 / somut eksik

Settings ekranında politika, veri işleme/saklama açıklaması veya destek iletişimi bulunamadı. Repoda yayımlanmış politika adresi de saptanmadı. Bu, dışarıda hiç politika olmadığı iddiası değildir; koddan erişilen bağlantı yok.

**Yapılacak:** Gerçek veri akışına uygun politika hazırlanıp erişilebilir HTTPS adresinde yayımlanmalı. Settings’e Privacy & Data ve Support eklenmeli. Metin; HealthKit/Garmin okumalarını, yerel veritabanını, saklama/silme/bağlantı kesme ve yedekleme davranışını açıklamalı. İnaktif AI kodu varsa etkin özellik gibi beyan edilmemeli. App Store Connect beyanları aynı akışla eşleşmeli. [Apple: gizlilik ve tamamlanmış uygulama kuralları](https://developer.apple.com/app-store/review/guidelines/#privacy)

**Kanıt:** [Settings ekranı](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/ViewModels/SettingsView.swift:8). Kod aramasında Privacy/Terms/Support bağlantısı bulunmadı.

**Bitti sayma koşulu:** Politika ve destek bağlantıları cihazda açılıyor; mağaza alanları doldurulmuş; metin gerçek gönderim/saklama davranışıyla tutarlı.

### A03 — Garmin için Zindivo adına yetki / doğru entegrasyon yolu — P0 / karar ve dış doğrulama

Mevcut giriş Garmin’in mobil uygulama istemci tanımlarıyla DI OAuth/SSO kullanıyor. Kaynakta Zindivo’ya verilmiş uygulama kimliği veya dağıtım iznini gösteren bir belge bulunamadı. Bu kodun çalışması, herkese dağıtım hakkını tek başına kanıtlamaz. Apple üçüncü taraf hizmetine erişim yetkisini sorabilir. [Apple: üçüncü taraf servisleri](https://developer.apple.com/app-store/review/guidelines/#intellectual-property)

Garmin’in güncel programı kişisel erişim ve başvuruyla kullanılan uygulama/işletme erişimini ayrı ele alıyor. Kendi verinle geliştirme ile Zindivo’yu diğer kullanıcıların hesaplarına bağlama kapsamı teyit edilmeli. [Garmin Connect Developer Program](https://developer.garmin.com/gc-developer-program/overview/)

**Kanıt:** [GarminConnectClient — istemci kimliği](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/Garmin/GarminConnectClient.swift:55); [Garmin SSO yapılandırması](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/Garmin/GarminConnectView.swift:516).

**İki yol:** Zindivo adına uygun resmî erişim/onay ve kimliklerle entegrasyonu tamamlamak; veya ilk mağaza sürümünde Garmin bağlantısını çıkarıp Apple Health ve manuel girişle ilerlemek. Sadece arayüzde gizlemek yerine yayımlanan davranış net olmalı.

**Bitti sayma koşulu:** Kullanım/dağıtım yetkisi belgelenmiş ve bağlantı buna uygun; ya da bu özellik ilk sürümde bulunmuyor. İncelemeciye kişisel hesabının şifresi verilmemeli; gerekiyorsa ayrı test hesabı/demo kullanılmalı.

## 3. Yeni kullanıcıyı etkileyen eksikler

### A04 — İlk kurulumda örnek kişisel profil — P1 / somut eksik

Kayıtlı profil yoksa geliştiriciye ait sabit ad, doğum tarihi, boy ve ağırlık hedefleriyle profil oluşturuluyor. Gerçek bir kullanıcının bu değerlerle başlaması ve kişisel öneri alması uygun değil. Onboarding belgesi var, çalışan karşılama akışı bulunamadı.

**Kanıt:** [HealthStore — ilk profil](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/HealthStore.swift:101); [ContentView — doğrudan dashboard](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/ContentView.swift:11).

**Yapılacak:** Kısa karşılama, gerekli kişisel bilgiler, isteğe bağlı sağlık bağlantısı ve açıklanmış hedef kurulumu. Atlanan veriler bilinmiyor kalmalı; başka kişinin ölçüleri varsayılmamalı. İlk açılıştaki otomatik 28 günlük içe aktarımın izin ve bekleme deneyimi ayrıca test edilmeli.

**Bitti sayma koşulu:** Temiz kurulumda kişiye ait profil oluşuyor; HealthKit/Garmin olmadan yemek ve sıvı girişi çalışıyor; boş veri gerçek ölçüm gibi sunulmuyor.

### A05 — Ayarlarda sabit/boş kontroller — P1 / somut eksik

- Apple Health durumu sabit “Connected”; Garmin sabit “Not Connected”.
- Apple Health satırı, Start New Goal ve Zepp Life satırı için boş aksiyonlar var.
- Notifications, Use Metric System, Short Coach Messages ve Coach Emojis anahtarları constant binding ile bağlanmış.
- Garmin bağlantı ekranında 28 günlük backfill ve SQLite/API test araçları hâlâ kullanıcıya açık.

**Kanıt:** [Apple Health durumu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/ViewModels/SettingsView.swift:467); [Garmin durumu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/ViewModels/SettingsView.swift:495); [boş hedef butonu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/ViewModels/SettingsView.swift:189); [değişmeyen tercihler](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/ViewModels/SettingsView.swift:540); [Garmin test ekranı](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/Garmin/GarminConnectView.swift:59).

**Yapılacak:** Gerçek işlevi olmayan kontrolleri ilk sürümden çıkarmak veya tamamlamak; geliştirici araçlarını yalnız geliştirme sürümünde tutmak. HealthKit okuma iznini kesin biliyormuş gibi “Connected” yazmak yerine mevcut veri/bağlantı durumunu açıklamak gerekir. Apple, okuma izninin reddedilmesini uygulamadan gizler. [HealthKit izin modeli](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)

### A06 — Yerel verileri silme ve Garmin bağlantısını kaldırma — P1 / somut eksik

Bireysel yemek/sıvı silme var; tüm kişisel verileri kapsayan kullanıcı akışı bulunmadı. Garmin disconnect işlevi tanımlı ancak arayüzden çağrısı bulunamadı.

**Kanıt:** [disconnect işlevi](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/Garmin/GarminConnectClient.swift:545); [Settings](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/ViewModels/SettingsView.swift:8); [veritabanı konumu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Utilities/DatabaseManager.swift:53); [custom food dışa aktarımı](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Screens/Nutrition/FoodCatalog.swift:272).

**Yapılacak:** Kullanıcı onayıyla profil/geçmiş, öğünler/analizler, sıvılar, L1/L2 kayıtları, tercihler ve yerel dışa aktarım dosyalarını kapsayan silme planı. Garmin tokenları ve ilgili WebKit oturumu da ayrı düşünülmeli. Sildikten sonra otomatik senkronizasyonun verileri hemen geri getirmemesi sağlanmalı. Apple Health’in asıl kayıtlarını uygulamamızdaki kopyalardan ayırmalıyız.

**Hesap silme ayrımı:** Zindivo üyelik sistemi bulunmadığından “hesap açıyorsak hesap silme” zorunluluğunu şu an doğrudan ihlal ediyoruz demiyorum. Garmin’e bağlanmak Zindivo hesabı yaratmakla aynı değildir. Hesap sistemi eklenirse değerlendirme değişir. [Apple hesap silme kapsamı](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion)

### A07 — HealthKit izin kapsamı ve açıklamalar — P1 / kısmen hazır

HealthKit entitlement, isAvailable kontrolü ve izin isteme akışı var. Yazma kümesi boş; uygulama bu akışta yalnız okuyor. Ancak geniş bir sağlık/aktivite/rota kümesi tek seferde isteniyor. Info.plist açıklaması genel; yazma açıklaması okuma ile aynı. Kamera/mikrofon/konuşma/yerel ağ metinleri eski AI akışını anlatıyor.

**Kanıt:** [istenen veri tipleri](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/HealthKitService.swift:82); [toShare boş](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/HealthKitService.swift:327); [Info.plist](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Info.plist:26).

**Yapılacak:** v1’de gerçekten kullanılan tipleri eşleştirip kapsamı gerekçelendirmek; ihtiyaca göre izin istemek; kullanılmayan özellik açıklamalarını temizlemek. İzin vermeme, kısmi veri ve cihazda HealthKit olmaması durumlarını test etmek. İzin tamamlandı sonucunu tüm okuma tiplerine erişim garantisi saymamak.

## 4. Sağlık ve besin hesapları

### A08 — Skorların yöntemi ve sağlık iddiaları — P1 / kısmen hazır

Uyku skoru ve coach kuralları uygulamaya ait hesaplar. Kod içindeki “klinik eşik değildir” yorumu kullanıcıya görünmüyor. Kullanıcıya açık kapsamlı “Skor nasıl hesaplanıyor?” ekranı bulunamadı. Aylık enerji hedefinde tahmin açıklaması olması olumlu.

**Kanıt:** [uyku skoru](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/Providers/L2/L2SleepScoreEngine.swift:22); [coach kuralları](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Models/Coach/Engine/CoachPriorityEngine.swift:64); [enerji hedefi tahmin açıklaması](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Screens/Energy/MonthlyEnergyGoalPicker.swift:22).

**Yapılacak:** Daily Score/uyku skoru için bileşenler, veri kaynağı, eksik veri ve kişisel referans süresi açıklanmalı. Garmin’den gelen Body Battery ile Zindivo’nun kendi skoru ayrılmalı. Mağaza açıklamasında doğrulanmış tıbbi ölçüm, hastalık teşhisi veya tedavi sonucu iddiası kurulmamalı. Bunlar v1 için ürün anlatımı işleridir; sadece uyarı metni eklemek hatalı hesabı düzeltmez. [Apple sağlık doğruluğu başlığı](https://developer.apple.com/app-store/review/guidelines/#physical-harm)

### A09 — Porsiyonlar ve enerji kapsamı — P1 / bilinen kalite işi

306 besin var; kaynak, tarif tahmini, yaklaşık eşleşme ve üretici etiketi ayrımı eklenmiş. Ancak 38 eski tarifin 50 g/adet varsayımı hâlâ inceleme bekliyor. Ayrıca enerji ringi şu an yemek alımını kullanıyor; Liquids’teki kaloriler bu toplama dahil değil. Bu nedenle “günlük toplam alım” ifadesi içecekleri kapsıyormuş izlenimi yaratmamalı.

**Kanıt:** [Kapsam raporu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/Documentation/Food-Library/Audit/Food-Library-Coverage-Review-2026-11-06.md); [yerel besin hesabı](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Screens/Nutrition/FoodCatalog.swift:280); [Enerji hesabı](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/HealthStore.swift:1962).

**Yapılacak:** Doğrulanmamış adetleri gramla açıklaştırmak; gram/adet seçimini anlaşılır kılmak. İçecek kalorilerinin tek kez dahil edildiği ortak alım hesabını kurmak veya kapsamı arayüzde açık belirtmek. Eksik öğünlerle oluşan büyük açığı başarı gibi göstermemek.

## 5. Veri güvenliği ve eski kod

### A10 — Loglar, yedekler ve yerel dosyalar — P1 / doğrulama gerekli

**Olumlu:** Garmin tokenları cihazla sınırlı Keychain erişimiyle saklanıyor; düz tercihlerde saklandığına dair bulgu yok. [Keychain kodu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/Garmin/GarminConnectClient.swift:739)

**Eksik:** Sağlık değerleri ve Garmin ham yanıtları için geliştirme logları var. SQLite ve ek dosyalar için kodda açık yedek dışlama/dosya koruma politikası bulunamadı. Bu bulgu verinin sızdığını veya şifresiz cihaz koruması bulunduğunu kanıtlamaz; varsayılan iOS koruması ayrı konudur.

**Kanıt:** [ham Garmin logu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Services/Garmin/GarminHealthClient.swift:596); [sağlık değerleri logu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Screens/Dashboard/DashboardView.swift:238); [Application Support veritabanı](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Utilities/DatabaseManager.swift:53).

**Yapılacak:** Release’te hassas logları kapatmak/redakte etmek; SQLite, WAL/SHM, tercihler ve export dosyaları için saklama/koruma/yedek politikasını test etmek. Açık iCloud senkronizasyonu bulunmadı; otomatik yedek davranışı ayrıca doğrulanmalı. [Apple yedekleme dokümanı](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup)

### A11 — Eski AI kodu — P2 / mevcut ana akış için engel kanıtı yok

Fotoğraf tanıma/AI servislerinde geliştirme ağı adresleri ve mock analiz kodu duruyor. Buna karşılık aktif MealEntryView → CatalogMealBuilder akışı yerel; mevcut kaynak taramasında kullanıcıya açık fotoğraf/ses girişine veya bu servislere aktif çağrı bulunmadı. Bu nedenle “yemek girişi hâlâ Mac sunucusuna bağımlı” sonucu çıkarmıyorum.

**Kanıt:** [eski servis](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Screens/Nutrition/MealAnalysisService.swift:23); [aktif giriş ekranı](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Screens/Nutrition/MealEntryView.swift:3); [aktif kayıt yolu](/Users/uunsoy/Documents/GitHub/UmitDietCompanion-iOS/UmitDietCompanion/UmitDietCompanion/Screens/Nutrition/FoodCatalog.swift:280).

**Yapılacak:** Kullanılmayan servis ve izin açıklamalarını v1 kapsamından ayırmak. Fotoğraf/AI sonradan açılırsa veri aktarımı, sunucu erişimi ve izinler yeniden incelenmeli.

## 6. Test ve paket bulguları

| Kontrol | Kanıt / sonuç |
|---|---|
| Yayın derlemesi | Release + generic iOS + CODE_SIGNING_ALLOWED=NO: BUILD SUCCEEDED |
| Araç / SDK | Xcode 27.1, iphoneos27.1 SDK |
| Minimum sistem | iOS 26.5; daha eski sistemlere kurulum kapsamı yok |
| Cihaz ailesi | iPhone ve iPad (1,2) |
| Privacy manifest | 0 |
| Paketli SQLite | Yalnız ZindivoFoodLibrary.sqlite; 306 besin; integrity_check=ok |
| Kişisel arşiv | ChatGPT konuşma JSON’ları, kişisel SQLite ve nutrition audit export dosyaları pakette yok |
| Debug audit girişleri | Release binary içinde nutrition preview/export argümanları bulunmadı |
| Gereksiz paket kaynakları | 71 Markdown dosyası var; yayımlama paketinde gereklilikleri incelenmeli |
| Önceki doğrulamalar | 333 besin-kütüphane kontrolü ve 75 katalog/kalıcılık kontrolü önceki son paket çalışmasında geçti; bu rapor çalışmasında tekrar çalıştırılmadı |
| Test sınırlaması | Ana Xcode unit test dosyası hâlâ örnek iskelet; anlamlı kontroller Scripts/Validation altında. UI test kaynağı var, geçmiş çalıştırma sorunu nedeniyle geçiş kanıtı yok |

Derleme günlüğü: `/private/tmp/zindivo-app-store-release-audit.log`. Günlük geçici dizinde olduğundan kalıcı kanıt özeti aynı rapor klasöründeki JSON’a kaydedildi. Derleme başarısı, Apple imzalama/mağaza onayı anlamına gelmez.

**Eksik cihaz senaryoları:** temiz kurulum; HealthKit reddi/kısmi veri; Garmin olmadan kullanım; internetsiz yemek düzenleme; uygulama kapanıp açıldığında kalıcılık; silme ve yeniden senkronizasyon; büyük yazı boyutu; küçük iPhone; iPad; tarih/saat dilimi değişimi. Mevcut kişisel cihazında tekrarlı test yapılmış olması bu matrisi tek başına karşılamaz.

SDK sürümü Apple’ın 2026 için ilan ettiği minimum SDK gereğinin üzerinde; buna rağmen kullanılan Xcode sürümünün gönderim anında kabul edildiği arşiv yüklemesiyle teyit edilmeli. [Apple SDK gereksinimi](https://developer.apple.com/news/?id=ueeok6yw)

## 7. Dışarıdan tamamlanacak mağaza işleri

App Store Connect’teki uygulama kaydı, üyelik/dağıtım imzaları, gizlilik cevapları, destek ve politika URL’leri, yaş derecelendirmesi, açıklamalar, gerçek ekran görüntüleri, hedef bölgeler ve inceleme notları **bu raporda kontrol edilmedi**. Mevcut değiller demiyorum; erişim kanıtı yok.

Yalnız cihaz içinde işlenen veriyi otomatik olarak “biz topluyoruz” diye işaretlemek de, uygulama yerel diye otomatik “hiç veri toplanmıyor” demek de doğru değil. Beyan, geliştirici/üçüncü taraf erişimi ve gerçek dışa aktarım akışlarıyla doldurulmalı. [Apple App Privacy Details](https://developer.apple.com/app-store/app-privacy-details/)

Ücretli özellik veya abonelik akışı bulunmadı; ücretsiz ilk sürüm için ödeme incelemesi şimdilik kapsam dışı. Böyle bir özellik eklenirse satın alma/geri yükleme/abonelik kuralları ayrı iş olur.

## 8. Önerilen iş sırası ve çıkış koşulu

1. **Dağıtım kapsamını sabitle:** İlk sürümde Garmin için yetki yolunu kararlaştır. İlk sürümde yer alacak özellik listesini yaz.
2. **Gizlilik paketi:** Politika + Support + PrivacyInfo.xcprivacy + gerçek veri akışına uygun mağaza cevapları.
3. **İlk kullanıcı:** Sabit kişisel profili kaldır; basit kurulum ve veri/izin yokken kullanılabilir ekranlar.
4. **Privacy & Data:** Yerel verileri silme, Garmin bağlantısını kesme, saklama/yedek ve Release log temizliği.
5. **Arayüzü tamamla:** Boş ayarlar/test butonları, sabit bağlantı durumları, gereksiz kaynak/izinler.
6. **Hesapların anlatımı ve porsiyonlar:** Skor açıklamaları, tahmin etiketleri, içecek kalorisi kapsamı ve 50 g/adet işi.
7. **Temiz kurulum testleri → TestFlight → imzalı arşiv doğrulaması → mağaza gönderimi.** TestFlight bu önerilen kalite sırasının parçasıdır, App Store’a başvurmanın zorunlu önkoşulu değildir.

**Gönderim kararı için:** A01–A03 kapanmış/özellik kapsamıyla çözülmüş olmalı; A04–A10 için seçilen v1 davranışı uygulanıp test edilmeli; mağaza alanları ve cihaz matrisi tamamlanmalı. Şu an geliştirme/test aşamasındayız; kabul yüzdesi vermek için dayanak yok.
