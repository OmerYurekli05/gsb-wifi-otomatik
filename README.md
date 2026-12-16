# GSB WiFi otomatik giriş (Windows)

KYK/GSB yurtlarındaki **GSBWIFI** ağına otomatik bağlanan, giriş sayfasını kendisi dolduran ve bağlantı koptuğunda yeniden bağlanan küçük bir Windows aracı. Masaüstüne **GSB Bağlan** ve **GSB Çıkış** simgeleri ekler. Saatin yanındaki simgenin rengi bağlantı durumunu gösterir.

> **Resmi değildir.** Gençlik ve Spor Bakanlığı ya da GSB ile hiçbir ilişkisi yoktur. Yalnızca kendi GSB hesabınla, kendi bilgisayarında kullan. Kullanım sorumluluğu kullanıcıya aittir.

## Gizlilik: hiçbir veri toplanmaz
- **TC kimlik numaran ve şifren yalnızca senin bilgisayarında** `%USERPROFILE%\GSBWifi\kimlik.xml` dosyasında saklanır. Dosya Windows DPAPI ile şifrelidir; yalnızca o bilgisayardaki senin Windows hesabın açabilir. Başka bir bilgisayara kopyalansa da açılamaz.
- Scriptler **yalnızca şu adreslere** bağlanır:
  - `wifi.gsb.gov.tr`: GSB'nin kendi giriş sayfası. TC ve şifre yalnızca buraya, HTTPS ile ve sertifika doğrulamasıyla gönderilir.
  - `www.msftconnecttest.com/connecttest.txt`: Windows'un kendi de kullandığı "internet var mı?" testi. Bu adrese hiçbir kişisel bilgi gönderilmez.
- **Sahte ağa karşı koruma:** TC ve şifre yalnızca adresi tam olarak `https://wifi.gsb.gov.tr` olan sayfaya gönderilir. Biri "GSBWIFI" adında sahte bir ağ kurup seni kendi sitesine yönlendirse bile bilgiler gönderilmez ve günlüğe "GUVENLIK" uyarısı yazılır.
- Telemetri, analitik, uzak sunucu ya da otomatik güncelleme **yok**. Kod düz PowerShell'dir; her satırını okuyabilirsin.
- Günlük dosyası (`gsb.log`) yalnızca senin bilgisayarında durur ve içine TC ya da şifre **yazılmaz**.
- Teşhis aracı, portal sayfasının yapısını `GSB-teshis.txt` dosyasına yazar. Bu dosyada da TC ve şifre yoktur; yine de **paylaşmadan önce içine bir göz at**. `teshis-portal.html` dosyası giriş yapılmış sayfanın ham hâlidir ve adını içerebilir; bu dosyayı **paylaşma**.

## Dosyalar
| Dosya | Ne yapar |
|---|---|
| `GSB-Kurulum.ps1` | Scriptleri `%USERPROFILE%\GSBWifi` klasörüne kopyalar, masaüstüne ve Başlat menüsüne kısayolları ekler. |
| `GSB-Baglan.ps1` | GSBWIFI'ye bağlanır, giriş yapar ve 15 saniyede bir kontrol eder. Bağlantı koparsa yeniden bağlanır, oturum düşerse tekrar giriş yapar. Saatin yanında bir simge gösterir. |
| `GSB-Cikis.ps1` | İzlemeyi durdurur, portaldan çıkış yapar ve (yalnızca GSB ağındaysan) WiFi'yi keser. |
| `GSB-Baslat.vbs` | Kısayolların PowerShell'i pencere açmadan başlatması için küçük bir başlatıcı. |
| `GSB-Teshis.ps1` | Giriş ya da çıkış çalışmazsa portal sayfasının yapısını rapor eder. |
| `GSB-DpiIzin.ps1` | İsteğe bağlı. GoodbyeDPI kullanıyorsan bir kez çalıştırılır (aşağıya bak). `-Geri` ile geri alınır. |
| `GSB-Optimize.ps1` | İsteğe bağlı, yönetici izni ister. WiFi kartını kalabalık ağa göre ayarlar: 5 GHz tercihi, güç tasarrufunu kapatma. Eski ayarları yedekler; `-Geri` ile geri alınır. |
| `GSB-GeriAl.ps1` | Bu araçların sistemde değiştirdiği her şeyi tek seferde geri alır. İstersen tüm dosyaları da siler. |
| `GSB-Ortak.ps1` | Diğer scriptlerin ortak fonksiyonları. |

