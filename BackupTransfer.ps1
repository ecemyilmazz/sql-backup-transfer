# =============================================================================
#  SQL YEDEKLEME AKTARIM SCRIPTI (Mail Bildirim Ozellikli)
# =============================================================================
#  Amac:
#    SQL Server her gece 04:00'te belirlenen klasore .bak dosyalari yazar.
#    Bu script:
#      1) En son olusan .bak dosyalarini bulur
#      2) Hepsini tek bir .rar dosyasinda sikistirir
#      3) Karsi sunucudaki paylasim klasorune kopyalar
#      4) Kopyalama dogrulanirsa kaynak .bak dosyalarini siler
#      5) HATA OLURSA belirlenen mail adresine bildirim atar
#
#  Calisma Sekli:
#    Bu script Windows Gorev Zamanlayicisi (Task Scheduler) tarafindan her gun
#    sabah 05:00'te otomatik calistirilir.
#
#  Kullanim:
#    1) Asagidaki AYARLAR bolumunu kendi ortaminiza gore duzenleyin
#    2) Mail kimlik dosyasini olusturun (README.md icindeki talimatlari izleyin)
#    3) Task Scheduler'a ekleyin
#
#  Loglar:
#    Her calisma belirlenen log dosyasina yazilir.
#
#  Mail Bilgileri:
#    Sifre $MailCredPath dosyasinda Windows DPAPI ile sifreli durur.
#    Bu dosya SADECE olusturuldugu sunucu + olusturan kullanici hesabi
#    kombinasyonu ile okunur. Baska bir sunucuya kopyalansa bile cozulemez.
#
#  GUVENLIK NOTU:
#    Kaynak .bak dosyalari SADECE su 3 kosul saglandiginda silinir:
#      - WinRAR sikistirma basarili
#      - robocopy ile transfer basarili
#      - Yerel ve uzak dosya boyutlari ayni
# =============================================================================


# -----------------------------------------------------------------------------
# AYARLAR - Kendi ortaminiza gore duzenleyin
# -----------------------------------------------------------------------------

# SQL Server'in .bak dosyalarini yazdigi kaynak klasor
$BackupSourcePath = "C:\SQL\BACKUP"

# Sikistirma sirasinda .rar dosyasinin olusturulacagi gecici yerel klasor
$LocalRarPath = "C:\SQL\TempRar"

# Hedef sunucudaki paylasim yolu (UNC formatinda)
$NetworkDestPath = "\\HEDEF_SUNUCU_IP\paylasim_klasoru"

# WinRAR'in komut satiri executable'i (kurulum yolunuza gore degisebilir)
$RarExePath = "C:\Program Files\WinRAR\Rar.exe"

# Log dosyasinin yolu
$LogPath = "C:\SQL\Logs\BackupTransfer.log"

# Yerel TempRar klasorunde .rar dosyalari kac gun saklansin?
$LocalRetentionDays = 2

# --- MAIL AYARLARI ---
$MailEnabled    = $true                                      # Mail bildirimleri acik mi?
$MailCredPath   = "C:\Scripts\mail-cred.xml"                 # Sifrelenmis kimlik dosyasi yolu
$SmtpServer     = "smtp.ornekdomain.com"                     # SMTP sunucu adresi
$SmtpPort       = 587                                        # SMTP portu (genelde 587)
$SmtpUseSsl     = $false                                     # STARTTLS kullanilsin mi?
$MailFrom       = "gonderen@ornekdomain.com"                 # Gonderen mail adresi
$MailTo         = "alici@ornekdomain.com"                    # Hata bildirimleri kime gitsin
$ServerName     = "SUNUCU_IP_VEYA_ADI"                       # Mail icerigi icin sunucu adi


# -----------------------------------------------------------------------------
# LOG FONKSIYONU - Her satiri zaman damgasiyla log dosyasina ve ekrana yazar
# -----------------------------------------------------------------------------
function Write-Log {
    param([string]$Message)
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "$ts - $Message"
    $line | Out-File -FilePath $LogPath -Append -Encoding UTF8
    Write-Host $line
}


