# GSB-Optimize.ps1 - (Yonetici olarak calistirin) WiFi kartini kalabalik yurt agi icin ayarlar.
# Eski degerler yedeklenir; geri almak icin:  .\GSB-Optimize.ps1 -Geri
# Yapilanlar (Intel AX211 icin test edilen ayar adlariyla; kartta yoksa atlanir):
#   - Tercih edilen bant: 5 GHz  (2.4 GHz yurtta cok kalabalik ve yavas)
#   - MIMO guc tasarrufu: kapali (No SMPS)
#   - Dolasim (roaming) agresifligi: Orta-Dusuk -> ayni AP'ye yapisik kalir, kopmalar azalir
#   - Pil/AC'de kablosuz adaptor guc tasarrufu: Maksimum performans
#   - Windows'un karti uyutmasi: kapali
# Not: Kart ayari degisince WiFi 2-3 sn kopar, izleyici kendisi geri baglar.
param([switch]$Geri, [switch]$Sessiz)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $a = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($Geri) { $a += ' -Geri' }
    Start-Process powershell -Verb RunAs -ArgumentList $a
    exit
}

$dir = Join-Path $env:USERPROFILE 'GSBWifi'
if (-not (Test-Path $dir)) { New-Item -ItemType Directory $dir | Out-Null }
$backup = Join-Path $dir 'adaptor-yedek.json'
$ad = Get-NetAdapter | Where-Object { $_.PhysicalMediaType -match '802\.11' -or $_.InterfaceDescription -match 'Wi-?Fi|Wireless' } | Select-Object -First 1
if (-not $ad) { Write-Host 'WiFi karti bulunamadi.' -ForegroundColor Red; $(if (-not $Sessiz) { Read-Host 'Enter' }); exit 1 }
Write-Host "Kart: $($ad.Name) - $($ad.InterfaceDescription)"

$SUB = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'   # Wireless Adapter Settings
$SET = '12bbebe6-58d6-4636-95bb-3217ef867c1a'   # Power Saving Mode

if ($Geri) {
    if (-not (Test-Path $backup)) { Write-Host 'Yedek yok.' -ForegroundColor Yellow; $(if (-not $Sessiz) { Read-Host 'Enter' }); exit }
    $b = Get-Content $backup -Raw | ConvertFrom-Json
    foreach ($p in $b.Props) {
        try { Set-NetAdapterAdvancedProperty -Name $ad.Name -RegistryKeyword $p.Key -DisplayValue $p.Value -NoRestart; Write-Host "Geri: $($p.Key) = $($p.Value)" } catch { Write-Host "Atlandi: $($p.Key)" }
    }
    if ($null -ne $b.PowerAC) { powercfg /setacvalueindex SCHEME_CURRENT $SUB $SET $b.PowerAC }
    if ($null -ne $b.PowerDC) { powercfg /setdcvalueindex SCHEME_CURRENT $SUB $SET $b.PowerDC }
    powercfg /setactive SCHEME_CURRENT
    if ($b.PmEnabled) { try { Enable-NetAdapterPowerManagement -Name $ad.Name -NoRestart } catch {} }
    Restart-NetAdapter -Name $ad.Name
    Remove-Item $backup
    Write-Host 'Eski ayarlar geri yuklendi.' -ForegroundColor Green
    $(if (-not $Sessiz) { Read-Host 'Enter' }); exit
}

$want = [ordered]@{
    RoamingPreferredBandType = '5GHz band$'     # "3. Prefer 5GHz band"
    MIMOPowerSaveMode        = '^No SMPS$'
    RoamAggressiveness       = 'Medium-low'
}
$props = @()
foreach ($k in $want.Keys) {
    $p = Get-NetAdapterAdvancedProperty -Name $ad.Name -RegistryKeyword $k -ErrorAction SilentlyContinue
    if (-not $p) { Write-Host "Kartta yok, atlandi: $k"; continue }
    $target = $p.ValidDisplayValues | Where-Object { $_ -match $want[$k] } | Select-Object -First 1
    if (-not $target) { Write-Host "Uygun deger yok, atlandi: $k"; continue }
    $props += [pscustomobject]@{ Key = $k; Value = $p.DisplayValue }
    if ($p.DisplayValue -ne $target) {
        Set-NetAdapterAdvancedProperty -Name $ad.Name -RegistryKeyword $k -DisplayValue $target -NoRestart
        Write-Host "$($p.DisplayName): $($p.DisplayValue) -> $target"
    } else { Write-Host "$($p.DisplayName) zaten $target" }
}

function Get-PowerIdx([string]$which) {
    $q = powercfg /q SCHEME_CURRENT $SUB $SET | Out-String
    $m = [regex]::Match($q, "(?i)Current $which Power Setting Index:\s*0x([0-9a-f]+)")
    if ($m.Success) { return [Convert]::ToInt32($m.Groups[1].Value, 16) } else { return $null }
}
$pm = Get-NetAdapterPowerManagement -Name $ad.Name -ErrorAction SilentlyContinue
$bk = [pscustomobject]@{
    Props     = $props
    PowerAC   = Get-PowerIdx 'AC'
    PowerDC   = Get-PowerIdx 'DC'
    PmEnabled = [bool]($pm -and $pm.AllowComputerToTurnOffDevice -eq 'Enabled')
}
if (-not (Test-Path $backup)) { $bk | ConvertTo-Json -Depth 4 | Set-Content $backup -Encoding UTF8 }

powercfg /setacvalueindex SCHEME_CURRENT $SUB $SET 0
powercfg /setdcvalueindex SCHEME_CURRENT $SUB $SET 0
powercfg /setactive SCHEME_CURRENT
Write-Host 'Kablosuz guc tasarrufu: Maksimum performans'

if ($pm -and $pm.AllowComputerToTurnOffDevice -eq 'Enabled') {
    try { $pm.AllowComputerToTurnOffDevice = 'Disabled'; $pm | Set-NetAdapterPowerManagement -NoRestart; Write-Host 'Kartin uyutulmasi kapatildi.' } catch { Write-Host "Guc yonetimi degistirilemedi: $($_.Exception.Message)" }
}

Write-Host 'Kart yeniden baslatiliyor (birkac saniye kopma normal)...'
Restart-NetAdapter -Name $ad.Name
Write-Host "Tamam. Yedek: $backup   Geri almak: GSB-Optimize.ps1 -Geri" -ForegroundColor Green
$(if (-not $Sessiz) { Read-Host 'Enter' })
