# GSB-Baglan.ps1 - GSB WiFi'ye baglanir, portala giris yapar ve baglantiyi izler.
# Baglanti koparsa / portal oturumu duserse otomatik tekrar baglanir.
# Gorev cubugu bildirim alaninda (saatin yaninda) bir simge gosterir:
#   yesil = internet var, sari = baglaniyor, kirmizi = baglanti yok, gri = baska agdasiniz
# Sag tik menusu: Simdi baglan / Diger cihazi cikar / Kota / Gunluk / Cikis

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
$script:bounceCount  = 0
$script:nextLoginAt  = [datetime]::MinValue
$script:busy         = $false
$script:lastWifiTry  = [datetime]::MinValue
$script:lastQuietQuota = [datetime]::MinValue
$script:lowQuotaWarned = $false
# Otomatik girisi durduran durum: 'BadCredentials' | 'Captcha' | $null.
# Hesap kilitlenmesin diye bu durumda sadece kullanici "Simdi baglan" derse tekrar denenir.
$script:authBlock    = $null

$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Icon = $icons.Busy
$notify.Text = 'GSB WiFi: baslatiliyor'
$notify.Visible = $true

function Set-State([string]$st, [string]$text, [bool]$balloon = $true) {
    $notify.Icon = $icons[$st]
    $t = "GSB WiFi: $text"
    $q = Format-GsbQuotaShort
    if ($st -eq 'Online' -and $q) { $t = "GSB WiFi: bagli - $q" }
    if ($t.Length -gt 63) { $t = $t.Substring(0, 63) }
    $notify.Text = $t
    $statusItem.Text = "Durum: $text"
    if ($balloon -and $script:state -ne "$st|$text") {
        $icon = if ($st -eq 'Offline') { 'Warning' } else { 'Info' }
        $notify.ShowBalloonTip(3000, 'GSB WiFi', $text, $icon)
    }
    $script:state = "$st|$text"
}

# Simge ipucu icin kisa kota: "31,2/32 GB"
function Format-GsbQuotaShort {
    $saved = Get-GsbSavedQuota
    if (-not $saved) { return '' }
    $m = Get-GsbMainPackage $saved.Packages
    if (-not $m) { return '' }
    $ci = [System.Globalization.CultureInfo]::GetCultureInfo('tr-TR')
    return ('{0}/{1} GB' -f ([math]::Round($m.RemainingMB / 1024, 1)).ToString($ci), ([math]::Round($m.TotalMB / 1024, 0)).ToString($ci))
}

function Update-QuotaUi {
    $saved = Get-GsbSavedQuota
    $txt = Format-GsbQuota $saved
    if (-not $txt) { $quotaItem.Text = 'Kota: henuz okunmadi'; return }
    $when = ''
    try { $when = ' - ' + ([datetime]$saved.Time).ToString('HH:mm') } catch {}
    $quotaItem.Text = "Kota: $txt$when"
    $m = Get-GsbMainPackage $saved.Packages
    $limit = 0.0; try { $limit = [double]$cfg.LowQuotaGB } catch {}
    if ($m -and ($m.RemainingMB / 1024) -ge $limit) { $script:lowQuotaWarned = $false }   # kota yenilendiyse tekrar uyarabilsin
    if ($m -and $limit -gt 0 -and -not $script:lowQuotaWarned -and ($m.RemainingMB / 1024) -lt $limit) {
        $script:lowQuotaWarned = $true
        $notify.ShowBalloonTip(6000, 'GSB WiFi: kota azaldi', "Ana kotanizda $([math]::Round($m.RemainingMB / 1024, 1)) GB kaldi.", 'Warning')
    }
}

function Set-KickMenu([bool]$visible) {
    $kickItem.Visible = $visible
    $kickSep.Visible = $visible
}