# -----------------------------------------------------------------------------
# MAIL FONKSIYONU - Hata durumunda bildirim mail atar
# -----------------------------------------------------------------------------
# Send-MailMessage komutu bazi mail sunucularinda HELO sorunu yasayabiliyor,
# bu yuzden .NET SmtpClient'i dogrudan kullaniyoruz.
function Send-HataMail {
    param(
        [string]$HataMesaji,
        [string]$Asama
    )

    if (-not $MailEnabled) { return }

    try {
        if (-not (Test-Path $MailCredPath)) {
            Write-Log "UYARI: Mail kimlik dosyasi bulunamadi: $MailCredPath"
            return
        }
        $cred = Import-Clixml -Path $MailCredPath

        $tarih = Get-Date -Format "dd.MM.yyyy HH:mm:ss"
        $tarihKisa = Get-Date -Format "dd.MM.yyyy"

        $body = @"
Merhaba,

$ServerName sunucusundaki SQL yedekleme aktarim scripti hata verdi.

Tarih: $tarih
Asama: $Asama
Hata : $HataMesaji

Detayli log: $LogPath

Bu otomatik bir mesajdir.
"@

        $smtp = New-Object Net.Mail.SmtpClient($SmtpServer, $SmtpPort)
        $smtp.Credentials = $cred.GetNetworkCredential()
        $smtp.EnableSsl = $SmtpUseSsl

        $mail = New-Object Net.Mail.MailMessage
        $mail.From = $MailFrom
        $mail.To.Add($MailTo)
        $mail.Subject = "[HATA] SQL Yedekleme Aktarimi Basarisiz - $tarihKisa"
        $mail.Body = $body
        $mail.BodyEncoding = [System.Text.Encoding]::UTF8
        $mail.SubjectEncoding = [System.Text.Encoding]::UTF8

        $smtp.Send($mail)

        $mail.Dispose()
        $smtp.Dispose()

        Write-Log "Hata maili gonderildi: $MailTo"
    }
    catch {
        Write-Log "UYARI: Hata maili gonderilemedi - $_"
    }
}


# -----------------------------------------------------------------------------
# BASLANGIC - Gerekli klasorler yoksa olustur
# -----------------------------------------------------------------------------

New-Item -ItemType Directory -Force -Path (Split-Path $LogPath) | Out-Null
New-Item -ItemType Directory -Force -Path $LocalRarPath | Out-Null


