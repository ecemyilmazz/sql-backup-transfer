# SQL Backup Transfer Automation

> 🇹🇷 [Türkçe versiyon için tıklayın / Click here for Turkish version](README.tr.md)

Automated PowerShell solution that compresses SQL Server `.bak` backup files into a `.rar` archive and transfers it to a remote server. After transfer, it verifies file integrity by comparing sizes on both servers; if they match, the source `.bak` files are safely deleted to free up disk space. The entire workflow is scheduled via Windows Task Scheduler for daily automation, with email notifications sent on any failure.

## 🎯 Features

- ✅ Automatically detects the latest `.bak` files in the source folder
- ✅ Compresses all daily backups into a single `.rar` archive (via WinRAR)
- ✅ Transfers the archive to a remote server using `robocopy` (resume-capable)
- ✅ Verifies file integrity through size comparison
- ✅ Safely deletes source `.bak` files only after successful verification
- ✅ Detailed logging with timestamps for every step
- ✅ Email notifications on failure (using .NET SmtpClient for SMTP flexibility)
- ✅ Encrypted credential storage via Windows DPAPI (no plaintext passwords)

## 🛡️ Safety Mechanisms

- **Conditional deletion:** Source `.bak` files are deleted **only** after compression, transfer, and size verification all succeed. If any step fails, originals are preserved.
- **Encrypted credentials:** Mail passwords are stored using Windows DPAPI, which encrypts data tied to the specific user account and machine. The credential file cannot be decrypted on another server even if copied.
- **Error isolation:** A single failed file deletion doesn't halt the entire process; failures are logged individually.
- **Retry logic:** Network transfers retry automatically (3 attempts, 30s delay) using `robocopy /Z`.

## 📋 Requirements

- Windows Server 2016 or later
- PowerShell 5.0+
- WinRAR (command-line `Rar.exe` utility)
- Write access to a remote SMB share
- (Optional) SMTP server access for email notifications

## 🚀 Installation

### 1. Folder Structure

```
C:\Scripts\         → Place BackupTransfer.ps1 here
C:\SQL\BACKUP\      → SQL Server's backup output folder
C:\SQL\TempRar\     → Temporary .rar storage (auto-created)
C:\SQL\Logs\        → Log file folder (auto-created)
```

### 2. Configure Script Settings

Open `BackupTransfer.ps1` and edit the `AYARLAR` (Settings) section:

```powershell
$BackupSourcePath = "C:\SQL\BACKUP"
$NetworkDestPath  = "\\REMOTE_SERVER_IP\share_folder"
$SmtpServer       = "smtp.yourdomain.com"
$MailFrom         = "sender@yourdomain.com"
$MailTo           = "recipient@yourdomain.com"
```

### 3. Set PowerShell Execution Policy

Run PowerShell as Administrator (one-time setup):

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine
```

### 4. Store Mail Credentials (Optional)

If using email notifications, save the SMTP password securely with DPAPI:

```powershell
$cred = Get-Credential -UserName "sender@yourdomain.com" -Message "Enter mail password"
$cred | Export-Clixml -Path "C:\Scripts\mail-cred.xml"
```

To disable email notifications, set `$MailEnabled = $false` in the script.

### 5. Test Mail Configuration (Optional)

```powershell
$cred = Import-Clixml -Path "C:\Scripts\mail-cred.xml"
$smtp = New-Object Net.Mail.SmtpClient("smtp.yourdomain.com", 587)
$smtp.Credentials = $cred.GetNetworkCredential()
$mail = New-Object Net.Mail.MailMessage
$mail.From = "sender@yourdomain.com"
$mail.To.Add("recipient@yourdomain.com")
$mail.Subject = "Test"
$mail.Body = "Test message"
$smtp.Send($mail)
```

### 6. Schedule with Task Scheduler

1. Open Task Scheduler → **Create Task**
2. **General:** Enable "Run whether user is logged on or not" + "Run with highest privileges"
3. **Triggers:** Daily, 05:00 (1 hour after typical SQL backup completion)
4. **Actions:**
   - Program: `powershell.exe`
   - Arguments: `-ExecutionPolicy Bypass -NoProfile -File "C:\Scripts\BackupTransfer.ps1"`
5. **Conditions:** Uncheck "Start the task only if the computer is on AC power"
6. **Settings:** Enable "If the task fails, restart every 15 minutes, up to 3 times"

## 📊 Performance

Real-world test results (115 GB of data, 27 `.bak` files):

| Stage | Duration |
|-------|----------|
| Compression (`-m1` fast mode) | 12.3 min |
| Network transfer (gigabit LAN) | 15.2 min |
| Size verification | 5 min |
| **Total** | **~33 min** |

> Compression level can be adjusted between `-m1` (fastest) and `-m5` (highest compression). Since `.bak` files contain pre-compressed data, `-m1` is usually optimal for time/space balance.

## 📝 Sample Log Output

```
2026-04-27 05:00:00 - === Yedekleme aktarimi basladi ===
2026-04-27 05:00:00 - 27.04.2026 tarihli 27 adet .bak bulundu (toplam 115.83 GB)
2026-04-27 05:00:00 - Sikistirma basliyor: 27-04-2026 04-00.rar
2026-04-27 05:12:18 - Sikistirma bitti: 13.29 GB (12.3 dk)
2026-04-27 05:12:18 - Hedefe kopyalama basliyor: \\REMOTE\share
2026-04-27 05:27:30 - Kopyalama bitti (15.2 dk)
2026-04-27 05:32:48 - Boyut dogrulamasi OK (14272317045 bayt)
2026-04-27 05:32:54 - 27 / 27 dosya silindi (115.83 GB alan bosaltildi)
2026-04-27 05:33:26 - === Aktarim basariyla tamamlandi ===
```

## ⚠️ Failure Notifications

The script sends email alerts in these scenarios:

- No `.bak` files found in source folder
- WinRAR compression failure
- robocopy transfer failure
- File size mismatch between local and remote
- Source file deletion errors (warning only, transfer still successful)
- Unexpected PowerShell errors

## 🔄 Maintenance

### Updating mail password:
```powershell
$cred = Get-Credential -UserName "sender@yourdomain.com"
$cred | Export-Clixml -Path "C:\Scripts\mail-cred.xml"
```

### Updating Task Scheduler account password:
Open Task Scheduler → task properties → click OK → enter new password.

## 📂 Files

- `BackupTransfer.ps1` — Main automation script
- `README.md` — English documentation (this file)
- `README.tr.md` — Turkish documentation
- `LICENSE` — MIT License
- `.gitignore` — Git exclusion rules

## 🛠️ Tech Stack

- **PowerShell 5.0+** — Scripting and automation
- **WinRAR** — Compression engine
- **robocopy** — Resilient file transfer (built into Windows)
- **Windows Task Scheduler** — Job scheduling
- **.NET SmtpClient** — Email delivery
- **Windows DPAPI** — Credential encryption

## 📜 License

MIT License — see [LICENSE](LICENSE) file for details.

## 🤝 Contributing

This project was born out of a personal automation need but may help others with similar requirements. Feel free to open issues or submit pull requests for improvements.

---

**⚠️ Important:** Always test this script in a non-production environment first. Before relying on it as part of your backup strategy, perform a test restore from a transferred archive to verify the backup chain works end-to-end.
