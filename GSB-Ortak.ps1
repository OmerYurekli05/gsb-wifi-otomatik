# GSB-Ortak.ps1 - GSB WiFi scriptlerinin ortak fonksiyonlari.
# Diger scriptler bunu dot-source eder:  . "$PSScriptRoot\GSB-Ortak.ps1"
# Not: Windows PowerShell 5.1 uyumlu, dosya ASCII tutuldu (Turkce karakter yok).

Add-Type -AssemblyName System.Drawing

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls11 -bor [Net.SecurityProtocolType]::Tls
} catch {}

# Kullanici profili kokunde: AppData'ya bazi paketli uygulamalarin yazdiklari sanallastirilabiliyor.
$Global:GsbDir        = Join-Path $env:USERPROFILE 'GSBWifi'
$Global:GsbCredFile   = Join-Path $GsbDir 'kimlik.xml'
$Global:GsbConfigFile = Join-Path $GsbDir 'ayarlar.json'
$Global:GsbLogFile    = Join-Path $GsbDir 'gsb.log'
$Global:GsbStopFlag   = Join-Path $GsbDir 'dur.flag'
$Global:GsbPidFile    = Join-Path $GsbDir 'izleyici.pid'
$Global:GsbUA         = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36'

if (-not (Test-Path $GsbDir)) { New-Item -ItemType Directory -Path $GsbDir -Force | Out-Null }

# ---------------------------------------------------------------- ayarlar
function Get-GsbConfig {
    $cfg = [ordered]@{
        Ssid                  = 'GSBWIFI'
        PortalUrl             = 'https://wifi.gsb.gov.tr/'
        # Bos birakilirsa formdan otomatik bulunur. Otomatik bulma yanlis cikarsa elle yazin.
        LoginAction           = ''
        UserField             = ''
        PassField             = ''
        LogoutUrls            = @('https://wifi.gsb.gov.tr/logout', 'https://wifi.gsb.gov.tr/j_spring_security_logout')
        CheckIntervalSec      = 15
        DisconnectWifiOnExit  = $true
        ProbeUrl              = 'http://www.msftconnecttest.com/connecttest.txt'
        ProbeText             = 'Microsoft Connect Test'
        SkipCertCheck         = $false
        # GoodbyeDPI/zapret DNS'i 1.1.1.1'e yonlendirir; wifi.gsb.gov.tr ise sadece GSB DNS'inde var.
        # Giris sirasinda bu servisler kisa sure durdurulur, sonra tekrar baslatilir.
        PauseDpiForLogin      = $true
        DpiServicePattern     = 'goodbyedpi|zapret|winws'
        # Hesap baska cihazda acikken (portal "maksimum cihaz hakki dolu"):
        #   'ask'   = bildir, tepsi menusunden onaylarsan diger cihazi cikar (varsayilan)
        #   'auto'  = sormadan diger cihazin oturumunu sonlandir ve gir
        #   'never' = sadece bildir, asla sonlandirma
        OtherDevicePolicy     = 'ask'
        # Kalan ana kota bu degerin (GB) altina inince bir kez uyar. 0 = kapali.
        LowQuotaGB            = 2
        # Portal istekleri icin zaman asimi (sn). Yogun saatte kisa tutmak tepsiyi dondurmaz.
        PortalTimeoutSec      = 10
    }
    if (Test-Path $GsbConfigFile) {
        try {
            $user = Get-Content $GsbConfigFile -Raw | ConvertFrom-Json
            foreach ($p in $user.PSObject.Properties) { $cfg[$p.Name] = $p.Value }
        } catch { Write-GsbLog "ayarlar.json okunamadi: $($_.Exception.Message)" }
    }
    if ($cfg.SkipCertCheck) { Enable-GsbSkipCert }
    try { $Global:GsbWebTimeoutSec = [math]::Max(3, [int]$cfg.PortalTimeoutSec) } catch { $Global:GsbWebTimeoutSec = 10 }
    return [pscustomobject]$cfg
}

function Save-GsbDefaultConfig {
    if (Test-Path $GsbConfigFile) { return }
    $c = Get-GsbConfig
    $c | ConvertTo-Json | Set-Content -Path $GsbConfigFile -Encoding UTF8
}

function Enable-GsbSkipCert {
    # Sadece ayarlarda SkipCertCheck=true ise (portal sertifikasi bozuksa) kullanilir.
    if (-not ('GsbTrustAll' -as [type])) {
        Add-Type @'
using System.Net; using System.Net.Security; using System.Security.Cryptography.X509Certificates;
public static class GsbTrustAll {
  public static bool Ok(object s, X509Certificate c, X509Chain ch, SslPolicyErrors e) { return true; }
  public static void Enable() { ServicePointManager.ServerCertificateValidationCallback = Ok; }
}
'@
    }
    [GsbTrustAll]::Enable()
}

# ---------------------------------------------------------------- gunluk
function Write-GsbLog([string]$msg) {
    try {
        if ((Test-Path $GsbLogFile) -and ((Get-Item $GsbLogFile).Length -gt 1MB)) {
            Move-Item $GsbLogFile "$GsbLogFile.old" -Force
        }
        $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
        Add-Content -Path $GsbLogFile -Value $line -Encoding UTF8
    } catch {}
}

# ---------------------------------------------------------------- kimlik (DPAPI ile sifreli, sadece bu Windows kullanicisi acabilir)
function Get-GsbCredential {
    if (-not (Test-Path $GsbCredFile)) { return $null }
    try { return Import-Clixml -Path $GsbCredFile } catch { Write-GsbLog "Kimlik dosyasi acilamadi: $($_.Exception.Message)"; return $null }
}

# Gizli PowerShell'den acilan pencereler arkada kalabiliyor; bu yuzden hep en onde (TopMost) acilir.
function Show-GsbMessage([string]$text, [string]$icon = 'Information') {
    Add-Type -AssemblyName System.Windows.Forms
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; Opacity = 0; StartPosition = 'CenterScreen'; Size = '1,1' }
    $owner.Show(); $owner.Activate()
    [System.Windows.Forms.MessageBox]::Show($owner, $text, 'GSB WiFi', 'OK', $icon) | Out-Null
    $owner.Dispose()
}