# -----------------------------------------------------------------------------
# ANA ISLEM
# -----------------------------------------------------------------------------
try {
    Write-Log "=== Yedekleme aktarimi basladi ==="

    # ADIM 1: .bak dosyalarini tespit et
    $allBaks = Get-ChildItem -Path $BackupSourcePath -Filter "*.bak"

    if (-not $allBaks) {
        $hata = "Kaynak klasorde hic .bak dosyasi yok ($BackupSourcePath)"
        Write-Log "HATA: $hata"
        Send-HataMail -HataMesaji $hata -Asama "Dosya tespiti"
        exit 1
    }

    $latestDate = ($allBaks | Sort-Object LastWriteTime -Descending |
                   Select-Object -First 1).LastWriteTime.Date

    $todaysBaks = $allBaks | Where-Object { $_.LastWriteTime.Date -eq $latestDate }

    $totalSizeGB = [math]::Round((($todaysBaks | Measure-Object Length -Sum).Sum)/1GB, 2)
    Write-Log "$($latestDate.ToString('dd.MM.yyyy')) tarihli $($todaysBaks.Count) adet .bak bulundu (toplam $totalSizeGB GB)"


    # ADIM 2: RAR dosya adini belirle
    $rarName = "$($latestDate.ToString('dd-MM-yyyy')) 04-00.rar"
    $rarFull = Join-Path $LocalRarPath $rarName

    if (Test-Path $rarFull) {
        Remove-Item $rarFull -Force
    }


    # ADIM 3: WinRAR ile sikistir
    Write-Log "Sikistirma basliyor: $rarName"

    $listFile = Join-Path $env:TEMP "baklist_$(Get-Random).txt"
    $todaysBaks.FullName | Out-File -FilePath $listFile -Encoding ASCII

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & $RarExePath a -ep1 -m1 -y -idq "$rarFull" "@$listFile"
    $sw.Stop()
    Remove-Item $listFile -Force

    if ($LASTEXITCODE -ne 0) {
        $hata = "WinRAR sikistirma basarisiz (exit kodu: $LASTEXITCODE)"
        Write-Log "HATA: $hata"
        Send-HataMail -HataMesaji $hata -Asama "Sikistirma"
        exit 1
    }

    $rarSizeGB = [math]::Round((Get-Item $rarFull).Length/1GB, 2)
    Write-Log "Sikistirma bitti: $rarSizeGB GB ($([math]::Round($sw.Elapsed.TotalMinutes,1)) dk)"


    # ADIM 4: robocopy ile hedefe kopyala
    Write-Log "Hedefe kopyalama basliyor: $NetworkDestPath"
    $sw.Restart()

    robocopy $LocalRarPath $NetworkDestPath $rarName /R:3 /W:30 /Z /NFL /NDL /NP | Out-Null

    $sw.Stop()

    if ($LASTEXITCODE -ge 8) {
        $hata = "robocopy transfer basarisiz (exit kodu: $LASTEXITCODE) - Hedef: $NetworkDestPath"
        Write-Log "HATA: $hata"
        Send-HataMail -HataMesaji $hata -Asama "Hedefe kopyalama"
        exit 1
    }
    Write-Log "Kopyalama bitti ($([math]::Round($sw.Elapsed.TotalMinutes,1)) dk)"


    # ADIM 5: Boyut dogrulamasi
    Write-Log "Boyut dogrulamasi yapiliyor..."
    $localSize  = (Get-Item $rarFull).Length
    $remoteSize = (Get-Item (Join-Path $NetworkDestPath $rarName)).Length

    if ($localSize -ne $remoteSize) {
        $hata = "Yerel ve uzak dosya boyutlari farkli (yerel=$localSize uzak=$remoteSize) - .bak dosyalari KORUNUYOR"
        Write-Log "HATA: $hata"
        Send-HataMail -HataMesaji $hata -Asama "Boyut dogrulama"
        exit 1
    }
    Write-Log "Boyut dogrulamasi OK ($localSize bayt)"


    # ADIM 6: Kaynak .bak dosyalarini sil
    Write-Log "Kaynak .bak dosyalari siliniyor..."
    $silinen = 0
    $silinenBoyutGB = 0
    $silinemedi = @()

    foreach ($bak in $todaysBaks) {
        try {
            $silinenBoyutGB += $bak.Length / 1GB
            Remove-Item $bak.FullName -Force -ErrorAction Stop
            $silinen++
        }
        catch {
            Write-Log "UYARI: $($bak.Name) silinemedi - $_"
            $silinemedi += $bak.Name
        }
    }
    Write-Log "$silinen / $($todaysBaks.Count) dosya silindi ($([math]::Round($silinenBoyutGB,2)) GB alan bosaltildi)"

    if ($silinemedi.Count -gt 0) {
        $silinemediListesi = $silinemedi -join ", "
        $hata = "Bazi .bak dosyalari silinemedi (transfer basarili): $silinemediListesi"
        Send-HataMail -HataMesaji $hata -Asama "Kaynak temizleme"
    }


    # ADIM 7: Yerel TempRar'daki eski .rar'lari temizle
    Get-ChildItem $LocalRarPath -Filter "*.rar" |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$LocalRetentionDays) } |
        Remove-Item -Force -ErrorAction SilentlyContinue

    Write-Log "=== Aktarim basariyla tamamlandi ==="
}
catch {
    $hata = "$_"
    Write-Log "KRITIK HATA: $hata"
    Write-Log $_.ScriptStackTrace
    Send-HataMail -HataMesaji $hata -Asama "Beklenmedik hata"
    exit 1
}
