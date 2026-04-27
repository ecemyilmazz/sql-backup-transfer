# SQL Yedekleme Aktarım Otomasyonu

> 🇬🇧 [Click here for English version / İngilizce versiyon için tıklayın](README.md)

SQL Server `.bak` yedek dosyalarını otomatik olarak `.rar` arşivinde sıkıştırıp uzak sunucuya aktaran bir PowerShell otomasyonu. Aktarım sonrası iki sunucudaki dosya boyutlarını karşılaştırarak bütünlüğü doğrular; boyutlar eşleşirse kaynak `.bak` dosyalarını güvenle silerek disk alanı kazandırır. Tüm akış Windows Görev Zamanlayıcısı ile günlük olarak otomatikleştirilmiştir; herhangi bir hata durumunda mail bildirimi gönderir.

## 🎯 Özellikler

- ✅ Kaynak klasördeki en güncel `.bak` dosyalarını otomatik tespit
- ✅ Günlük tüm yedekleri tek bir `.rar` arşivinde sıkıştırma (WinRAR ile)
- ✅ Uzak sunucuya `robocopy` ile transfer (yarıda kalırsa devam edebilir)
- ✅ Boyut karşılaştırması ile bütünlük doğrulama
- ✅ Yalnızca başarılı doğrulama sonrası kaynak `.bak` silme
- ✅ Her adım için zaman damgalı detaylı loglama
- ✅ Hata durumunda mail bildirimi (.NET SmtpClient ile esnek SMTP desteği)
- ✅ Windows DPAPI ile şifrelenmiş kimlik bilgileri (düz metin şifre yok)

## 🛡️ Güvenlik Mekanizmaları

- **Koşullu silme:** Kaynak `.bak` dosyaları **yalnızca** sıkıştırma + transfer + boyut doğrulama tamamen başarılıysa silinir. Herhangi bir adımda hata olursa orijinaller korunur.
- **Şifrelenmiş kimlik bilgileri:** Mail şifreleri Windows DPAPI ile şifrelenir. DPAPI veriyi belirli bir kullanıcı hesabına ve makineye bağlar; kimlik dosyası başka sunucuya kopyalansa bile çözülemez.
- **Hata izolasyonu:** Tek bir dosya silinemese bile süreç durmaz, her hata ayrı loglanır.
- **Yeniden deneme:** Ağ transferleri otomatik yeniden dener (3 deneme, 30sn bekleme) — `robocopy /Z` ile.

## 📋 Gereksinimler

- Windows Server 2016 veya üzeri
- PowerShell 5.0+
- WinRAR (komut satırı `Rar.exe` aracı)
- Uzak SMB paylaşımına yazma izni
- (Opsiyonel) Mail bildirimleri için SMTP sunucu erişimi

## 🚀 Kurulum

### 1. Klasör Yapısı

```
C:\Scripts\         → BackupTransfer.ps1 buraya
C:\SQL\BACKUP\      → SQL Server'ın yedek çıktı klasörü
C:\SQL\TempRar\     → Geçici .rar klasörü (otomatik oluşur)
C:\SQL\Logs\        → Log klasörü (otomatik oluşur)
```

### 2. Script Ayarlarını Düzenle

`BackupTransfer.ps1` dosyasını aç ve `AYARLAR` bölümünü düzenle:

```powershell
$BackupSourcePath = "C:\SQL\BACKUP"
$NetworkDestPath  = "\\HEDEF_SUNUCU_IP\paylasim_klasoru"
$SmtpServer       = "smtp.ornekdomain.com"
$MailFrom         = "gonderen@ornekdomain.com"
$MailTo           = "alici@ornekdomain.com"
```

### 3. PowerShell Execution Policy

