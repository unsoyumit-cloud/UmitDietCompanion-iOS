# Zindivo — ilk kullanım ve veri yönetimi akışı

Durum: uygulama akışı ve kabul koşulları taslağı. Bu dosyanın hazırlanması düğmelerin uygulamaya eklendiği anlamına gelmez. Hiçbir kullanıcı verisi silinmedi veya bağlantı kesilmedi.

## İlk kullanım

Zindivo hesabı zorunlu değil. Apple Account ile giriş, Apple Health izninden ayrıdır. v1 yerel kayıt modelinde Sign in with Apple veya Garmin ile giriş zorunluluğu önerilmiyor.

Önerilen sıra: Welcome → temel kişisel bilgiler/hedefler → isteğe bağlı kaynak bağlantısı → Dashboard. Apple Health, Garmin ve Continue without connecting seçenekleri. Profil başka kullanıcıya ait sabit ad/doğum tarihi/ölçülerden oluşturulmamalı. İzin verilmeden de yemek ve sıvı girişi kullanılabilmeli. Sağlık geçmişi veya bağlantı gerektiren alanlar No data/Connect source göstermeli. Garmin bağlantısı, Zindivo üyeliği yaratmamalı.

## Privacy & Data bölümündeki kontroller

### Disconnect Garmin

Görünür açıklama: Stops future Garmin sync. Previously imported records stay in Zindivo. This does not delete your Garmin account.

Onaydan sonra: aktif senkronizasyonu durdur; ilgili oturum/tokenları Keychain'den ve WebKit oturumundan temizle; isAuthenticated ve arayüz durumunu güncelle. Devam eden isteklerin sonradan oturumu tekrar yazmadığını test et. Resmî entegrasyon sunucu tarafı yetki iptali sunuyorsa uygun iptal işlemini de uygula. Bağlantı kesme, Garmin hesabını silme veya mevcut yemekleri silme işlemi değildir.

### Manage Apple Health access

Apple Health okuma iznini uygulama içinden “geri aldım” diye göstermemeliyiz. Kullanıcıyı izinlerini Sağlık/Ayarlar üzerinden yönetmesi için yönlendir; uygulama içinde ayrıca yerel senkronizasyonu kapatma olanağı ver. Gerçek okuma yetkisi bilinemez; okunabilir veri yokluğu ile kesin ret aynı sayılmamalı.

### Delete all Zindivo data

Açıklama: Deletes your profile, meals, custom foods, drinks and imported health records from Zindivo on this device. Disconnects health sources. Does not delete records in Apple Health or Garmin.

İki aşamalı açık onay. Kullanıcı yanlışlıkla tıklayınca doğrudan silme yok. Silme sırasında aktif işlemler ve arka plan yazmaları durdurulmalı. Silme tamamlandı demeden bütün kaynaklar doğrulanmalı.

Kapsam:
- Kullanıcı profili ve hedef geçmişi.
- Öğünler, analizler, özel besinler ve yemek dosyaları.
- Sıvı kayıtları ve tercihlerde saklanan veriler.
- L1, L2, Garmin ham yanıtları, aktivite ve rota kopyaları, hesap önbellekleri.
- Yerel kullanıcı dışa aktarım dosyaları ve ilgili yan dosyalar.
- Garmin Keychain tokenları, oturum ve WebKit çerezleri.

Uygulamayla gelen ortak besin kütüphanesi korunur. Apple Health/Garmin'deki asıl verilere silme isteği gönderilmez. Geliştiricinin Mac'indeki kişisel ChatGPT arşivi uygulama verisi değildir; bu düğmenin kapsamında bulunmaz.

Silme sonrası: ilk kullanım ekranı; kaynak bağlantıları kullanıcı yeniden seçmeden veri içe aktarılmaz. Sonradan tamamlanan bir senkronizasyon veriyi geri getirmemeli. Canlı kullanıcı verisinde otomatik deneme yapılmaz; ayrı test veritabanı/oturumu kullanılır.

## İlk sürümde düzeltilecek boş kontroller

- Start New Goal: hedef geçmişi işlevine bağla veya çıkar.
- Zepp Life: mevcut sürümde çalışmıyorsa çıkar.
- Apple Health: boş tıklama yerine izin/senkronizasyon açıklaması.
- Sabit Apple Health Connected / Garmin Not Connected etiketleri: gerçek durumla değiştir.
- Notifications, Use Metric System, Short Coach Messages ve Coach Emojis: constant binding yerine gerçekten kayıtlı tercih; desteklenmeyenleri kaldır.
- Garmin API/SQLite test düğmeleri: kullanıcı sürümünden çıkar.

## Garmin dağıtım yetkisi

Mevcut kod Garmin mobil istemcisi kimlikleriyle DI OAuth/SSO kullanıyor; Zindivo'ya ait program onayı bu incelemede doğrulanmadı. Kendi hesabımızdaki teknik erişim genel dağıtım yetkisinin kanıtı değil. Garmin'in kişisel erişim ile uygulama/işletme erişimi program kapsamı netleştirilmeli. Garmin'in güncel programı bireysel geliştirici ve girişimleri de kapsıyor; şirket kurulmasının mutlaka zorunlu olduğu sonucu çıkarılmamalı.

Kaynak: https://developer.garmin.com/gc-developer-program/overview/

Karar: Zindivo adına uygun program/istemciyle ilerle veya ilk mağaza sürümünde Garmin bağlantısını kapsam dışı bırak. Apple Developer üyeliği bu üçüncü taraf yetkisini sağlamaz.
