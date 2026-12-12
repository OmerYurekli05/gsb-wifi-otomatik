# GSB-Baglan.ps1 - GSB WiFi'ye baglanir, portala giris yapar ve baglantiyi izler.
# Baglanti koparsa / portal oturumu duserse otomatik tekrar baglanir.
# Gorev cubugu bildirim alaninda (saatin yaninda) bir simge gosterir:
#   yesil = internet var, sari = baglaniyor, kirmizi = baglanti yok, gri = baska agdasiniz
# Sag tik menusu: Simdi baglan / Gunlugu ac / Cikis yap

param([switch]$Once)   # -Once: tek seferlik giris dener ve cikar (izleme yok)

. "$PSScriptRoot\GSB-Ortak.ps1"
$cfg = Get-GsbConfig

if ($Once) {
    if (-not (Test-GsbOnTargetSsid $cfg)) { Connect-GsbWifi $cfg; Start-Sleep 6 }
    $s = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $r = Invoke-GsbLogin $cfg $s
    Write-Output "Sonuc: $r"
    exit ([int]($r -ne 'OK'))
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# ---- tek kopya calissin
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\GSBWifiIzleyici', [ref]$createdNew)
Write-GsbLog "GSB-Baglan baslatildi (PID $PID)."
if (-not $createdNew) {
    Write-GsbLog 'Ikinci kopya: izleyici zaten calisiyor.'
    Show-GsbMessage 'GSB WiFi zaten calisiyor. Saatin yanindaki simgeye bakin (gorunmuyorsa ^ okuna tiklayin).'
    exit
}
Remove-Item $GsbStopFlag -ErrorAction SilentlyContinue
Set-Content -Path $GsbPidFile -Value $PID
[void](Restore-GsbDpiIfNeeded)   # onceki calismadan kapali kalan GoodbyeDPI varsa ac

if (-not (Get-GsbCredential)) {
    if (-not (Set-GsbCredential)) {
        Write-GsbLog 'Kimlik girilmedi, cikiliyor.'
        Remove-Item $GsbPidFile -ErrorAction SilentlyContinue
        $mutex.ReleaseMutex(); exit
    }
}

$icons = @{
    Online  = [System.Drawing.Icon]::FromHandle((New-GsbBitmap ([System.Drawing.Color]::FromArgb(22, 163, 74)) 'wifi' 32).GetHicon())
    Busy    = [System.Drawing.Icon]::FromHandle((New-GsbBitmap ([System.Drawing.Color]::FromArgb(234, 179, 8)) 'wifi' 32).GetHicon())
    Offline = [System.Drawing.Icon]::FromHandle((New-GsbBitmap ([System.Drawing.Color]::FromArgb(220, 38, 38)) 'wifi' 32).GetHicon())
    Other   = [System.Drawing.Icon]::FromHandle((New-GsbBitmap ([System.Drawing.Color]::FromArgb(107, 114, 128)) 'wifi' 32).GetHicon())
}

$script:session      = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$script:state        = ''
$script:failCount    = 0
$script:nextLoginAt  = [datetime]::MinValue
$script:busy         = $false
$script:lastWifiTry  = [datetime]::MinValue

$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Icon = $icons.Busy
$notify.Text = 'GSB WiFi: baslatiliyor'
$notify.Visible = $true

function Set-State([string]$st, [string]$text, [bool]$balloon = $true) {
    $notify.Icon = $icons[$st]
    $t = "GSB WiFi: $text"
    if ($t.Length -gt 63) { $t = $t.Substring(0, 63) }
    $notify.Text = $t
    $statusItem.Text = "Durum: $text"
    if ($balloon -and $script:state -ne "$st|$text") {
        $icon = if ($st -eq 'Offline') { 'Warning' } else { 'Info' }
        $notify.ShowBalloonTip(3000, 'GSB WiFi', $text, $icon)
    }
    $script:state = "$st|$text"
}

function Invoke-Tick([bool]$force = $false) {
    if ($script:busy) { return }
    $script:busy = $true
    try {
        [void](Restore-GsbDpiIfNeeded)
        $ssid = Get-GsbCurrentSsid
        if ($null -eq $ssid) {
            # WiFi bagli degil -> GSBWIFI'ye baglanmayi dene (30 sn'de bir)
            if ($force -or ((Get-Date) - $script:lastWifiTry).TotalSeconds -ge 30) {
                $script:lastWifiTry = Get-Date
                Set-State 'Busy' "$($cfg.Ssid) agina baglaniliyor..." $false
                Connect-GsbWifi $cfg
            } else { Set-State 'Offline' 'WiFi bagli degil' }
            return
        }
        $net = Test-GsbInternet $cfg
        # GoodbyeDPI DNS'i yonlendirdiginde GSB agi "Unidentified network" gorunur: interneti yoksa GSB adayi say.
        $candidate = (Test-GsbUnidentified $ssid) -and $net.State -ne 'Online'
        if (-not (Test-GsbOnTargetSsid $cfg) -and -not (Test-GsbPortalRedirect $cfg $net) -and -not $candidate) {
            Set-State 'Other' "Baska agdasiniz ($ssid)" $false
            return
        }
        if ($net.State -eq 'Online') {
            $script:failCount = 0
            Set-State 'Online' 'Bagli, internet var'
            return
        }
        if (-not $force -and (Get-Date) -lt $script:nextLoginAt) {
            Set-State 'Offline' ("Internet yok, {0:N0} sn sonra tekrar" -f ($script:nextLoginAt - (Get-Date)).TotalSeconds) $false
            return
        }
        Set-State 'Busy' 'Portala giris yapiliyor...' $false
        $script:session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $r = Invoke-GsbLogin $cfg $script:session
        switch ($r) {
            'OK' { $script:failCount = 0; Set-State 'Online' 'Giris yapildi, internet var' }
            'BadCredentials' {
                # Hesap kilitlenmesin diye 10 dk bekle
                $script:nextLoginAt = (Get-Date).AddMinutes(10)
                Set-State 'Offline' 'TC/sifre hatali olabilir (menu > Sifreyi degistir)'
            }
            'NoCredentials' { Set-State 'Offline' 'Kayitli TC/sifre yok' }
            'DpiBlocked' {
                $script:nextLoginAt = (Get-Date).AddMinutes(2)
                Set-State 'Offline' 'GoodbyeDPI DNS engelliyor, durdurma izni yok (GSB-DpiIzin)'
            }
            'NoDns' {
                $script:failCount++
                $wait = [math]::Min(600, 30 * [math]::Pow(2, [math]::Min($script:failCount - 1, 4)))
                $script:nextLoginAt = (Get-Date).AddSeconds($wait)
                Set-State 'Offline' "GSB portali yok (GSB aginda misiniz?), $([int]$wait) sn sonra"
            }
            default {
                $script:failCount++
                $wait = [math]::Min(300, 10 * [math]::Pow(2, [math]::Min($script:failCount, 5)))
                $script:nextLoginAt = (Get-Date).AddSeconds($wait)
                Set-State 'Offline' "Giris olmadi ($r), $([int]$wait) sn sonra tekrar"
            }
        }
    } catch {
        Write-GsbLog "Tick hatasi: $($_.Exception.Message)"
    } finally { $script:busy = $false }
}

function Stop-Izleyici([bool]$logout) {
    $timer.Stop(); $flagTimer.Stop()
    if ($logout) {
        Set-State 'Busy' 'Cikis yapiliyor...' $false
        $ok = Invoke-GsbLogout $cfg $script:session
        Write-GsbLog "Portal cikisi: $ok"
        if ($cfg.DisconnectWifiOnExit) { Disconnect-GsbWifi $cfg }
        $notify.ShowBalloonTip(2000, 'GSB WiFi', 'Cikis yapildi, izleme durdu.', 'Info')
        Start-Sleep -Milliseconds 1500
    }
    [void](Restore-GsbDpiIfNeeded)
    $notify.Visible = $false
    $notify.Dispose()
    Remove-Item $GsbPidFile, $GsbStopFlag -ErrorAction SilentlyContinue
    Write-GsbLog 'Izleyici kapandi.'
    [System.Windows.Forms.Application]::Exit()
}

# ---- menu
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$statusItem = $menu.Items.Add('Durum: baslatiliyor')
$statusItem.Enabled = $false
[void]$menu.Items.Add('-')
$menu.Items.Add('Simdi baglan / giris yap').add_Click({ $script:nextLoginAt = [datetime]::MinValue; Invoke-Tick $true })
$menu.Items.Add('Gunlugu ac').add_Click({ if (Test-Path $GsbLogFile) { Start-Process notepad.exe $GsbLogFile } })
$menu.Items.Add('Teshis raporu olustur').add_Click({ Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\GSB-Teshis.ps1`"" })
$menu.Items.Add('TC / sifreyi degistir').add_Click({ if (Set-GsbCredential) { $script:nextLoginAt = [datetime]::MinValue; Invoke-Tick $true } })
[void]$menu.Items.Add('-')
$menu.Items.Add('Cikis yap (portal + WiFi kapat)').add_Click({ Stop-Izleyici $true })
$menu.Items.Add('Sadece izlemeyi durdur').add_Click({ Stop-Izleyici $false })
$notify.ContextMenuStrip = $menu
$notify.add_DoubleClick({ $script:nextLoginAt = [datetime]::MinValue; Invoke-Tick $true })

# ---- zamanlayicilar
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = [math]::Max(5, [int]$cfg.CheckIntervalSec) * 1000
$timer.add_Tick({ Invoke-Tick })

$flagTimer = New-Object System.Windows.Forms.Timer
$flagTimer.Interval = 1000
$flagTimer.add_Tick({ if (Test-Path $GsbStopFlag) { Stop-Izleyici $true } })

Write-GsbLog "Izleyici basladi (PID $PID, ag $($cfg.Ssid))."
$timer.Start(); $flagTimer.Start()
$notify.ShowBalloonTip(4000, 'GSB WiFi', 'Izleme basladi. Simge saatin yaninda (gorunmuyorsa ^ okuna tiklayin).', 'Info')
Invoke-Tick $true

$ctx = New-Object System.Windows.Forms.ApplicationContext
[System.Windows.Forms.Application]::Run($ctx)
try { $mutex.ReleaseMutex() } catch {}
