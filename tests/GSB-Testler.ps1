# GSB-Testler.ps1 - Agsiz birim/akis testleri. Gercek portala, WiFi'ye veya GoodbyeDPI'ya DOKUNMAZ.
# Calistirma:  powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\GSB-Testler.ps1
# Ornek sayfalar GSB portalinin yapisina gore elle yazildi (kisisel bilgi icermez).
$ErrorActionPreference = 'Stop'
$src = Split-Path $PSScriptRoot -Parent
$env:USERPROFILE = Join-Path ([IO.Path]::GetTempPath()) ('gsb-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $env:USERPROFILE | Out-Null
. (Join-Path $src 'GSB-Ortak.ps1')
$cfg = Get-GsbConfig

$script:fail = 0; $script:pass = 0
function Check($name, $cond) { if ($cond) { $script:pass++; "OK   $name" } else { $script:fail++; "FAIL $name" } }

# ---------------------------------------------------------------- sahte portal
function Start-Sleep { param($Seconds, $Milliseconds) }      # testleri hizlandir
function Get-GsbCredential { New-Object PSCredential('11111111111', (ConvertTo-SecureString 'TestSifre1' -AsPlainText -Force)) }
$script:inet = New-Object System.Collections.Generic.Queue[string]
function Test-GsbInternet($c) { $s = if ($script:inet.Count) { $script:inet.Dequeue() } else { 'Captive' }; @{ State = $s; Location = $null } }
$script:routes = @{}; $script:log = New-Object System.Collections.Generic.List[object]
function New-Resp([string]$url, [string]$html, [int]$code = 200) {
    [pscustomobject]@{ Content = $html; StatusCode = $code; BaseResponse = [pscustomobject]@{ ResponseUri = [Uri]$url } }
}
function Invoke-GsbWeb($uri, $session, $method = 'GET', $body = $null, $headers = $null) {
    $script:log.Add([pscustomobject]@{ Uri = [string]$uri; Method = $method; Body = $body; Headers = $headers })
    $key = "$method $uri"
    if (-not $script:routes.ContainsKey($key)) { throw "Beklenmeyen istek: $key" }
    $v = $script:routes[$key]
    if ($v -is [System.Collections.Queue]) { $v = $v.Dequeue() }
    return $v
}
function Reset-Fake { $script:routes = @{}; $script:log.Clear(); $script:inet.Clear(); Remove-Item $GsbQuotaFile -ErrorAction SilentlyContinue }

$ci = [char]0x0131; $sh = [char]0x015F; $gg = [char]0x011F
$P = 'https://wifi.gsb.gov.tr'
$loginHtml = @"
<html><head><script src="/javax.faces.resource/captcha/captcha.js"></script><title>GSB</title></head><body>
<form id="loginForm" method="post" action="/j_spring_security_check">
<input type="text" name="j_username" id="j_username"/><input type="password" name="j_password"/>
<input type="submit" name="submit" value="Giris"/></form></body></html>
"@
$indexHtml = @"
<html><body><span class="myinfo">ORNEK KULLANICI</span>
<form id="mainPanel:kota" name="mainPanel:kota" method="post" action="/index.html"><input type="hidden" name="mainPanel:kota" value="mainPanel:kota"/></form>
<table><tr><td>Session Time:</td><td>0 Day 1 h 2 m 3 s</td></tr>
<tr><td>Package Type:</td><td>Social Media</td></tr><tr><td>Total Quota (MB):</td><td>5120.0</td></tr>
<tr><td>Total Remaining Quota (MB):</td><td>5112.47</td></tr><tr><td>Expiration Date:</td><td>31.12.2026</td></tr>
<tr><td>Package Type:</td><td>Total</td></tr><tr><td>Total Quota (MB):</td><td>32768.0</td></tr>
<tr><td>Total Remaining Quota (MB):</td><td>31969.22</td></tr><tr><td>Expiration Date:</td><td>31.12.2026</td></tr>
<tr><td>Remaining Quota Time:</td><td>21 Day 0 h 2 m 39 s</td></tr></table>
<form id="servisUpdateForm" name="servisUpdateForm" method="post" action="/index.html">
<input type="hidden" name="servisUpdateForm" value="servisUpdateForm"/>
<button id="servisUpdateForm:j_idt124" name="servisUpdateForm:j_idt124" type="submit"><span>Change Password</span></button>
<button id="servisUpdateForm:j_idt127" name="servisUpdateForm:j_idt127" onclick="PrimeFaces.ab({s:&quot;servisUpdateForm:j_idt127&quot;});return false;" type="submit"><span>End Session</span></button>
<input type="hidden" name="javax.faces.ViewState" value="-111:222"/></form></body></html>
"@
$maxHtml = @"
<html><body><p>Maksimum cihaz hakk${ci} dolu</p>
<form id="maxForm" name="maxForm" method="post" action="/maksimumCihazHakkiDolu.html"><input type="hidden" name="maxForm" value="maxForm"/>
<button id="maxForm:j_idt20" name="maxForm:j_idt20" type="submit" onclick="PrimeFaces.ab({s:&quot;maxForm:j_idt20&quot;});return false;"><span>Oturumu Sonland${ci}r</span></button>
<input type="hidden" name="javax.faces.ViewState" value="-333:444"/></form></body></html>
"@
$badHtml = $loginHtml.Replace('<body>', "<body><div class=`"err`">Kullan${ci}c${ci} ad${ci} veya ${sh}ifre hatal${ci}</div>")
$captchaHtml = $loginHtml.Replace('<body>', '<body><div class="g-recaptcha" data-sitekey="x"></div>')

# ---------------------------------------------------------------- sayfa turu
"== sayfa turu"
Check 'giris sayfasi (head icindeki captcha scripti sayilmaz)' ((Get-GsbPageKind $loginHtml "$P/login.html") -eq 'LoginForm')
Check 'giris yapilmis sayfa'          ((Get-GsbPageKind $indexHtml "$P/index.html") -eq 'LoggedIn')
Check 'baska cihaz sayfasi (metin)'   ((Get-GsbPageKind $maxHtml "$P/x.html") -eq 'MaxDevice')
Check 'baska cihaz (sadece URL)'      ((Get-GsbPageKind '<html></html>' "$P/maksimumCihazHakkiDolu.html") -eq 'MaxDevice')
Check 'captcha sayfasi'               ((Get-GsbPageKind $captchaHtml "$P/login.html") -eq 'Captcha')
Check 'hatali sifre (POST sonrasi)'   ((Get-GsbPageKind $badHtml "$P/login.html" -AfterPost) -eq 'BadCredentials')
Check 'hatali sifre GET te aranmaz'   ((Get-GsbPageKind $badHtml "$P/login.html") -eq 'LoginForm')
Check 'hata URL si (?error)'          ((Get-GsbPageKind $loginHtml "$P/login.html?error=true" -AfterPost) -eq 'BadCredentials')
Check 'buyuk harf TR (I/i) eslesmesi' ((Get-GsbPageKind "<p>MAKS${ci}MUM C${ci}HAZ HAKKI DOLU</p>".Replace("$ci", 'I') "$P/a") -eq 'MaxDevice')
Check 'cikis plani bas. cihaz sayfasinda YOK sayilmaz (eski hata)' ((Get-GsbPageKind $maxHtml "$P/index.html") -ne 'LoggedIn')
$noisyIndex = $indexHtml.Replace('<table>', '<div class="captcha-info">Maximum number of characters is 50.</div><table>')
Check 'giris yapilmis sayfa, captcha/maximum metniyle yine LoggedIn' ((Get-GsbPageKind $noisyIndex "$P/index.html") -eq 'LoggedIn')
Check 'Ingilizce: Maximum device limit reached' ((Get-GsbPageKind '<p>Maximum device limit reached</p>' "$P/a") -eq 'MaxDevice')
Check 'Ingilizce: maximum number of devices'    ((Get-GsbPageKind '<p>You reached the maximum number of devices.</p>' "$P/a") -eq 'MaxDevice')
Check 'alakasiz maximum metni MaxDevice degil'   ((Get-GsbPageKind '<p>Maximum number of characters is 50</p>' "$P/a") -ne 'MaxDevice')

"== sayi ve kota"
Check 'sayi 5112.47'     ((ConvertTo-GsbNumber '5112.47') -eq 5112.47)
Check 'sayi 5120,0'      ((ConvertTo-GsbNumber '5120,0') -eq 5120)
Check 'sayi 1.234,5'     ((ConvertTo-GsbNumber '1.234,5') -eq 1234.5)
Check 'sayi 1,234.5'     ((ConvertTo-GsbNumber '1,234.5') -eq 1234.5)
Check 'sayi 32,768'      ((ConvertTo-GsbNumber '32,768') -eq 32768)
Check 'sayi 1.234.567'   ((ConvertTo-GsbNumber '1.234.567') -eq 1234567)
Check 'sayi bos'         ($null -eq (ConvertTo-GsbNumber 'yok'))
$q = @(Get-GsbQuotaFromHtml $indexHtml)
Check 'iki paket okundu'  ($q.Count -eq 2)
$m = Get-GsbMainPackage $q
Check 'ana paket Total'   ($m.Type -eq 'Total' -and $m.TotalMB -eq 32768 -and $m.RemainingMB -eq 31969.22)
Check 'ad okunmuyor'      (-not (($q | ConvertTo-Json) -match 'ORNEK'))
$trHtml = "<table><tr><td>Paket Tipi:</td><td>Genel</td></tr><tr><td>Toplam Kota (MB):</td><td>1.024,0</td></tr><tr><td>Toplam Kalan Kota (MB):</td><td>512,5</td></tr><tr><td>Biti$sh Tarihi:</td><td>01.01.2027</td></tr></table>"
$tq = Get-GsbMainPackage (Get-GsbQuotaFromHtml $trHtml)
Check 'Turkce etiketler'  ($tq.TotalMB -eq 1024 -and $tq.RemainingMB -eq 512.5 -and $tq.EndDate -eq '01.01.2027')

# ---------------------------------------------------------------- giris akisi
"== giris akisi"
Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
$script:routes["POST $P/j_spring_security_check"] = New-Resp "$P/index.html" $indexHtml
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLoginCore $cfg $null $false
$post = $script:log | Where-Object Method -eq 'POST' | Select-Object -First 1
Check 'normal giris OK'                ($r -eq 'OK')
Check 'TC/sifre dogru alanlarda'       ($post.Body['j_username'] -eq '11111111111' -and $post.Body['j_password'] -eq 'TestSifre1')
Check 'kota kaydedildi'                ((Format-GsbQuota (Get-GsbSavedQuota)) -like 'Kalan 31,2 / 32 GB*')
Check 'kota dosyasinda ad yok'         (-not ((Get-Content $GsbQuotaFile -Raw) -match 'ORNEK'))

Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
$script:routes["POST $P/j_spring_security_check"] = New-Resp "$P/login.html" $badHtml
$script:inet.Enqueue('Captive')
Check 'hatali sifre -> BadCredentials' ((Invoke-GsbLoginCore $cfg $null $false) -eq 'BadCredentials')

Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/login.html" $captchaHtml
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLoginCore $cfg $null $false
Check 'captcha -> Captcha'             ($r -eq 'Captcha')
Check 'captcha: sifre GONDERILMEDI'    (-not ($script:log | Where-Object Method -eq 'POST'))

Reset-Fake
$script:routes["GET $P/"] = New-Resp 'https://evil.example.com/login' $loginHtml
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLoginCore $cfg $null $false
Check 'sahte siteye yonlenme -> Error' ($r -eq 'Error')
Check 'sahte site: sifre GONDERILMEDI' (-not ($script:log | Where-Object Method -eq 'POST'))

Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
$script:routes["POST $P/j_spring_security_check"] = New-Resp "$P/login.html" $loginHtml
$script:inet.Enqueue('Captive'); $script:inet.Enqueue('Captive')
Check 'isaretsiz geri donus -> LoginBounced' ((Invoke-GsbLoginCore $cfg $null $false) -eq 'LoginBounced')

"== baska cihaz"
Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
$script:routes["POST $P/j_spring_security_check"] = New-Resp "$P/maksimumCihazHakkiDolu.html" $maxHtml
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLoginCore $cfg $null $false
Check 'izinsiz -> OtherDevice (eski hata: OK diyordu)' ($r -eq 'OtherDevice')
Check 'izinsiz: sonlandirma istegi YOK' (-not ($script:log | Where-Object { $_.Uri -like '*maksimumCihaz*' }))

Reset-Fake
$q1 = New-Object System.Collections.Queue
$q1.Enqueue((New-Resp "$P/maksimumCihazHakkiDolu.html" $maxHtml)); $q1.Enqueue((New-Resp "$P/index.html" $indexHtml))
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
$script:routes["POST $P/j_spring_security_check"] = $q1
$script:routes["POST $P/maksimumCihazHakkiDolu.html"] = New-Resp "$P/maksimumCihazHakkiDolu.html" '<partial-response><redirect url="/index.html"/></partial-response>'
$script:routes["GET $P/index.html"] = New-Resp "$P/index.html" $indexHtml
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLoginCore $cfg $null $true
$k = $script:log | Where-Object { $_.Method -eq 'POST' -and $_.Uri -like '*maksimumCihaz*' } | Select-Object -First 1
Check 'izinli -> diger cihaz cikarilip OK' ($r -eq 'OK')
Check 'sonlandirma ajax alanlari' ($k.Body['javax.faces.source'] -eq 'maxForm:j_idt20' -and $k.Body['maxForm:j_idt20'] -eq 'maxForm:j_idt20' -and $k.Body['javax.faces.partial.ajax'] -eq 'true' -and $k.Body['javax.faces.ViewState'] -eq '-333:444')
Check 'sonlandirma basliklari' ($k.Headers['Faces-Request'] -eq 'partial/ajax' -and $k.Headers['Origin'] -eq $P -and $k.Headers['Referer'] -like '*maksimumCihaz*')
Check 'sonlandirma isteginde sifre YOK' (-not ($k.Body.Values -contains 'TestSifre1'))

Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
$script:routes["POST $P/j_spring_security_check"] = New-Resp "$P/maksimumCihazHakkiDolu.html" $maxHtml
$script:routes["POST $P/maksimumCihazHakkiDolu.html"] = New-Resp "$P/maksimumCihazHakkiDolu.html" '<partial-response><changes/></partial-response>'
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLoginCore $cfg $null $true
$kc = @($script:log | Where-Object { $_.Method -eq 'POST' -and $_.Uri -like '*maksimumCihaz*' }).Count
$lc = @($script:log | Where-Object { $_.Method -eq 'POST' -and $_.Uri -like '*j_spring*' }).Count
Check 'inatci cihaz -> OtherDevice, sonsuz dongu yok' ($r -eq 'OtherDevice' -and $kc -le 2 -and $lc -le 3)

Reset-Fake
$evilMax = $maxHtml.Replace('action="/maksimumCihazHakkiDolu.html"', 'action="https://evil.example.com/kick"')
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
$script:routes["POST $P/j_spring_security_check"] = New-Resp "$P/maksimumCihazHakkiDolu.html" $evilMax
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLoginCore $cfg $null $true
Check 'sahte sonlandirma formu gonderilmez' ($r -eq 'OtherDevice' -and -not ($script:log | Where-Object { $_.Uri -like '*evil*' }))

$c2 = $cfg.PSObject.Copy(); $c2.OtherDevicePolicy = 'never'
Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
$script:routes["POST $P/j_spring_security_check"] = New-Resp "$P/maksimumCihazHakkiDolu.html" $maxHtml
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLoginCore $c2 $null $true
Check "politika 'never' izinliyi de durdurur" ($r -eq 'OtherDevice' -and -not ($script:log | Where-Object { $_.Uri -like '*maksimumCihaz*' -and $_.Method -eq 'POST' }))

# ---------------------------------------------------------------- cikis
"== cikis"
Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/index.html" $indexHtml
$script:routes["POST $P/index.html"] = New-Resp "$P/index.html" '<partial-response><redirect url="/login.html"/></partial-response>'
$script:inet.Enqueue('Captive')
$r = Invoke-GsbLogoutCore $cfg $null
$lp = $script:log | Where-Object Method -eq 'POST' | Select-Object -First 1
Check 'cikis OK'                     ($r -eq $true)
Check 'End Session secildi'          ($lp.Body['javax.faces.source'] -eq 'servisUpdateForm:j_idt127' -and -not $lp.Body.Contains('servisUpdateForm:j_idt124'))
Check 'cikis basliklari'             ($lp.Headers['Faces-Request'] -eq 'partial/ajax' -and $lp.Headers['Origin'] -eq $P)

Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/login.html" $loginHtml
Check 'oturum yoksa cikis = basarili, istek yok' ((Invoke-GsbLogoutCore $cfg $null) -eq $true -and -not ($script:log | Where-Object Method -eq 'POST'))

Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/maksimumCihazHakkiDolu.html" $maxHtml
Check 'baska cihaz sayfasinda cikis butonu SANILMAZ' ((Invoke-GsbLogoutCore $cfg $null) -eq $true -and -not ($script:log | Where-Object Method -eq 'POST'))

Reset-Fake
$script:routes["GET $P/"] = New-Resp "$P/index.html" $indexHtml
$script:routes["POST $P/index.html"] = New-Resp "$P/index.html" '<partial-response><changes/></partial-response>'
$script:inet.Enqueue('Online'); $script:inet.Enqueue('Online')
Check 'internet hala varsa cikis basarisiz' ((Invoke-GsbLogoutCore $cfg $null) -eq $false)

# ---------------------------------------------------------------- guvenlik
"== guvenlik"
Check 'https portal kabul'      (Test-GsbTrustedUrl $cfg "$P/j_spring_security_check")
Check 'http reddedilir'         (-not (Test-GsbTrustedUrl $cfg 'http://wifi.gsb.gov.tr/x'))
Check 'benzer alan reddedilir'  (-not (Test-GsbTrustedUrl $cfg 'https://wifi.gsb.gov.tr.evil.com/x'))
Check 'user@host reddedilir'    (-not (Test-GsbTrustedUrl $cfg 'https://wifi.gsb.gov.tr@evil.com/x'))

Remove-Item $env:USERPROFILE -Recurse -Force -ErrorAction SilentlyContinue
""
"SONUC: $script:pass gecti, $script:fail kaldi"
if ($script:fail) { exit 1 }
