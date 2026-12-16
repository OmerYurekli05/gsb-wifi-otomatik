# GSB-Teshis.ps1 - GSBWIFI'ye bagliyken calistirin. Portal sayfasindaki formlari
# (alan adlari, adresler) masaustune GSB-teshis.txt olarak yazar. Sifre/TC YAZILMAZ;
# gizli olmayan alanlarin degerleri maskelenir. Giris/cikis calismazsa bu dosyayi paylasin.
# Ham sayfa sadece bu bilgisayarda GSBWifi\teshis-portal.html olarak saklanir.
# GoodbyeDPI aciksa portal adi cozulemez; giris akisindaki gibi birkac saniye durdurulur.
param([switch]$NotepadAcma)
. "$PSScriptRoot\GSB-Ortak.ps1"
$cfg = Get-GsbConfig
$out = New-Object System.Collections.Generic.List[string]
$out.Add("GSB teshis  $(Get-Date)")
$out.Add("Ag (profil adi): $(Get-GsbCurrentSsid)")
$probe = Test-GsbInternet $cfg
$out.Add("Internet testi: $($probe.State)  yonlendirme: $($probe.Location)")
$out.Add("Portal DNS (sistem): $(Test-GsbPortalDns $cfg)   Ag DNS'inde portal: $(Test-GsbNetworkHasPortal $cfg)")
$rx = $GsbLogoutRx

function Add-Page($title, $url, $rawName) {
    $out.Add(''); $out.Add("==== $title : $url")
    try {
        $s = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $r = Invoke-GsbWeb $url $s
        if ($rawName) { $r.Content | Set-Content -Path (Join-Path $GsbDir $rawName) -Encoding UTF8 }
        $out.Add("Son adres: $($r.BaseResponse.ResponseUri)  HTTP $([int]$r.StatusCode)")
        $out.Add("Cerezler: " + (($s.Cookies.GetCookies($r.BaseResponse.ResponseUri) | ForEach-Object { $_.Name }) -join ', '))
        $out.Add("Sayfa turu: $(Get-GsbPageKind $r.Content $r.BaseResponse.ResponseUri.AbsoluteUri)")
        $qp = @(Get-GsbQuotaFromHtml $r.Content)
        if ($qp) { $out.Add("Kota paketleri: " + (($qp | ForEach-Object { "$($_.Type) $([math]::Round($_.RemainingMB))/$([math]::Round($_.TotalMB)) MB" }) -join ' | ')) }
        $forms = Get-GsbForms $r.Content $r.BaseResponse.ResponseUri.AbsoluteUri
        $out.Add("Form sayisi: $(@($forms).Count)")
        $n = 0
        foreach ($f in $forms) {
            $n++
            $out.Add("-- form $n : $($f.Method) $($f.Action)")
            foreach ($i in $f.Inputs) {
                $v = if ($i.Type -eq 'hidden') { if ($i.Value.Length -gt 40) { $i.Value.Substring(0, 40) + '...' } else { $i.Value } } elseif ($i.Value) { '***' } else { '' }
                $out.Add(("   {0,-10} name={1,-30} value={2}  etiket={3}" -f $i.Type, $i.Name, $v, $i.Label))
            }
        }
        $lp = Get-GsbLoginPlan $forms $cfg 'X' 'Y'
        $out.Add("Bulunan giris plani: " + $(if ($lp) { "$($lp.Action) kullanici=$($lp.UserField) sifre=$($lp.PassField)" } else { 'YOK' }))
        $op = Get-GsbLogoutPlan $forms
        $out.Add("Bulunan cikis plani: " + $(if ($op) { "$($op.Method) $($op.Action) alanlar=$($op.Body.Keys -join ',')" } else { 'YOK' }))
        $links = [regex]::Matches($r.Content, '(?is)<a\b[^>]*href\s*=\s*["'']([^"'']+)["'']') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique -First 30
        $out.Add("Linkler: " + ($links -join '  |  '))
        # Cikis ile ilgili her etiket (JSF commandLink onclick'leri dahil)
        $tags = [regex]::Matches($r.Content, '(?is)<(a|button|input|span|li|div)\b[^>]*>[^<]{0,80}') | Where-Object { $_.Value -match $rx } | Select-Object -First 10
        foreach ($t in $tags) { $out.Add("Cikis adayi: " + (($t.Value -replace '\s+', ' ').Substring(0, [math]::Min(400, ($t.Value -replace '\s+', ' ').Length)))) }
        $scripts = [regex]::Matches($r.Content, '(?is)<script\b[^>]*src\s*=\s*["'']([^"'']+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -First 10
        $out.Add("Scriptler: " + ($scripts -join '  |  '))
    } catch { $out.Add("HATA: $($_.Exception.Message)") }
}

$res = Invoke-GsbWithPortalDns $cfg {
    if ($probe.Location) { Add-Page 'Yonlendirilen sayfa' $probe.Location 'teshis-yonlendirme.html' }
    Add-Page 'Portal' $cfg.PortalUrl 'teshis-portal.html'
    'OK'
}
$out.Add(''); $out.Add("Sonuc: $res")
$file = Join-Path ([Environment]::GetFolderPath('Desktop')) 'GSB-teshis.txt'
$out | Set-Content -Path $file -Encoding UTF8
Write-Host "Yazildi: $file"
if (-not $NotepadAcma) { Start-Process notepad.exe $file }
Write-Host 'Son 30 gunluk satiri:'; if (Test-Path $GsbLogFile) { Get-Content $GsbLogFile -Tail 30 }