function Set-GsbCredential {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $f = New-Object System.Windows.Forms.Form -Property @{
        Text = 'GSB WiFi - Giris bilgileri'; TopMost = $true; StartPosition = 'CenterScreen'
        FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; MinimizeBox = $false; ClientSize = '340,190'
        Font = New-Object System.Drawing.Font('Segoe UI', 10)
    }
    $l1 = New-Object System.Windows.Forms.Label -Property @{ Text = 'TC kimlik no'; Location = '16,14'; AutoSize = $true }
    $t1 = New-Object System.Windows.Forms.TextBox -Property @{ Location = '16,36'; Width = 308; MaxLength = 11 }
    $l2 = New-Object System.Windows.Forms.Label -Property @{ Text = 'GSB WiFi sifresi'; Location = '16,70'; AutoSize = $true }
    $t2 = New-Object System.Windows.Forms.TextBox -Property @{ Location = '16,92'; Width = 308; UseSystemPasswordChar = $true }
    $ok = New-Object System.Windows.Forms.Button -Property @{ Text = 'Kaydet'; Location = '148,140'; Width = 84; DialogResult = 'OK' }
    $no = New-Object System.Windows.Forms.Button -Property @{ Text = 'Vazgec'; Location = '240,140'; Width = 84; DialogResult = 'Cancel' }
    $f.Controls.AddRange(@($l1, $t1, $l2, $t2, $ok, $no))
    $f.AcceptButton = $ok; $f.CancelButton = $no
    $old = Get-GsbCredential
    if ($old) { $t1.Text = $old.UserName }
    $ok.add_Click({
        if ($t1.Text.Trim() -notmatch '^\d{11}$') {
            [System.Windows.Forms.MessageBox]::Show($f, 'Ust kutuya 11 haneli TC kimlik numaranizi yazin. Sifre alttaki kutuya.', 'GSB WiFi', 'OK', 'Warning') | Out-Null
            $t1.Clear(); $t1.Focus(); $f.DialogResult = 'None'
        } elseif (-not $t2.Text) {
            [System.Windows.Forms.MessageBox]::Show($f, 'Sifre bos olamaz.', 'GSB WiFi', 'OK', 'Warning') | Out-Null
            $t2.Focus(); $f.DialogResult = 'None'
        }
    })
    $f.add_Shown({ $f.Activate(); $t1.Focus() })
    $res = $f.ShowDialog()
    $user = $t1.Text.Trim(); $pass = $t2.Text
    $f.Dispose()
    if ($res -ne 'OK' -or -not $user -or -not $pass) { return $false }
    $c = New-Object System.Management.Automation.PSCredential($user, (ConvertTo-SecureString $pass -AsPlainText -Force))
    $c | Export-Clixml -Path $GsbCredFile
    if ($user -notmatch '^\d{11}$') { Write-GsbLog 'Uyari: kullanici adi 11 haneli TC degil.' }
    Write-GsbLog 'Kimlik kaydedildi.'
    return $true
}

# ---------------------------------------------------------------- WiFi durumu
function Get-GsbWifiAdapter {
    Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
        $_.PhysicalMediaType -match '802\.11' -or $_.NdisPhysicalMedium -eq 9 -or $_.InterfaceDescription -match 'Wi-?Fi|Wireless'
    } | Select-Object -First 1
}

# Gercek WiFi adi (SSID). Windows 11'de "Masaustu uygulamalarinin konuma erismesine izin ver"
# kapaliysa okunamaz; o zaman $null doner ve ag profili adina dusulur.
function Get-GsbWlanSsid {
    try { $o = & netsh wlan show interfaces 2>$null | Out-String } catch { return $null }
    if ($o -match '(?m)^\s*SSID\s*:\s*(.+?)\s*$') { return $Matches[1] }
    return $null
}

function Get-GsbCurrentSsid {
    $ad = Get-GsbWifiAdapter
    if (-not $ad -or $ad.Status -ne 'Up') { return $null }
    $real = Get-GsbWlanSsid
    if ($real) { return $real }
    $p = Get-NetConnectionProfile -InterfaceIndex $ad.ifIndex -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($p) { return $p.Name }
    return ''   # bagli ama profil henuz olusmadi
}

function Test-GsbOnTargetSsid($cfg) {
    $s = Get-GsbCurrentSsid
    if ($null -eq $s) { return $false }
    # Windows bazen agi "GSBWIFI 2" gibi adlandirir
    return ($s -eq '' -or $s -like "$($cfg.Ssid)*")
}

# Windows agi taniyamadiysa (DNS calismiyorsa olur) adi "Unidentified network" / "Tanimlanamayan ag" olur.
function Test-GsbUnidentified([string]$ssid) {
    return ($ssid -match '(?i)^(Unidentified network|Tan\S*mlanamayan a\S*|Identifying\S*|Tan\S*mlan\S*yor\S*)$')
}

# ---------------------------------------------------------------- GoodbyeDPI / zapret
function Get-GsbDpiServices($cfg) {
    if (-not $cfg.PauseDpiForLogin) { return @() }
    @(Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $cfg.DpiServicePattern -and $_.Status -eq 'Running' })
}

# Emniyet dosyasi: durdurulan servisler buraya yazilir; geri acilinca silinir.
# Script cokerse/bilgisayar kapanirsa bir sonraki calismada Restore-GsbDpiIfNeeded geri acar.
$Global:GsbDpiStateFile = Join-Path $GsbDir 'dpi-durduruldu.txt'

# Calisan DPI servislerini durdurur, durdurabildiklerinin adlarini dondurur.
function Suspend-GsbDpi($cfg) {
    $stopped = @()
    foreach ($s in Get-GsbDpiServices $cfg) {
        try {
            Add-Content -Path $GsbDpiStateFile -Value $s.Name -Encoding ASCII
            Stop-Service -Name $s.Name -Force -ErrorAction Stop
            $stopped += $s.Name
            Write-GsbLog "Giris icin $($s.Name) durduruldu."
        } catch {
            Write-GsbLog "$($s.Name) durdurulamadi (izin yok?): $($_.Exception.Message). Baslat menusu > GSB GoodbyeDPI Izni."
        }
    }
    if (-not $stopped) { Remove-Item $GsbDpiStateFile -ErrorAction SilentlyContinue }
    if ($stopped) {
        Start-Sleep -Seconds 2
        try { Clear-DnsClientCache -ErrorAction Stop } catch {}
    }
    return $stopped
}

function Resume-GsbDpi($names) {
    $allOk = $true
    foreach ($n in ($names | Select-Object -Unique)) {
        $ok = $false
        for ($try = 1; $try -le 3 -and -not $ok; $try++) {
            try {
                Start-Service -Name $n -ErrorAction Stop
                $ok = ((Get-Service -Name $n).Status -eq 'Running')
            } catch { Start-Sleep -Seconds 2 }
        }
        if ($ok) { Write-GsbLog "$n tekrar baslatildi." }
        else { $allOk = $false; Write-GsbLog "UYARI: $n tekrar baslatilamadi! Elle acin ya da GSB-GeriAl calistirin." }
    }
    if ($allOk) { Remove-Item $GsbDpiStateFile -ErrorAction SilentlyContinue }
    return $allOk
}

# Daha once durdurulup acilmamis servis varsa (cokme vb.) geri acar.
function Restore-GsbDpiIfNeeded {
    if (-not (Test-Path $GsbDpiStateFile)) { return $true }
    $names = @(Get-Content $GsbDpiStateFile -ErrorAction SilentlyContinue | Where-Object { $_ })
    $toStart = @($names | Where-Object { (Get-Service -Name $_ -ErrorAction SilentlyContinue).Status -ne 'Running' })
    if (-not $toStart) { Remove-Item $GsbDpiStateFile -ErrorAction SilentlyContinue; return $true }
    Write-GsbLog "Emniyet: acik kalmasi gereken $($toStart -join ', ') kapali bulundu, aciliyor."
    return (Resume-GsbDpi $toStart)
}

