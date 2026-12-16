# GSB-Cikis.ps1 - Izleyiciyi durdurur, GSB portalindan cikis yapar ve WiFi'yi keser.
param([switch]$Sessiz)   # -Sessiz: mesaj kutusu gosterme

. "$PSScriptRoot\GSB-Ortak.ps1"
Add-Type -AssemblyName System.Windows.Forms
$cfg = Get-GsbConfig

function Show-Msg($t) { if (-not $Sessiz) { Show-GsbMessage $t } else { Write-Output $t } }

$running = $null
if (Test-Path $GsbPidFile) {
    $procId = [int](Get-Content $GsbPidFile -ErrorAction SilentlyContinue | Select-Object -First 1)
    $running = Get-Process -Id $procId -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'powershell|pwsh' }
}

if ($running) {
    # Izleyici kendi portal oturum cerezleriyle cikis yapsin
    New-Item -ItemType File -Path $GsbStopFlag -Force | Out-Null
    if ($running.WaitForExit(90000)) {
        $res = Get-Content $GsbLogFile -Tail 6 -ErrorAction SilentlyContinue | Where-Object { $_ -match 'Portal cikisi:' } | Select-Object -Last 1
        $portal = if ($res -match 'True$') { 'portal oturumu kapatildi' } else { 'portal oturumu kapatilamadi ya da GSB aginda degilsiniz (gunluge bakin)' }
        $wifi = if (Get-Content $GsbLogFile -Tail 6 -ErrorAction SilentlyContinue | Where-Object { $_ -match 'netsh wlan disconnect' }) { ', WiFi kesildi' } else { '' }
        Show-Msg "Cikis yapildi: izleme durdu, $portal$wifi."
        exit 0
    }
    Write-GsbLog 'Izleyici 90 sn icinde kapanmadi, zorla durduruluyor.'
    Stop-Process -Id $running.Id -Force -ErrorAction SilentlyContinue
    Remove-Item $GsbPidFile, $GsbStopFlag -ErrorAction SilentlyContinue
    [void](Restore-GsbDpiIfNeeded)
}

$ok = Invoke-GsbLogout $cfg $null
[void](Restore-GsbDpiIfNeeded)
if ($cfg.DisconnectWifiOnExit) { Disconnect-GsbWifi $cfg }
if ($ok) { Show-Msg 'Cikis yapildi (portal oturumu kapatildi).' }
else { Show-Msg "Portal oturumu kapatilamadi ya da zaten kapaliydi. Ayrintilar: $GsbLogFile" }