## Kurulum
1. Bu depoyu indir (**Code → Download ZIP**) ve bir klasöre çıkar.
2. O klasörde PowerShell açıp şunu çalıştır:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\GSB-Kurulum.ps1
   ```
3. Masaüstündeki **GSB Bağlan**'a tıkla. İlk seferde açılan pencereye TC kimlik numaranı ve GSB WiFi şifreni yaz.

Simgenin renkleri: 🟢 internet var · 🟡 bağlanıyor · 🔴 internet yok · ⚪ başka bir ağdasın. Sağ tık menüsünde şunlar var: şimdi bağlan, günlüğü aç, teşhis, şifreyi değiştir, çıkış.

* Şifreyi değiştirmek için: sağ tık → *TC / şifreyi değiştir* ya da `GSB-Kurulum.ps1 -KimlikDegistir`.
* Windows açılınca otomatik başlatmak için: `GSB-Kurulum.ps1 -OtomatikBaslat`.
* Hepsini kaldırmak için: Başlat menüsü → **GSB Geri Al** ya da `GSB-Kurulum.ps1 -Kaldir`.

Gereksinimler: Windows 10/11 ve Windows PowerShell 5.1 (Windows'ta hazır gelir). Ek bir program kurmaya gerek yok.

## Giriş sırasında karşılaşılabilecek durumlar
- **Hesabın başka bir cihazda açık** ("maksimum cihaz hakkı dolu"): Simge kırmızı olur ve bildirim çıkar. Sağ tık menüsünde **Diğer cihazı çıkar ve bağlan** belirir; tıklarsan diğer cihazın oturumu sonlandırılır ve bu bilgisayarla giriş yapılır. Bu sırada script 5 dakikada bir yeniden dener, yani diğer cihaz kendiliğinden çıkarsa giriş kendiliğinden olur. `ayarlar.json` içindeki `OtherDevicePolicy` ayarı:
  - `"ask"` (varsayılan): menüden onay bekler.
  - `"auto"`: sormadan diğer cihazı çıkarır.
  - `"never"`: asla çıkarmaz.
- **TC/şifre hatalı:** Hesabın kilitlenmemesi için otomatik giriş **durur**. Sağ tık → *TC / şifreyi değiştir* ya da *Şimdi bağlan* ile tekrar başlar. Portal belirgin bir hata göstermeden giriş formuna 3 kez üst üste geri dönerse de durur.
- **CAPTCHA (güvenlik doğrulaması):** Script şifreyi göndermez ve durur. Bir kez tarayıcıdan giriş yap, sonra *Şimdi bağlan*'a tıkla.
- **Kota:** Giriş yapıldığında kalan kota okunur ve sağ tık menüsünde, simgenin üzerine gelince de görünür (ör. *Kalan 31,2 / 32 GB (bitiş 31.12.2026)*). *Kotayı yenile* ile güncellenir. Ana kota `LowQuotaGB` (varsayılan 2 GB) altına inince bir kez uyarır. Yalnızca paket bilgileri (`kota.json`) kaydedilir; adın ya da TC'n kaydedilmez.

## GoodbyeDPI kullanıyorsan
GoodbyeDPI'ın DNS yönlendirmesi (ör. `--dns-addr 1.1.1.1`) açıkken `wifi.gsb.gov.tr` adresi çözülemez, çünkü bu ad yalnızca GSB'nin kendi DNS'inde vardır. Bu durumda giriş sayfası açılmaz ve Windows ağı "Unidentified network" (Tanımlanamayan ağ) olarak gösterir.

* İzleyici, giriş gerektiğinde GoodbyeDPI/zapret servisini **birkaç saniyeliğine durdurur**, girişi yapar ve **hemen tekrar başlatır**.
* Bunu yapmadan önce ağın DNS sunucusuna portalın orada olup olmadığını sorar. Ev ya da telefon ağındaysan GoodbyeDPI'a hiç dokunmaz.
* Durdurma işlemi bir kez izin ister: Başlat menüsü → **GSB GoodbyeDPI Izni** (yönetici onayı gerekir). Bu adım yalnızca senin kullanıcına, yalnızca GoodbyeDPI/zapret servisi için başlat/durdur izni ekler. `GSB-DpiIzin.ps1 -Geri` ile geri alınır.
* Emniyet önlemi: Script, durdurduğu servisi bir dosyaya not eder. Bir çökme ya da kapanma olursa bir sonraki çalışmada servisi geri açar.
* İstemezsen `ayarlar.json` içinde `"PauseDpiForLogin": false` yap.

## Hız ve kararlılık önerileri
1. **Rastgele donanım adresini kapat:** Ayarlar → Ağ ve İnternet → Wi-Fi → Bilinen ağları yönet → GSBWIFI → *Rastgele donanım adresleri: Kapalı*. Portal oturumu büyük ihtimalle MAC adresine bağlı; adres değişirse sürekli yeniden giriş gerekir.
2. **Konum iznini aç (önerilir):** Ayarlar → Gizlilik ve güvenlik → Konum → *Masaüstü uygulamalarının konuma erişmesine izin ver*. Windows, bağlı olunan WiFi'nin adını programlara yalnızca bu izinle verir. İzin açıkken script hangi ağda olduğunu kesin bilir ve WiFi koptuğunda kendisi yeniden bağlanabilir. Konumun hiçbir yere gönderilmez.
3. **5 GHz:** Kartın destekliyorsa `GSB-Optimize.ps1` 5 GHz bandını tercih eder; 2,4 GHz yurtlarda çok kalabalıktır.
4. **Ölçülü bağlantı:** GSBWIFI'yi ölçülü bağlantı yaparsan Windows Update ve OneDrive büyük indirmelerle hattı doldurmaz.
5. **Şifreli DNS** kullanıyorsan "şifreli tercih edilir" seçeneğini kullan. "Yalnızca şifreli" seçersen giriş sayfası açılmaz.

## Sorun giderme
* Simge kırmızı kalıyorsa sağ tık → **Günlüğü aç** ve son satırlara bak.
* Giriş formu ya da çıkış butonu bulunamıyorsa sağ tık → **Teşhis raporu oluştur**. Masaüstünde `GSB-teshis.txt` oluşur.
* Script giriş formunu ve çıkış butonunu portal sayfasından kendisi okur (Spring `j_spring_security_check` girişi, JSF/PrimeFaces "End Session" çıkışı). Portal değişirse `ayarlar.json` içindeki `LoginAction`, `UserField` ve `PassField` alanlarıyla elle ayarlanabilir.

## Testler
Gerçek portala, WiFi'ye ya da GoodbyeDPI'a dokunmadan, sahte portal yanıtlarıyla bütün akışları dener: normal giriş, hatalı şifre, CAPTCHA, başka cihaz, sahte siteye yönlendirme, çıkış ve kota.
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\GSB-Testler.ps1
```

## Lisans
MIT. Ayrıntılar için [LICENSE](LICENSE) dosyasına bak.