# Bu agda GSB portali var mi? Agin kendi DNS sunucusuna TCP ile sorar (GoodbyeDPI sadece UDP DNS'i
# yonlendirdigi icin bu sorgu ona takilmaz). Donus: 'Yes' | 'No' (ad yok = GSB degil) | 'Unknown'
function Test-GsbNetworkHasPortal($cfg) {
    $ad = Get-GsbWifiAdapter
    if (-not $ad) { return 'Unknown' }
    $servers = @((Get-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses)
    $hostName = ([Uri]$cfg.PortalUrl).Host
    $sawNo = $false
    foreach ($s in $servers) {
        try {
            $r = Resolve-DnsName $hostName -Server $s -TcpOnly -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop
            if ($r | Where-Object { $_.Type -in @('A', 'AAAA', 'CNAME') }) { return 'Yes' }
        } catch {
            # 9003 = DNS_ERROR_RCODE_NAME_ERROR (ad yok)
            if ($_.Exception.NativeErrorCode -eq 9003) { $sawNo = $true }
        }
    }
    if ($sawNo) { return 'No' }
    return 'Unknown'
}

function Test-GsbPortalDns($cfg) {
    try { [void][System.Net.Dns]::GetHostAddresses(([Uri]$cfg.PortalUrl).Host); return $true } catch { return $false }
}

function Connect-GsbWifi($cfg) {
    $out = & netsh wlan connect name="$($cfg.Ssid)" 2>&1 | Out-String
    Write-GsbLog "netsh wlan connect: $($out.Trim())"
}

function Disconnect-GsbWifi($cfg) {
    # Sadece GSB agindaysak kes; ev/telefon WiFi'sini kesmeyelim.
    if ($cfg -and -not (Test-GsbOnTargetSsid $cfg)) { Write-GsbLog 'WiFi kesilmedi: GSB aginda degilsiniz.'; return }
    $out = & netsh wlan disconnect 2>&1 | Out-String
    Write-GsbLog "netsh wlan disconnect: $($out.Trim())"
}

# ---------------------------------------------------------------- internet testi
# Donus: @{ State = 'Online' | 'Captive' | 'NoNet'; Location = <yonlendirme adresi> }
function Test-GsbInternet($cfg) {
    $res = @{ State = 'NoNet'; Location = $null }
    try {
        $req = [System.Net.HttpWebRequest]::Create($cfg.ProbeUrl)
        $req.AllowAutoRedirect = $false
        $req.Timeout = 6000
        $req.ReadWriteTimeout = 6000
        $req.UserAgent = $GsbUA
        $req.Headers.Add('Cache-Control', 'no-cache')
        $resp = $req.GetResponse()
    } catch [System.Net.WebException] {
        $resp = $_.Exception.Response
        if (-not $resp) { return $res }
    } catch { return $res }
    try {
        $code = [int]$resp.StatusCode
        $body = ''
        try { $sr = New-Object IO.StreamReader($resp.GetResponseStream()); $body = $sr.ReadToEnd(); $sr.Close() } catch {}
        if ($code -eq 200 -and $body.Trim() -eq $cfg.ProbeText) { $res.State = 'Online' }
        else {
            $res.State = 'Captive'
            $loc = $resp.Headers['Location']
            if (-not $loc -and $body -match '(?i)(?:url=|location(?:\.href)?\s*=\s*)[''"]?(https?://[^''" >]+)') { $loc = $Matches[1] }
            $res.Location = $loc
        }
    } finally { $resp.Close() }
    return $res
}

# ---------------------------------------------------------------- HTML form ayristirma
function Get-GsbAttrs([string]$tag) {
    $h = @{}
    foreach ($m in [regex]::Matches($tag, '(?is)([\w:\-\.]+)\s*=\s*(?:"([^"]*)"|''([^'']*)''|([^\s>]+))')) {
        $v = if ($m.Groups[2].Success) { $m.Groups[2].Value } elseif ($m.Groups[3].Success) { $m.Groups[3].Value } else { $m.Groups[4].Value }
        $h[$m.Groups[1].Value.ToLower()] = [System.Net.WebUtility]::HtmlDecode($v)
    }
    return $h
}

# Sayfadaki tum formlari dondurur: Action, Method, Inputs (Name, Type, Value), Html
function Get-GsbForms([string]$html, [string]$baseUrl) {
    $forms = @()
    foreach ($fm in [regex]::Matches($html, '(?is)<form\b([^>]*)>(.*?)</form>')) {
        $fa = Get-GsbAttrs $fm.Groups[1].Value
        $action = if ($fa['action']) { $fa['action'] } else { $baseUrl }
        try { $action = ([Uri]::new([Uri]$baseUrl, $action)).AbsoluteUri } catch {}
        $inputs = @()
        foreach ($im in [regex]::Matches($fm.Groups[2].Value, '(?is)<input\b([^>]*)>|<button\b([^>]*)>(.*?)</button>')) {
            $isButton = $im.Groups[2].Success
            $a = Get-GsbAttrs $(if ($isButton) { $im.Groups[2].Value } else { $im.Groups[1].Value })
            $type = if ($a['type']) { $a['type'].ToLower() } elseif ($isButton) { 'submit' } else { 'text' }
            $inner = [System.Net.WebUtility]::HtmlDecode(($im.Groups[3].Value -replace '<[^>]+>', '')).Trim()
            $label = if ($isButton -and $inner) { $inner } elseif ($a['value']) { $a['value'] } else { $inner }
            $inputs += [pscustomobject]@{ Name = $a['name']; Type = $type; Value = $a['value']; Label = $label; Id = $a['id'] }
        }
        $forms += [pscustomobject]@{
            Action = $action
            Method = if ($fa['method']) { $fa['method'].ToUpper() } else { 'GET' }
            Inputs = $inputs
            Html   = $fm.Groups[2].Value
        }
    }
    return $forms
}

# Giris formunu bul ve gonderilecek alanlari hazirla
function Get-GsbLoginPlan($forms, $cfg, [string]$user, [string]$pass) {
    $form = $forms | Where-Object { $_.Inputs | Where-Object { $_.Type -eq 'password' } } | Select-Object -First 1
    if (-not $form) { return $null }
    $passField = if ($cfg.PassField) { $cfg.PassField } else { ($form.Inputs | Where-Object { $_.Type -eq 'password' } | Select-Object -First 1).Name }
    $userField = $cfg.UserField
    if (-not $userField) {
        $u = $form.Inputs | Where-Object { $_.Name -and $_.Type -in @('text', 'email', 'tel', 'number') } | Select-Object -First 1
        if ($u) { $userField = $u.Name }
    }
    if (-not $userField -or -not $passField) { return $null }
    $body = [ordered]@{}
    foreach ($i in $form.Inputs) {
        if (-not $i.Name) { continue }
        if ($i.Type -in @('hidden')) { $body[$i.Name] = [string]$i.Value }
        if ($i.Type -eq 'checkbox' -and $i.Name -match '(?i)remember|hatirla') { $body[$i.Name] = if ($i.Value) { $i.Value } else { 'on' } }
    }
    $submit = $form.Inputs | Where-Object { $_.Type -in @('submit', 'image') -and $_.Name } | Select-Object -First 1
    if ($submit) { $body[$submit.Name] = [string]$submit.Value }
    $body[$userField] = $user
    $body[$passField] = $pass
    $action = if ($cfg.LoginAction) { $cfg.LoginAction } else { $form.Action }
    return [pscustomobject]@{ Action = $action; Method = $form.Method; Body = $body; UserField = $userField; PassField = $passField }
}

# Cikis formunu/butonunu bul
# Cikis butonu etiketleri (GSB portali: EN 'End Session', TR 'Oturumu Sonlandir' vb.). ASCII tutuldu.
$Global:GsbLogoutRx = '(?i)logout|log\s*out|end\s*session|sign\s*out|sonland|oturumu\s*kapat|[c\u00e7][i\u0131]k[i\u0131][s\u015f]|&#231;&#305;k&#305;&#351;|&#xe7;&#x131;k&#x131;&#x15f;'

function Get-GsbLogoutPlan($forms) {
    $rx = $GsbLogoutRx
    foreach ($f in $forms) {
        $btn = $f.Inputs | Where-Object { $_.Type -in @('submit', 'button', 'image') -and (($_.Label -match $rx) -or ($_.Name -match $rx)) } | Select-Object -First 1
        if (-not $btn -and $f.Action -notmatch $rx) { continue }
        $body = [ordered]@{}
        foreach ($i in $f.Inputs) { if ($i.Name -and $i.Type -eq 'hidden') { $body[$i.Name] = [string]$i.Value } }
        if ($btn -and $btn.Name) { $body[$btn.Name] = if ($btn.Value) { [string]$btn.Value } else { [string]$btn.Name } }
        return [pscustomobject]@{ Action = $f.Action; Method = if ($f.Method) { $f.Method } else { 'POST' }; Body = $body; Button = $(if ($btn) { $btn.Name } else { $null }); FormId = ($f.Inputs | Where-Object { $_.Type -eq 'hidden' -and $_.Name -eq $_.Value } | Select-Object -First 1).Name }
    }
    return $null
}

# ---------------------------------------------------------------- portal islemleri
$Global:GsbWebTimeoutSec = 10
function Invoke-GsbWeb($uri, $session, $method = 'GET', $body = $null, $headers = $null) {
    $p = @{ Uri = $uri; WebSession = $session; UseBasicParsing = $true; TimeoutSec = $GsbWebTimeoutSec; UserAgent = $GsbUA; Method = $method; ErrorAction = 'Stop' }
    if ($body) { $p.Body = $body; $p.ContentType = 'application/x-www-form-urlencoded' }
    if ($headers) { $p.Headers = $headers }
    return Invoke-WebRequest @p
}

# Portal adi cozulemiyorsa DPI servislerini kisa sure durdurup islemi yapar, sonra geri baslatir.
function Invoke-GsbWithPortalDns($cfg, [scriptblock]$action) {
    $paused = @()
    try {
        if (-not (Test-GsbPortalDns $cfg)) {
            $has = Test-GsbNetworkHasPortal $cfg
            if ($has -eq 'No') {
                Write-GsbLog 'Bu agin DNS sunucusunda GSB portali yok: GSB agi degil, GoodbyeDPI''a dokunulmadi.'
                return 'NoDns'
            }
            if (Get-GsbDpiServices $cfg) {
                $paused = @(Suspend-GsbDpi $cfg)
                if (-not $paused) { return 'DpiBlocked' }
            }
            if (-not (Test-GsbPortalDns $cfg)) {
                Write-GsbLog "Portal adi ($(([Uri]$cfg.PortalUrl).Host)) cozulemiyor: DNS calismiyor ya da GSB aginda degilsiniz."
                return 'NoDns'
            }
        }
        return (& $action)
    } finally {
        if ($paused) { [void](Resume-GsbDpi $paused) }
    }
}

# ---------------------------------------------------------------- portal sayfa turleri
# Portal isaret metinleri; ASCII tutmak icin Turkce harfler \u kacisli.
$Global:GsbRx = @{
    MaxDevice = 'maksimum\s*cihaz\s*hakk[i\u0131]\s*dolu|maksimum\s*giri[s\u015f]\s*say[i\u0131]s[i\u0131]na\s*ula[s\u015f]t[i\u0131]n[i\u0131]z|maximum\s*(device|login)\s*(limit|count|reached|hakk)?|maximum\s*number\s*of\s*(devices|logins|sessions)|maksimumcihazhakkidolu'
    MaxDeviceUrl = 'maksimumcihaz|maxdevice'
    Captcha   = 'captcha|recaptcha|do[g\u011f]rulama\s*kodu|g[u\u00fc]venlik\s*kodu|tek\s*kullan[i\u0131]ml[i\u0131]k\s*[s\u015f]ifre'
    BadCred   = 'kullan[i\u0131]c[i\u0131]\s*ad[i\u0131]\s*veya\s*[s\u015f]ifre\s*hatal[i\u0131]|invalid\s*username\s*or\s*password|bad\s*credentials|hatal[i\u0131]\s*[s\u015f]ifre|kimlik\s*do[g\u011f]rulama\s*ba[s\u015f]ar[i\u0131]s[i\u0131]z|login_error'
    BadCredUrl = '[?&/](error|fail|hata|denied)'
    LoggedIn  = 'id\s*=\s*["''](mainPanel:kota|servisUpdateForm)["'']'
    KickButton = 'sonland|durdur|end\s*session|terminate|disconnect'
}
$Global:GsbRxOpt = [System.Text.RegularExpressions.RegexOptions]'IgnoreCase, CultureInvariant'

function Test-GsbRx([string]$text, [string]$key) {
    if (-not $text) { return $false }
    return [regex]::IsMatch($text, $GsbRx[$key], $GsbRxOpt)
}

# Script/style/head bolumleri cikarilmis HTML (login.html'de kullanilmayan bir captcha scripti var).
function Get-GsbBodyHtml([string]$html) {
    return [regex]::Replace([string]$html, '(?is)<script\b.*?</script>|<style\b.*?</style>|<head\b.*?</head>', ' ')
}

# Sayfa turu: 'MaxDevice' | 'Captcha' | 'BadCredentials' | 'LoggedIn' | 'LoginForm' | 'Unknown'
# -AfterPost: hatali sifre isaretleri sadece giris POST'unun yanitinda aranir.
function Get-GsbPageKind([string]$html, [string]$url, [switch]$AfterPost) {
    $body = Get-GsbBodyHtml $html
    $text = [System.Net.WebUtility]::HtmlDecode(([regex]::Replace($body, '<[^>]+>', ' ')))
    $path = ''
    try { $u = [Uri]$url; $path = $u.AbsolutePath + $u.Query } catch {}
    if (Test-GsbRx $path 'MaxDeviceUrl') { return 'MaxDevice' }
    # Giris yapilmis sayfa once: yardim/altbilgi metni yanlislikla MaxDevice/Captcha sayilmasin
    # (yanlis MaxDevice, "diger cihazi cikar" ile kendi oturumunu kapatabilirdi).
    if (Test-GsbRx $html 'LoggedIn') { return 'LoggedIn' }
    if (Test-GsbRx $text 'MaxDevice') { return 'MaxDevice' }
    if (Test-GsbRx $body 'Captcha') { return 'Captcha' }
    if ($AfterPost -and ((Test-GsbRx $text 'BadCred') -or (Test-GsbRx $path 'BadCredUrl'))) { return 'BadCredentials' }
    if ([regex]::IsMatch($body, '(?is)<input\b[^>]*type\s*=\s*["'']?password')) { return 'LoginForm' }
    return 'Unknown'
}

# ---------------------------------------------------------------- baska cihaz bagli: diger oturumu sonlandir
# "maksimumCihazHakkiDolu" sayfasindaki Sonlandir butonunu PrimeFaces ajax ile gonderir.
function Invoke-GsbKickOtherDevice($cfg, $session, [string]$html, [string]$pageUrl) {
    $forms = @(Get-GsbForms $html $pageUrl | Where-Object { $_.Action -notmatch '(?i)locale' -and $_.Html -notmatch '(?i)localeChangeForm' })
    $form = $null; $btn = $null
    foreach ($f in $forms) {
        $b = $f.Inputs | Where-Object { $_.Type -in @('submit', 'button') -and ((Test-GsbRx $_.Label 'KickButton') -or (Test-GsbRx $_.Name 'KickButton')) } | Select-Object -First 1
        if ($b) { $form = $f; $btn = $b; break }
    }
    if (-not $form) {
        $form = $forms | Where-Object { Test-GsbRx $_.Action 'MaxDeviceUrl' } | Select-Object -First 1
        if ($form) { $btn = $form.Inputs | Where-Object { $_.Type -in @('submit', 'button') } | Select-Object -First 1 }
    }
    if (-not $form -or -not $btn) { Write-GsbLog 'Baska cihaz sayfasinda sonlandirma butonu bulunamadi.'; return $false }
    if (-not (Test-GsbTrustedUrl $cfg $form.Action)) { Write-GsbLog "GUVENLIK: Sonlandirma formu portal disi adrese gidiyor ($($form.Action)), gonderilmedi."; return $false }
    $source = if ($btn.Id) { $btn.Id } else { $btn.Name }
    $param = if ($btn.Name) { $btn.Name } else { $btn.Id }
    if (-not $source) { Write-GsbLog 'Sonlandirma butonunun kimligi yok.'; return $false }
    $body = [ordered]@{}
    foreach ($i in $form.Inputs) { if ($i.Name -and $i.Type -eq 'hidden') { $body[$i.Name] = [string]$i.Value } }
    $body['javax.faces.partial.ajax'] = 'true'
    $body['javax.faces.partial.execute'] = '@all'
    $body['javax.faces.partial.render'] = '@all'
    $body['javax.faces.source'] = $source
    $body[$param] = $param
    $origin = 'https://' + ([Uri]$cfg.PortalUrl).Host
    $headers = @{ 'Faces-Request' = 'partial/ajax'; 'X-Requested-With' = 'XMLHttpRequest'; 'Accept' = 'application/xml, text/xml, */*; q=0.01'; 'Referer' = $pageUrl; 'Origin' = $origin }
    try {
        Write-GsbLog "Diger cihazin oturumu sonlandiriliyor ($source)."
        $r = Invoke-GsbWeb $form.Action $session 'POST' $body $headers
        $content = [string]$r.Content
        $m = [regex]::Match($content, '(?i)<redirect\s+url="([^"]+)"')
        if ($m.Success) {
            $red = ([Uri]::new([Uri]$form.Action, [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value))).AbsoluteUri
            if (Test-GsbTrustedUrl $cfg $red) { try { Invoke-GsbWeb $red $session | Out-Null } catch {} }
            return $true
        }
        if ([int]$r.StatusCode -lt 400 -and $content -notmatch '(?i)<error') { return $true }
        Write-GsbLog "Sonlandirma reddedildi (HTTP $([int]$r.StatusCode))."
        return $false
    } catch {
        Write-GsbLog "Sonlandirma hatasi: $($_.Exception.Message)"
        return $false
    }
}

# ---------------------------------------------------------------- kota
# "1.234,5" / "1,234.5" / "5112.47" / "5120,0" -> double
function ConvertTo-GsbNumber([string]$s) {
    $t = ([string]$s -replace '[^\d\.,\-]', '')
    if (-not $t) { return $null }
    $lastDot = $t.LastIndexOf('.'); $lastComma = $t.LastIndexOf(',')
    if ($lastDot -ge 0 -and $lastComma -ge 0) {
        if ($lastComma -gt $lastDot) { $t = $t.Replace('.', '').Replace(',', '.') } else { $t = $t.Replace(',', '') }
    } elseif ($lastComma -ge 0) {
        if ($t -match '^\-?\d{1,3}(,\d{3})+$') { $t = $t.Replace(',', '') } else { $t = $t.Replace(',', '.') }
    } elseif ($lastDot -ge 0) {
        if ($t -match '^\-?\d{1,3}(\.\d{3}){2,}$') { $t = $t.Replace('.', '') }
    }
    $v = 0.0
    if ([double]::TryParse($t, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return $null
}

# Giris yapilmis portal sayfasindan paketleri okur. Ad/TC gibi kisisel bilgi OKUNMAZ.
# Donus: paket listesi (Type, TotalMB, RemainingMB, EndDate, RemainingTime) ya da bos.
function Get-GsbQuotaFromHtml([string]$html) {
    $cells = @([regex]::Matches((Get-GsbBodyHtml $html), '(?is)<td\b[^>]*>(.*?)</td>') | ForEach-Object {
            ([System.Net.WebUtility]::HtmlDecode(($_.Groups[1].Value -replace '<[^>]+>', ' ')) -replace '\s+', ' ').Trim()
        })
    $pk = @(); $cur = $null
    for ($i = 0; $i -lt $cells.Count; $i++) {
        $label = ($cells[$i] -replace '\s*:\s*$', '').Trim()
        $val = if ($i + 1 -lt $cells.Count) { $cells[$i + 1] } else { '' }
        $o = $GsbRxOpt
        if ([regex]::IsMatch($label, '^(package\s*type|paket\s*tipi)$', $o)) {
            if ($cur) { $pk += [pscustomobject]$cur }
            $cur = [ordered]@{ Type = $val; TotalMB = $null; RemainingMB = $null; EndDate = ''; RemainingTime = '' }
        } elseif ($cur) {
            if ([regex]::IsMatch($label, '^(total\s*quota|toplam\s*kota)(\s*\(mb\))?$', $o)) { $cur.TotalMB = ConvertTo-GsbNumber $val }
            elseif ([regex]::IsMatch($label, '^(total\s*remaining\s*quota|remaining\s*quota|toplam\s*kalan\s*kota|kalan\s*kota)(\s*\(mb\))?$', $o)) { $cur.RemainingMB = ConvertTo-GsbNumber $val }
            elseif ([regex]::IsMatch($label, '^(expiration\s*date|end\s*date|sona\s*erme\s*tarihi|biti[s\u015f]\s*tarihi)$', $o)) { $cur.EndDate = $val }
            elseif ([regex]::IsMatch($label, '^(remaining\s*quota\s*time|remaining\s*time|kalan\s*kota\s*zaman[i\u0131])$', $o)) { $cur.RemainingTime = $val }
        }
    }
    if ($cur) { $pk += [pscustomobject]$cur }
    return @($pk | Where-Object { $null -ne $_.TotalMB -and $null -ne $_.RemainingMB })
}

# Ana paket: "Total/Toplam/Genel" adli olan, yoksa en buyuk paket.
function Get-GsbMainPackage($packages) {
    $p = @($packages)
    if (-not $p) { return $null }
    $main = $p | Where-Object { [regex]::IsMatch([string]$_.Type, '^(total|toplam|genel|genel\s*kota|ana\s*paket)$', $GsbRxOpt) } | Select-Object -First 1
    if ($main) { return $main }
    return ($p | Sort-Object TotalMB -Descending | Select-Object -First 1)
}

$Global:GsbQuotaFile = Join-Path $GsbDir 'kota.json'
function Save-GsbQuota($packages) {
    $p = @($packages)
    if (-not $p) { return }
    try {
        [pscustomobject]@{ Time = (Get-Date).ToString('s'); Packages = $p } | ConvertTo-Json -Depth 4 | Set-Content -Path $GsbQuotaFile -Encoding UTF8
    } catch {}
}
function Get-GsbSavedQuota {
    if (-not (Test-Path $GsbQuotaFile)) { return $null }
    try { return (Get-Content $GsbQuotaFile -Raw | ConvertFrom-Json) } catch { return $null }
}

# Kisa ozet: "Kalan 31,2 / 32 GB (bitis 31.12.2026)"
function Format-GsbQuota($saved) {
    if (-not $saved) { return '' }
    $m = Get-GsbMainPackage $saved.Packages
    if (-not $m) { return '' }
    $ci = [System.Globalization.CultureInfo]::GetCultureInfo('tr-TR')
    $s = 'Kalan {0} / {1} GB' -f ([math]::Round($m.RemainingMB / 1024, 1)).ToString($ci), ([math]::Round($m.TotalMB / 1024, 1)).ToString($ci)
    if ($m.EndDate) { $s += " (bitis $($m.EndDate))" }
    return $s
}

# Portal sayfasini okuyup kotayi kaydeder (DNS hazir olmali). Donus: paketler ya da $null.
function Update-GsbQuotaCore($cfg, $session) {
    if (-not $session) { $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession }
    try {
        $r = Invoke-GsbWeb $cfg.PortalUrl $session
        if (-not (Test-GsbTrustedUrl $cfg $r.BaseResponse.ResponseUri.AbsoluteUri)) { return $null }
        if ((Get-GsbPageKind $r.Content $r.BaseResponse.ResponseUri.AbsoluteUri) -ne 'LoggedIn') { return $null }
        $p = Get-GsbQuotaFromHtml $r.Content
        if ($p) { Save-GsbQuota $p; Write-GsbLog ("Kota guncellendi: " + (Format-GsbQuota (Get-GsbSavedQuota))) }
        return $p
    } catch { Write-GsbLog "Kota okunamadi: $($_.Exception.Message)"; return $null }
}

# GoodbyeDPI'ya dokunmadan kota: sadece portal adi zaten cozulebiliyorsa.
function Update-GsbQuotaQuiet($cfg, $session = $null) {
    if (-not (Test-GsbPortalDns $cfg)) { return $null }
    return (Update-GsbQuotaCore $cfg $session)
}

# Donus: 'OK' | 'BadCredentials' | 'LoginBounced' | 'Captcha' | 'OtherDevice' | 'NoForm' | 'Error'
#        | 'NoCredentials' | 'NoDns' | 'DpiBlocked'
# -AllowKick: hesap baska cihazda aciksa (ayar ne olursa olsun) diger oturumu sonlandir.
function Invoke-GsbLogin($cfg, $session, [switch]$AllowKick) {
    if (-not (Get-GsbCredential)) { Write-GsbLog 'Kayitli kimlik yok.'; return 'NoCredentials' }
    if ((Test-GsbInternet $cfg).State -eq 'Online') { return 'OK' }
    $kick = [bool]$AllowKick -or ([string]$cfg.OtherDevicePolicy -eq 'auto')
    return (Invoke-GsbWithPortalDns $cfg { Invoke-GsbLoginCore $cfg $session $kick })
}

# Guvenlik: TC/sifre SADECE https ve portal adresiyle (PortalUrl'deki host) birebir ayni adrese gider.
# Sahte bir "GSBWIFI" agi kendi sitesine yonlendirse bile bilgiler oraya gonderilmez.
function Test-GsbTrustedUrl($cfg, [string]$url) {
    try {
        $u = [Uri]$url; $p = [Uri]$cfg.PortalUrl
        return ($u.Scheme -eq 'https' -and $u.Host -ieq $p.Host)
    } catch { return $false }
}

# Giris sayfasini acar, guvenlik kontrollerinden gecirir. Donus: @{ Kind; Url; Content; Forms } ya da hata dizesi.
function Open-GsbLoginPage($cfg, $session, [string]$start) {
    $r = Invoke-GsbWeb $start $session
    $baseUrl = if ($r.BaseResponse.ResponseUri) { $r.BaseResponse.ResponseUri.AbsoluteUri } else { $start }
    $kind = Get-GsbPageKind $r.Content $baseUrl
    if ($kind -in @('Unknown') -and $start -ne $cfg.PortalUrl) {
        $r = Invoke-GsbWeb $cfg.PortalUrl $session
        $baseUrl = $r.BaseResponse.ResponseUri.AbsoluteUri
        $kind = Get-GsbPageKind $r.Content $baseUrl
    }
    if (-not (Test-GsbTrustedUrl $cfg $baseUrl)) {
        Write-GsbLog "GUVENLIK: Giris sayfasi portal disi bir adrese yonlendi ($(([Uri]$baseUrl).Host)). TC/sifre gonderilmedi."
        return 'Error'
    }
    return [pscustomobject]@{ Kind = $kind; Url = $baseUrl; Content = [string]$r.Content; Forms = @(Get-GsbForms $r.Content $baseUrl) }
}

function Invoke-GsbLoginCore($cfg, $session, [bool]$allowKick = $false) {
    $cred = Get-GsbCredential
    if (-not $cred) { Write-GsbLog 'Kayitli kimlik yok. GSB-Kurulum.ps1 calistirin.'; return 'NoCredentials' }
    $probe = Test-GsbInternet $cfg
    if ($probe.State -eq 'Online') { return 'OK' }
    $start = $cfg.PortalUrl
    if ($probe.Location -and (Test-GsbTrustedUrl $cfg $probe.Location)) { $start = $probe.Location }
    elseif ($probe.Location) { Write-GsbLog "Yonlendirme portal disi bir adrese gidiyor, kullanilmadi: $(([Uri]$probe.Location).Host)" }
    try {
        $kicks = 0
        :attempts for ($attempt = 1; $attempt -le 3; $attempt++) {
            $page = Open-GsbLoginPage $cfg $session $start
            if ($page -is [string]) { return $page }
            switch ($page.Kind) {
                'LoggedIn' { Write-GsbLog 'Portal oturumu zaten acik.'; [void](Update-GsbQuotaFromPage $page); return 'OK' }
                'Captcha'  { Write-GsbLog 'Portal guvenlik dogrulamasi (CAPTCHA) istiyor: TC/sifre gonderilmedi. Tarayicidan bir kez giris yapin.'; return 'Captcha' }
                'MaxDevice' {
                    $res = Resolve-GsbMaxDevice $cfg $session $page $allowKick ([ref]$kicks)
                    if ($res -ne 'Kicked') { return $res }
                    $start = $cfg.PortalUrl; continue attempts
                }
            }
            $plan = Get-GsbLoginPlan $page.Forms $cfg 'X' 'X'
            if (-not $plan) {
                Write-GsbLog "Giris formu bulunamadi ($($page.Url)). GSB-Teshis.ps1 ile sayfayi inceleyin."
                return 'NoForm'
            }
            if (-not (Test-GsbTrustedUrl $cfg $plan.Action)) {
                Write-GsbLog "GUVENLIK: Giris formu portal disi bir adrese gonderiyor ($(([Uri]$plan.Action).Host)). TC/sifre gonderilmedi."
                return 'Error'
            }
            $plan = Get-GsbLoginPlan $page.Forms $cfg $cred.UserName $cred.GetNetworkCredential().Password
            Write-GsbLog "Giris deneniyor: $($plan.Method) $($plan.Action) alanlar=[$($plan.UserField), $($plan.PassField)]"
            $r2 = Invoke-GsbWeb $plan.Action $session 'POST' $plan.Body
            $plan = $null
            $url2 = if ($r2.BaseResponse.ResponseUri) { $r2.BaseResponse.ResponseUri.AbsoluteUri } else { $cfg.PortalUrl }
            $kind2 = Get-GsbPageKind $r2.Content $url2 -AfterPost
            switch ($kind2) {
                'MaxDevice' {
                    if (-not (Test-GsbTrustedUrl $cfg $url2)) { Write-GsbLog 'GUVENLIK: Baska cihaz sayfasi portal disinda, islem yapilmadi.'; return 'Error' }
                    $p2 = [pscustomobject]@{ Kind = $kind2; Url = $url2; Content = [string]$r2.Content; Forms = @(Get-GsbForms $r2.Content $url2) }
                    $res = Resolve-GsbMaxDevice $cfg $session $p2 $allowKick ([ref]$kicks)
                    if ($res -ne 'Kicked') { return $res }
                    $start = $cfg.PortalUrl; continue attempts
                }
                'Captcha' { Write-GsbLog 'Giristen sonra CAPTCHA istendi. Tarayicidan bir kez giris yapin.'; return 'Captcha' }
                'BadCredentials' { Write-GsbLog 'Portal: TC kimlik no veya sifre hatali.'; return 'BadCredentials' }
            }
            Start-Sleep -Seconds 2
            if ($kind2 -eq 'LoggedIn' -or (Test-GsbInternet $cfg).State -eq 'Online') {
                $msg = if ($kicks -gt 0) { 'Diger cihaz cikarildi ve giris yapildi.' } else { 'Giris basarili.' }
                Write-GsbLog $msg
                if ($kind2 -eq 'LoggedIn' -and (Test-GsbTrustedUrl $cfg $url2)) { [void](Update-GsbQuotaFromHtmlSafe $r2.Content) } else { [void](Update-GsbQuotaCore $cfg $session) }
                return 'OK'
            }
            if ($kind2 -eq 'LoginForm') { Write-GsbLog 'Giris sonrasi yine giris formu geldi (sifre hatali olabilir ya da portal yogun).'; return 'LoginBounced' }
            Write-GsbLog 'Giris gonderildi ama internet yok.'
            return 'Error'
        }
        Write-GsbLog 'Diger cihaz sonlandirildiktan sonra da giris tamamlanamadi.'
        return 'OtherDevice'
    } catch {
        Write-GsbLog "Giris hatasi: $($_.Exception.Message)"
        return 'Error'
    }
}

# Baska cihaz bagli: izin varsa sonlandir. Donus: 'Kicked' (tekrar giris dene) | 'OtherDevice' | 'Error'
function Resolve-GsbMaxDevice($cfg, $session, $page, [bool]$allowKick, [ref]$kicks) {
    Write-GsbLog 'Portal: hesabinizda baska bir cihaz bagli (maksimum cihaz hakki dolu).'
    if (-not $allowKick -or [string]$cfg.OtherDevicePolicy -eq 'never') { return 'OtherDevice' }
    if ($kicks.Value -ge 2) { return 'OtherDevice' }
    $kicks.Value++
    if (-not (Invoke-GsbKickOtherDevice $cfg $session $page.Content $page.Url)) { return 'OtherDevice' }
    Write-GsbLog 'Diger cihazin oturumu sonlandirildi, portalin serbest kalmasi bekleniyor.'
    Start-Sleep -Seconds 2
    return 'Kicked'
}

function Update-GsbQuotaFromHtmlSafe([string]$html) {
    $p = Get-GsbQuotaFromHtml $html
    if ($p) { Save-GsbQuota $p; Write-GsbLog ("Kota: " + (Format-GsbQuota (Get-GsbSavedQuota))) }
    return $p
}
function Update-GsbQuotaFromPage($page) { return (Update-GsbQuotaFromHtmlSafe $page.Content) }

# Portaldan cikis. Donus: $true (cikis yapildi) / $false
function Invoke-GsbLogout($cfg, $session) {
    $ssid = Get-GsbCurrentSsid
    if (-not (Test-GsbOnTargetSsid $cfg) -and -not (Test-GsbUnidentified $ssid)) {
        Write-GsbLog "Portal cikisi atlandi: GSB aginda degilsiniz ($ssid)."
        return $false
    }
    $r = Invoke-GsbWithPortalDns $cfg { Invoke-GsbLogoutCore $cfg $session }
    return ($r -eq $true)
}

function Test-GsbLoggedOut($cfg) {
    Start-Sleep -Seconds 2
    if ((Test-GsbInternet $cfg).State -eq 'Online') { return $false }
    return $true
}

function Invoke-GsbLogoutCore($cfg, $session) {
    if (-not $session) { $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession }
    $sent = $false
    try {
        $r = Invoke-GsbWeb $cfg.PortalUrl $session
        $url = $r.BaseResponse.ResponseUri.AbsoluteUri
        if (-not (Test-GsbTrustedUrl $cfg $url)) { Write-GsbLog 'GUVENLIK: Portal sayfasi portal disi adrese gitti, cikis yapilmadi.'; return $false }
        $kind = Get-GsbPageKind $r.Content $url
        if ($kind -eq 'LoginForm') { Write-GsbLog 'Portalda acik oturum yok (zaten cikis yapilmis).'; return $true }
        if ($kind -eq 'MaxDevice') { Write-GsbLog 'Portal "baska cihaz bagli" sayfasini gosteriyor; bu cihazda kapatilacak oturum yok.'; return $true }
        $plan = Get-GsbLogoutPlan (Get-GsbForms $r.Content $url)
        if ($plan -and -not (Test-GsbTrustedUrl $cfg $plan.Action)) { Write-GsbLog "GUVENLIK: Cikis formu portal disi adrese gidiyor ($($plan.Action))."; $plan = $null }
        if ($plan -and $plan.Button) {
            # GSB portali (PrimeFaces): "End Session" butonu ajax ile gonderilir.
            $ajax = [ordered]@{}
            foreach ($k in $plan.Body.Keys) { $ajax[$k] = $plan.Body[$k] }
            $ajax['javax.faces.partial.ajax'] = 'true'
            $ajax['javax.faces.source'] = $plan.Button
            $ajax['javax.faces.partial.execute'] = '@all'
            $ajax[$plan.Button] = $plan.Button
            $origin = 'https://' + ([Uri]$cfg.PortalUrl).Host
            $headers = @{ 'Faces-Request' = 'partial/ajax'; 'X-Requested-With' = 'XMLHttpRequest'; 'Accept' = 'text/xml, application/xml, */*; q=0.01'; 'Referer' = $url; 'Origin' = $origin }
            Write-GsbLog "Cikis gonderiliyor: $($plan.Button)"
            try {
                $a = Invoke-GsbWeb $plan.Action $session 'POST' $ajax $headers
                $sent = $true
                if ([string]$a.Content -match '(?i)<error') { Write-GsbLog 'Portal cikis istegine hata dondu.' }
            } catch { Write-GsbLog "Ajax cikis hatasi: $($_.Exception.Message)" }
            if ($sent -and (Test-GsbLoggedOut $cfg)) { Write-GsbLog 'Portal oturumu kapatildi.'; return $true }
            # Yedek: ayni formu normal (ajax olmayan) gonderim
            Write-GsbLog 'Cikis normal form gonderimiyle tekrar deneniyor.'
            try { Invoke-GsbWeb $plan.Action $session 'POST' $plan.Body | Out-Null; $sent = $true } catch { Write-GsbLog "Cikis hatasi: $($_.Exception.Message)" }
        } elseif ($plan) {
            try {
                if ($plan.Method -eq 'GET') { Invoke-GsbWeb $plan.Action $session 'GET' $null | Out-Null } else { Invoke-GsbWeb $plan.Action $session 'POST' $plan.Body | Out-Null }
                $sent = $true
            } catch { Write-GsbLog "Cikis hatasi: $($_.Exception.Message)" }
        }
    } catch { Write-GsbLog "Cikis sayfasi hatasi: $($_.Exception.Message)" }
    if (-not $sent) {
        foreach ($u in $cfg.LogoutUrls) {
            if (-not (Test-GsbTrustedUrl $cfg $u)) { continue }
            try { Invoke-GsbWeb $u $session | Out-Null; Write-GsbLog "Cikis URL denendi: $u"; $sent = $true; break } catch {}
        }
    }
    if ($sent -and (Test-GsbLoggedOut $cfg)) { Write-GsbLog 'Portal oturumu kapatildi.'; return $true }
    if ($sent) { Write-GsbLog 'Cikis istegi gonderildi ama internet hala var: portal oturumu kapanmamis.' }
    return $false
}

# GSB portalina yonlendiriliyor muyuz? (Windows agi "Tanimlaniyor" gosterirken de calisir)
function Test-GsbPortalRedirect($cfg, $probe) {
    if (-not $probe -or $probe.State -ne 'Captive' -or -not $probe.Location) { return $false }
    try { return ([Uri]$probe.Location).Host -eq ([Uri]$cfg.PortalUrl).Host } catch { return $false }
}

# ---------------------------------------------------------------- simge cizimi
function New-GsbBitmap([System.Drawing.Color]$color, [string]$kind, [int]$size = 64) {
    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object System.Drawing.Bitmap $size, $size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    $s = $size / 64.0
    $brush = New-Object System.Drawing.SolidBrush $color
    $g.FillEllipse($brush, 1 * $s, 1 * $s, 62 * $s, 62 * $s)
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), (5 * $s)
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $white = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
    if ($kind -eq 'exit') {
        # guc (power) simgesi
        $g.DrawArc($pen, 16 * $s, 18 * $s, 32 * $s, 32 * $s, -50, 280)
        $g.DrawLine($pen, 32 * $s, 12 * $s, 32 * $s, 32 * $s)
    } else {
        # wifi simgesi
        $cx = 32 * $s; $cy = 46 * $s
        foreach ($r in @(26, 17, 8)) {
            $rr = $r * $s
            $g.DrawArc($pen, $cx - $rr, $cy - $rr, 2 * $rr, 2 * $rr, 225, 90)
        }
        $g.FillEllipse($white, $cx - 4 * $s, $cy - 4 * $s, 8 * $s, 8 * $s)
    }
    $g.Dispose(); $pen.Dispose(); $brush.Dispose(); $white.Dispose()
    return $bmp
}

function Save-GsbIco([System.Drawing.Bitmap]$bmp, [string]$path) {
    # PNG gomulu .ico (Windows Vista+ destekler, saydamlik korunur)
    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $png = $ms.ToArray()
    $fs = [IO.File]::Create($path)
    $bw = New-Object IO.BinaryWriter $fs
    $bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]1)
    $w = if ($bmp.Width -ge 256) { 0 } else { $bmp.Width }
    $h = if ($bmp.Height -ge 256) { 0 } else { $bmp.Height }
    $bw.Write([byte]$w); $bw.Write([byte]$h); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$png.Length); $bw.Write([uint32]22)
    $bw.Write($png)
    $bw.Close(); $fs.Close()
}
