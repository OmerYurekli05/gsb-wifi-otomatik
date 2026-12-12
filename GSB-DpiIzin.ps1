# GSB-DpiIzin.ps1 - (Bir kez, yonetici onayiyla) GoodbyeDPI / zapret servislerini
# durdurup baslatma iznini SADECE bu Windows kullanicisina verir. Boylece GSB izleyicisi
# portal girisinde bu servisleri yonetici sormadan birkac saniye durdurabilir.
#   Izin ver:   GSB-DpiIzin.ps1
#   Geri al:    GSB-DpiIzin.ps1 -Geri
# Sadece ilgili servisin izin listesine (DACL) tek bir satir eklenir/silinir; baska ayar degismez.
param([switch]$Geri, [string]$Sid, [string]$Desen = 'goodbyedpi|zapret|winws', [switch]$Sessiz)

if (-not $Sid) { $Sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $a = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Sid $Sid"
    if ($Geri) { $a += ' -Geri' }
    Start-Process powershell -Verb RunAs -ArgumentList $a
    exit
}

# CC/LC/SW/LO/CR/RC = durum okuma (herkesin zaten olan), RP = baslat, WP = durdur
$ace = "(A;;CCLCSWRPWPLOCRRC;;;$Sid)"
$svcs = @(Get-Service | Where-Object { $_.Name -match $Desen })
if (-not $svcs) { Write-Host 'GoodbyeDPI / zapret servisi bulunamadi.' -ForegroundColor Yellow; if (-not $Sessiz) { Read-Host 'Enter' }; exit }

foreach ($s in $svcs) {
    $sd = (& sc.exe sdshow $s.Name | Where-Object { $_ -match 'D:' } | Select-Object -First 1)
    if (-not $sd) { Write-Host "$($s.Name): izinler okunamadi." -ForegroundColor Red; continue }
    $sd = $sd.Trim()
    if ($Geri) {
        if (-not $sd.Contains($ace)) { Write-Host "$($s.Name): zaten izin yok."; continue }
        $new = $sd.Replace($ace, '')
    } else {
        if ($sd.Contains($ace)) { Write-Host "$($s.Name): izin zaten var."; continue }
        $i = $sd.IndexOf('S:')
        $new = if ($i -ge 0) { $sd.Insert($i, $ace) } else { $sd + $ace }
    }
    $out = & sc.exe sdset $s.Name $new 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0) {
        $msg = if ($Geri) { 'izin kaldirildi' } else { 'durdur/baslat izni verildi' }
        Write-Host "$($s.Name): $msg." -ForegroundColor Green
    } else { Write-Host "$($s.Name): degistirilemedi: $($out.Trim())" -ForegroundColor Red }
}
if (-not $Sessiz) { Read-Host 'Bitti. Enter' }