function Invoke-Tick([bool]$force = $false, [bool]$kick = $false) {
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
            # Internet var: sifre/CAPTCHA engeli de kalkar (kullanici tarayicidan cozmus olabilir)
            $script:failCount = 0; $script:bounceCount = 0; $script:authBlock = $null
            Set-KickMenu $false
            # GoodbyeDPI'ya dokunmadan, mumkunse 10 dk'da bir kota oku
            if (((Get-Date) - $script:lastQuietQuota).TotalMinutes -ge 10) {
                $script:lastQuietQuota = Get-Date
                if (Update-GsbQuotaQuiet $cfg $script:session) { Update-QuotaUi }
            }
            Set-State 'Online' 'Bagli, internet var'
            return
        }
        if (-not $force) {
            if ($script:authBlock -eq 'BadCredentials') { Set-State 'Offline' 'Sifre hatali: otomatik giris durdu (menu > TC/sifre)' $false; return }
            if ($script:authBlock -eq 'Captcha') { Set-State 'Offline' 'Portal CAPTCHA istiyor: tarayicidan bir kez giris yapin' $false; return }
            if ((Get-Date) -lt $script:nextLoginAt) {
                Set-State 'Offline' ("Internet yok, {0:N0} sn sonra tekrar" -f ($script:nextLoginAt - (Get-Date)).TotalSeconds) $false
                return
            }
        }
        $msg = if ($kick) { 'Diger cihaz cikariliyor ve giris yapiliyor...' } else { 'Portala giris yapiliyor...' }
        Set-State 'Busy' $msg $false
        $script:session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $r = if ($kick) { Invoke-GsbLogin $cfg $script:session -AllowKick } else { Invoke-GsbLogin $cfg $script:session }
        if ($r -ne 'LoginBounced') { $script:bounceCount = 0 }
        switch ($r) {
            'OK' {
                $script:failCount = 0; $script:authBlock = $null
                Set-KickMenu $false
                Update-QuotaUi
                Set-State 'Online' 'Giris yapildi, internet var'
            }
            'BadCredentials' {
                $script:authBlock = 'BadCredentials'
                Set-State 'Offline' 'TC/sifre hatali: otomatik giris durdu (menu > TC/sifre)'
            }
            'LoginBounced' {
                $script:bounceCount++
                if ($script:bounceCount -ge 3) {
                    $script:authBlock = 'BadCredentials'
                    Set-State 'Offline' 'Giris 3 kez geri dondu: sifre hatali olabilir, durdu'
                } else {
                    $script:nextLoginAt = (Get-Date).AddMinutes(2)
                    Set-State 'Offline' 'Giris geri dondu (portal yogun olabilir), 2 dk sonra tekrar'
                }
            }
            'Captcha' {
                $script:authBlock = 'Captcha'
                Set-State 'Offline' 'Portal CAPTCHA istiyor: tarayicidan bir kez giris yapin'
            }
            'OtherDevice' {
                $script:nextLoginAt = (Get-Date).AddMinutes(5)
                if ([string]$cfg.OtherDevicePolicy -eq 'never') {
                    Set-State 'Offline' 'Hesabiniz baska cihazda acik (5 dk sonra tekrar)'
                } else {
                    Set-KickMenu $true
                    Set-State 'Offline' 'Hesap baska cihazda acik: menu > Diger cihazi cikar'
                }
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

function Invoke-ManualConnect([bool]$kick = $false) {
    $script:nextLoginAt = [datetime]::MinValue
    $script:authBlock = $null
    $script:bounceCount = 0
    Invoke-Tick $true $kick
}

function Invoke-QuotaRefresh {
    if ($script:busy) { return }
    $script:busy = $true
    try {
        $quotaItem.Text = 'Kota: okunuyor...'
        $qs = $script:session
        $r = Invoke-GsbWithPortalDns $cfg { Update-GsbQuotaCore $cfg $qs }
        if (-not $r -or $r -is [string]) { $notify.ShowBalloonTip(3000, 'GSB WiFi', 'Kota okunamadi (portala giris yapilmis olmali).', 'Warning') }
        Update-QuotaUi
    } catch { Write-GsbLog "Kota hatasi: $($_.Exception.Message)" } finally { $script:busy = $false }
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
$quotaItem = $menu.Items.Add('Kota: henuz okunmadi')
$quotaItem.Enabled = $false
[void]$menu.Items.Add('-')
$menu.Items.Add('Simdi baglan / giris yap').add_Click({ Invoke-ManualConnect $false })
$kickItem = $menu.Items.Add('Diger cihazi cikar ve baglan')
$kickItem.add_Click({ Invoke-ManualConnect $true })
$kickSep = New-Object System.Windows.Forms.ToolStripSeparator
[void]$menu.Items.Add($kickSep)
$menu.Items.Add('Kotayi yenile').add_Click({ Invoke-QuotaRefresh })
$menu.Items.Add('Gunlugu ac').add_Click({ if (Test-Path $GsbLogFile) { Start-Process notepad.exe $GsbLogFile } })
$menu.Items.Add('Teshis raporu olustur').add_Click({ Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\GSB-Teshis.ps1`"" })
$menu.Items.Add('TC / sifreyi degistir').add_Click({ if (Set-GsbCredential) { Invoke-ManualConnect $false } })
[void]$menu.Items.Add('-')
$menu.Items.Add('Cikis yap (portal + WiFi kapat)').add_Click({ Stop-Izleyici $true })
$menu.Items.Add('Sadece izlemeyi durdur').add_Click({ Stop-Izleyici $false })
$notify.ContextMenuStrip = $menu
$notify.add_DoubleClick({ Invoke-ManualConnect $false })
Set-KickMenu $false
Update-QuotaUi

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
