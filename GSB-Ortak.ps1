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
    }
    if (Test-Path $GsbConfigFile) {
        try {
            $user = Get-Content $GsbConfigFile -Raw | ConvertFrom-Json
            foreach ($p in $user.PSObject.Properties) { $cfg[$p.Name] = $p.Value }
        } catch { Write-GsbLog "ayarlar.json okunamadi: $($_.Exception.Message)" }
    }
    if ($cfg.SkipCertCheck) { Enable-GsbSkipCert }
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
            $inputs += [pscustomobject]@{ Name = $a['name']; Type = $type; Value = $a['value']; Label = $label }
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
function Invoke-GsbWeb($uri, $session, $method = 'GET', $body = $null, $headers = $null) {
    $p = @{ Uri = $uri; WebSession = $session; UseBasicParsing = $true; TimeoutSec = 15; UserAgent = $GsbUA; Method = $method; ErrorAction = 'Stop' }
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

# Donus: 'OK' | 'BadCredentials' | 'NoForm' | 'Error' | 'NoCredentials' | 'NoDns' | 'DpiBlocked'
function Invoke-GsbLogin($cfg, $session) {
    if (-not (Get-GsbCredential)) { Write-GsbLog 'Kayitli kimlik yok.'; return 'NoCredentials' }
    if ((Test-GsbInternet $cfg).State -eq 'Online') { return 'OK' }
    return (Invoke-GsbWithPortalDns $cfg { Invoke-GsbLoginCore $cfg $session })
}

# Guvenlik: TC/sifre SADECE https ve portal adresiyle (PortalUrl'deki host) birebir ayni adrese gider.
# Sahte bir "GSBWIFI" agi kendi sitesine yonlendirse bile bilgiler oraya gonderilmez.
function Test-GsbTrustedUrl($cfg, [string]$url) {
    try {
        $u = [Uri]$url; $p = [Uri]$cfg.PortalUrl
        return ($u.Scheme -eq 'https' -and $u.Host -ieq $p.Host)
    } catch { return $false }
}

function Invoke-GsbLoginCore($cfg, $session) {
    $cred = Get-GsbCredential
    if (-not $cred) { Write-GsbLog 'Kayitli kimlik yok. GSB-Kurulum.ps1 calistirin.'; return 'NoCredentials' }
    $probe = Test-GsbInternet $cfg
    if ($probe.State -eq 'Online') { return 'OK' }
    $start = $cfg.PortalUrl
    if ($probe.Location -and (Test-GsbTrustedUrl $cfg $probe.Location)) { $start = $probe.Location }
    elseif ($probe.Location) { Write-GsbLog "Yonlendirme portal disi bir adrese gidiyor, kullanilmadi: $(([Uri]$probe.Location).Host)" }
    try {
        $r = Invoke-GsbWeb $start $session
        $baseUrl = if ($r.BaseResponse.ResponseUri) { $r.BaseResponse.ResponseUri.AbsoluteUri } else { $start }
        $forms = Get-GsbForms $r.Content $baseUrl
        if (-not ($forms | Where-Object { $_.Inputs | Where-Object { $_.Type -eq 'password' } }) -and $start -ne $cfg.PortalUrl) {
            $r = Invoke-GsbWeb $cfg.PortalUrl $session
            $baseUrl = $r.BaseResponse.ResponseUri.AbsoluteUri
            $forms = Get-GsbForms $r.Content $baseUrl
        }
        if (-not (Test-GsbTrustedUrl $cfg $baseUrl)) {
            Write-GsbLog "GUVENLIK: Giris sayfasi portal disi bir adrese yonlendi ($(([Uri]$baseUrl).Host)). TC/sifre gonderilmedi."
            return 'Error'
        }
        $plan = Get-GsbLoginPlan $forms $cfg 'X' 'X'
        if ($plan -and -not (Test-GsbTrustedUrl $cfg $plan.Action)) {
            Write-GsbLog "GUVENLIK: Giris formu portal disi bir adrese gonderiyor ($(([Uri]$plan.Action).Host)). TC/sifre gonderilmedi."
            return 'Error'
        }
        if ($plan) { $plan = Get-GsbLoginPlan $forms $cfg $cred.UserName $cred.GetNetworkCredential().Password }
        if (-not $plan) {
            if (Get-GsbLogoutPlan $forms) { Write-GsbLog 'Portal zaten oturum acik gosteriyor (cikis butonu var).'; return 'OK' }
            Write-GsbLog "Giris formu bulunamadi ($baseUrl). GSB-Teshis.ps1 ile sayfayi inceleyin."
            return 'NoForm'
        }
        Write-GsbLog "Giris deneniyor: $($plan.Method) $($plan.Action) alanlar=[$($plan.UserField), $($plan.PassField)]"
        $r2 = Invoke-GsbWeb $plan.Action $session 'POST' $plan.Body
        $plan = $null
        Start-Sleep -Seconds 2
        if ((Test-GsbInternet $cfg).State -eq 'Online') { Write-GsbLog 'Giris basarili, internet var.'; return 'OK' }
        $after = Get-GsbForms $r2.Content $r2.BaseResponse.ResponseUri.AbsoluteUri
        if ($after | Where-Object { $_.Inputs | Where-Object { $_.Type -eq 'password' } }) {
            Write-GsbLog 'Giris sonrasi yine giris formu geldi: TC/sifre hatali olabilir.'
            return 'BadCredentials'
        }
        if (Get-GsbLogoutPlan $after) { Write-GsbLog 'Portal oturumu acildi ama internet testi henuz gecmedi.'; return 'OK' }
        Write-GsbLog 'Giris gonderildi ama internet yok.'
        return 'Error'
    } catch {
        Write-GsbLog "Giris hatasi: $($_.Exception.Message)"
        return 'Error'
    }
}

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

function Invoke-GsbLogoutCore($cfg, $session) {
    if (-not $session) { $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession }
    $done = $false
    try {
        $r = Invoke-GsbWeb $cfg.PortalUrl $session
        $forms = Get-GsbForms $r.Content $r.BaseResponse.ResponseUri.AbsoluteUri
        $plan = Get-GsbLogoutPlan $forms
        if ($plan) {
            Write-GsbLog "Cikis formu gonderiliyor: $($plan.Method) $($plan.Action)"
            if ($plan.Method -eq 'GET') { Invoke-GsbWeb $plan.Action $session 'GET' $null | Out-Null }
            else { Invoke-GsbWeb $plan.Action $session 'POST' $plan.Body | Out-Null }
            $done = $true
            # Hala internet varsa PrimeFaces ajax gonderimiyle bir daha dene (butonun onclick'i PrimeFaces.ab)
            Start-Sleep -Seconds 2
            if ($plan.Button -and (Test-GsbInternet $cfg).State -eq 'Online') {
                $ajax = [ordered]@{}
                foreach ($k in $plan.Body.Keys) { $ajax[$k] = $plan.Body[$k] }
                $ajax['javax.faces.partial.ajax'] = 'true'
                $ajax['javax.faces.source'] = $plan.Button
                $ajax['javax.faces.partial.execute'] = '@all'
                $ajax[$plan.Button] = $plan.Button
                Write-GsbLog "Cikis ajax ile tekrar deneniyor: $($plan.Button)"
                try { Invoke-GsbWeb $plan.Action $session 'POST' $ajax @{ 'Faces-Request' = 'partial/ajax'; 'X-Requested-With' = 'XMLHttpRequest' } | Out-Null }
                catch { Write-GsbLog "Ajax cikis hatasi: $($_.Exception.Message)" }
            }
        } else {
            # sayfada cikis linki var mi?
            $m = [regex]::Match($r.Content, '(?is)<a\b[^>]*href\s*=\s*["'']([^"'']*(?:logout|cikis)[^"'']*)["'']')
            if ($m.Success) {
                $u = ([Uri]::new($r.BaseResponse.ResponseUri, [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value))).AbsoluteUri
                Write-GsbLog "Cikis linki: $u"
                Invoke-GsbWeb $u $session | Out-Null
                $done = $true
            }
        }
    } catch { Write-GsbLog "Cikis sayfasi hatasi: $($_.Exception.Message)" }
    if (-not $done) {
        foreach ($u in $cfg.LogoutUrls) {
            try { Invoke-GsbWeb $u $session | Out-Null; Write-GsbLog "Cikis URL denendi: $u"; $done = $true; break } catch {}
        }
    }
    if ($done) {
        # Gercekten cikildi mi? Cikistan sonra internet testi gecmemeli.
        Start-Sleep -Seconds 2
        if ((Test-GsbInternet $cfg).State -eq 'Online') { Write-GsbLog 'Cikis istegi gonderildi ama internet hala var: portal oturumu kapanmamis.'; $done = $false }
    }
    return $done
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