Yönetici olarak PowerShell aç (tek seferlik ayar):

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine
```

### 4. Mail Kimlik Bilgisini Kaydet (Opsiyonel)

Mail bildirimi kullanacaksan SMTP şifresini DPAPI ile güvenli kaydet:

```powershell
$cred = Get-Credential -UserName "gonderen@ornekdomain.com" -Message "Mail sifresini gir"
$cred | Export-Clixml -Path "C:\Scripts\mail-cred.xml"
```

Mail kullanmayacaksan script içinde `$MailEnabled = $false` yap.

### 5. Mail Yapılandırmasını Test Et (Opsiyonel)

```powershell
$cred = Import-Clixml -Path "C:\Scripts\mail-cred.xml"
$smtp = New-Object Net.Mail.SmtpClient("smtp.ornekdomain.com", 587)
$smtp.Credentials = $cred.GetNetworkCredential()
$mail = New-Object Net.Mail.MailMessage
$mail.From = "gonderen@ornekdomain.com"
$mail.To.Add("alici@ornekdomain.com")
$mail.Subject = "Test"
$mail.Body = "Test mesaji"
$smtp.Send($mail)
```

### 6. Görev Zamanlayıcısı ile Zamanla

1. Görev Zamanlayıcısı aç → **Görev Oluştur**
2. **Genel:** "Kullanıcı oturum açmışsa da açmamışsa da çalıştır" + "En yüksek ayrıcalıklarla çalıştır" aktif
3. **Tetikleyiciler:** Günlük, 05:00 (SQL yedeklemesi bittikten 1 saat sonra)
4. **Eylemler:**
   - Program: `powershell.exe`
   - Bağımsız değişkenler: `-ExecutionPolicy Bypass -NoProfile -File "C:\Scripts\BackupTransfer.ps1"`
5. **Koşullar:** "Görevi yalnızca bilgisayar AC gücündeyse başlat" tikini kaldır
6. **Ayarlar:** "Görev başarısızsa, 15 dakikada bir 3 kez yeniden başlat" aktif

## 📊 Performans

Gerçek dünya test sonuçları (115 GB veri, 27 `.bak` dosyası):

| Aşama | Süre |
|-------|------|
| Sıkıştırma (`-m1` hızlı mod) | 12.3 dk |
| Ağ transferi (gigabit LAN) | 15.2 dk |
| Boyut doğrulama | 5 dk |
| **Toplam** | **~33 dk** |

> Sıkıştırma seviyesi `-m1` (en hızlı) ile `-m5` (en yüksek) arasında ayarlanabilir. `.bak` dosyaları zaten sıkıştırılmış veri içerdiği için `-m1` genellikle zaman/alan dengesinde optimaldir.

## 📝 Örnek Log Çıktısı

```
2026-04-27 05:00:00 - === Yedekleme aktarimi basladi ===
2026-04-27 05:00:00 - 27.04.2026 tarihli 27 adet .bak bulundu (toplam 115.83 GB)
2026-04-27 05:00:00 - Sikistirma basliyor: 27-04-2026 04-00.rar
2026-04-27 05:12:18 - Sikistirma bitti: 13.29 GB (12.3 dk)
2026-04-27 05:12:18 - Hedefe kopyalama basliyor: \\HEDEF\paylasim
2026-04-27 05:27:30 - Kopyalama bitti (15.2 dk)
2026-04-27 05:32:48 - Boyut dogrulamasi OK (14272317045 bayt)
2026-04-27 05:32:54 - 27 / 27 dosya silindi (115.83 GB alan bosaltildi)
2026-04-27 05:33:26 - === Aktarim basariyla tamamlandi ===
```

## ⚠️ Hata Bildirimleri

Script aşağıdaki durumlarda mail bildirimi atar:

- Kaynak klasörde `.bak` dosyası bulunamadığında
- WinRAR sıkıştırma başarısız olduğunda
- robocopy transfer hatası olduğunda
- Yerel ve uzak dosya boyutları eşleşmediğinde
- Kaynak dosyalar silinemediğinde (uyarı, transfer yine başarılı)
- Beklenmedik PowerShell hatalarında

## 🔄 Bakım

### Mail şifresi değişirse:
```powershell
$cred = Get-Credential -UserName "gonderen@ornekdomain.com"
$cred | Export-Clixml -Path "C:\Scripts\mail-cred.xml"
```

### Görev Zamanlayıcısı hesap şifresi değişirse:
Görev Zamanlayıcısı → görev özellikleri → Tamam'a bas → yeni şifreyi gir.

## 📂 Dosyalar

- `BackupTransfer.ps1` — Ana otomasyon scripti
- `README.md` — İngilizce dokümantasyon
- `README.tr.md` — Türkçe dokümantasyon (bu dosya)
- `LICENSE` — MIT Lisansı
- `.gitignore` — Git dışlama kuralları

## 🛠️ Kullanılan Teknolojiler

- **PowerShell 5.0+** — Script ve otomasyon
- **WinRAR** — Sıkıştırma motoru
- **robocopy** — Dayanıklı dosya transferi (Windows yerleşik)
- **Windows Görev Zamanlayıcısı** — İş zamanlama
- **.NET SmtpClient** — Mail gönderimi
- **Windows DPAPI** — Kimlik şifreleme

## 📜 Lisans

MIT Lisansı — detaylar için [LICENSE](LICENSE) dosyasına bakın.

## 🤝 Katkıda Bulunma

Bu proje kişisel bir otomasyon ihtiyacından doğdu, ancak benzer ihtiyacı olan herkese yardımı dokunabilir. İyileştirme önerin varsa issue açabilir veya pull request gönderebilirsin.

---

**⚠️ Önemli:** Bu scripti production ortamında kullanmadan önce test ortamında deneyin. Yedekleme stratejinizin önemli bir parçası olmadan önce mutlaka aktarılan bir arşivden test restore yaparak yedek zincirinin uçtan uca çalıştığını doğrulayın.
