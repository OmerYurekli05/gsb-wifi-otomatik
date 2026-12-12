# GSB-GeriAl.ps1 - GSB scriptlerinin sistemde degistirdigi her seyi geri alir (tek yonetici onayi):
#   1) GoodbyeDPI / zapret kapali kaldiysa tekrar acar (Discord icin)
#   2) GSB-DpiIzin ile verilen "durdur/baslat" iznini kaldirir
#   3) GSB-Optimize calistirildiysa WiFi karti ayarlarini eski haline getirir
#   4) Istenirse GSB dosyalarini, kisayollarini ve kayitli TC/sifreyi siler
# GoodbyeDPI / SplitWire-Turkey'in kendisine, ayarlarina ve baslangic turune DOKUNMAZ.
#   Kullanim:  GSB-GeriAl.ps1            (sonunda dosyalarin da silinmesini sorar)
#              GSB-GeriAl.ps1 -HepsiniSil (sormadan her seyi siler)
param([string]$Sid, [switch]$HepsiniSil, [string]$Masaustu, [string]$Programlar, [string]$Baslangic)

if (-not $Sid)        { $Sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
if (-not $Masaustu)   { $Masaustu = [Environment]::GetFolderPath('Desktop') }
if (-not $Programlar) { $Programlar = [Environment]::GetFolderPath('Programs') }
if (-not $Baslangic)  { $Baslangic = [Environment]::GetFolderPath('Startup') }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $a = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Sid $Sid -Masaustu `"$Masaustu`" -Programlar `"$Programlar`" -Baslangic `"$Baslangic`""
    if ($HepsiniSil) { $a += ' -HepsiniSil' }
    Start-Process powershell -Verb RunAs -ArgumentList $a
    exit
}

$here = $PSScriptRoot
$gsbDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'GSBWifi'
$pattern = 'goodbyedpi|zapret|winws'
Write-Host '== GSB WiFi: geri alma ==' -ForegroundColor Cyan

# 1) GoodbyeDPI kapali kaldiysa ac
$stateFile = Join-Path $gsbDir 'dpi-durduruldu.txt'
$names = @()
if (Test-Path $stateFile) { $names = @(Get-Content $stateFile | Where-Object { $_ }) }
foreach ($s in Get-Service | Where-Object { $_.Name -match $pattern }) {
    if ($s.Status -ne 'Running' -and ($names -contains $s.Name -or $s.StartType -eq 'Automatic')) {
        try { Start-Service $s.Name -ErrorAction Stop; Write-Host "$($s.Name) acildi." -ForegroundColor Green }
        catch { Write-Host "$($s.Name) acilamadi: $($_.Exception.Message)" -ForegroundColor Red }
    } else { Write-Host "$($s.Name): $($s.Status) (dokunulmadi)" }
}
Remove-Item $stateFile -ErrorAction SilentlyContinue

# 2) Servis iznini kaldir
if (Test-Path "$here\GSB-DpiIzin.ps1") { & "$here\GSB-DpiIzin.ps1" -Geri -Sid $Sid -Sessiz }

# 3) Kart ayarlari (sadece yedek varsa, yani Optimize calistirildiysa)
if (Test-Path (Join-Path $gsbDir 'adaptor-yedek.json')) {
    Write-Host 'WiFi karti ayarlari geri yukleniyor (WiFi birkac saniye kopabilir)...'
    & "$here\GSB-Optimize.ps1" -Geri -Sessiz
} else { Write-Host 'Kart ayarlari hic degistirilmemis (Optimize calistirilmamis).' }

# 4) Dosyalar ve kisayollar
$sil = $HepsiniSil
if (-not $sil) { $sil = (Read-Host 'GSB scriptleri, kisayollari ve kayitli TC/sifre de silinsin mi? (E/H)') -match '^[eEyY]' }
if ($sil) {
    $pidFile = Join-Path $gsbDir 'izleyici.pid'
    if (Test-Path $pidFile) {
        $p = Get-Process -Id ([int](Get-Content $pidFile | Select-Object -First 1)) -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -match 'powershell') { Stop-Process -Id $p.Id -Force; Write-Host 'Izleyici kapatildi.' }
    }
    foreach ($l in @(
        (Join-Path $Masaustu 'GSB Baglan.lnk'), (Join-Path $Masaustu 'GSB Cikis.lnk'),
        (Join-Path $Programlar 'GSB Baglan.lnk'), (Join-Path $Programlar 'GSB Cikis.lnk'),
        (Join-Path $Programlar 'GSB Teshis.lnk'), (Join-Path $Programlar 'GSB WiFi Optimize.lnk'),
        (Join-Path $Programlar 'GSB GoodbyeDPI Izni.lnk'), (Join-Path $Programlar 'GSB Geri Al.lnk'),
        (Join-Path $Baslangic 'GSB Baglan.lnk'))) { Remove-Item $l -ErrorAction SilentlyContinue }
    Remove-Item $gsbDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'GSB dosyalari ve kisayollari silindi.' -ForegroundColor Green
} else { Write-Host 'Dosyalar ve kisayollar yerinde birakildi.' }

Write-Host ''
Write-Host 'Bitti. GoodbyeDPI durumu:' -ForegroundColor Cyan
Get-Service | Where-Object { $_.Name -match $pattern } | ForEach-Object { Write-Host "  $($_.Name): $($_.Status)" }
Read-Host 'Enter'
