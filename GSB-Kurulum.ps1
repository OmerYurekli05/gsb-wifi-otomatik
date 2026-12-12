# GSB-Kurulum.ps1 - Scriptleri kalici klasore kopyalar, TC/sifreyi sifreli kaydeder,
# masaustune ve Baslat menusune "GSB Baglan" / "GSB Cikis" simgelerini ekler.
#   Kurulum:            powershell -ExecutionPolicy Bypass -File .\GSB-Kurulum.ps1
#   Sifre degistirme:   ... -File .\GSB-Kurulum.ps1 -KimlikDegistir
#   Kaldirma:           ... -File .\GSB-Kurulum.ps1 -Kaldir
param([switch]$KimlikDegistir, [switch]$Kaldir, [switch]$OtomatikBaslat, [switch]$OtomatikBaslatma, [switch]$KimlikSorma)

. "$PSScriptRoot\GSB-Ortak.ps1"
Add-Type -AssemblyName System.Drawing

$desktop  = [Environment]::GetFolderPath('Desktop')
$programs = [Environment]::GetFolderPath('Programs')
$startup  = [Environment]::GetFolderPath('Startup')
$links = @(
    (Join-Path $desktop  'GSB Baglan.lnk'), (Join-Path $desktop  'GSB Cikis.lnk'),
    (Join-Path $programs 'GSB Baglan.lnk'), (Join-Path $programs 'GSB Cikis.lnk'),
    (Join-Path $startup  'GSB Baglan.lnk'),
    (Join-Path $programs 'GSB Teshis.lnk'), (Join-Path $programs 'GSB WiFi Optimize.lnk'),
    (Join-Path $programs 'GSB GoodbyeDPI Izni.lnk'), (Join-Path $programs 'GSB Geri Al.lnk')
)

if ($Kaldir) {
    # Izin/kart ayarlarini da geri alan tam kaldirma
    $g = if (Test-Path "$GsbDir\GSB-GeriAl.ps1") { "$GsbDir\GSB-GeriAl.ps1" } else { "$PSScriptRoot\GSB-GeriAl.ps1" }
    & $g -HepsiniSil
    exit
}

if ($KimlikDegistir) {
    if (Set-GsbCredential) { Write-Host 'Kimlik guncellendi.' -ForegroundColor Green }
    exit
}

Write-Host "== GSB WiFi kurulumu ==" -ForegroundColor Cyan

# 1) Scriptleri kalici klasore kopyala
if ((Resolve-Path $PSScriptRoot).Path -ne (Resolve-Path $GsbDir).Path) {
    Get-ChildItem $PSScriptRoot -Filter 'GSB-*.ps1' | Copy-Item -Destination $GsbDir -Force
    Copy-Item (Join-Path $PSScriptRoot 'GSB-Baslat.vbs') $GsbDir -Force
    Copy-Item (Join-Path $PSScriptRoot 'README.md') $GsbDir -Force -ErrorAction SilentlyContinue
}
Save-GsbDefaultConfig
Write-Host "Scriptler: $GsbDir"

# 2) TC / sifre
if ($KimlikSorma) { Write-Host 'TC/sifre ilk "GSB Baglan" tiklamasinda sorulacak.' }
elseif (-not (Test-Path $GsbCredFile)) {
    Write-Host 'Acilan pencereye TC kimlik no ve GSB WiFi sifrenizi girin.'
    Write-Host '(Sifre Windows DPAPI ile sifrelenir; sadece bu bilgisayardaki sizin hesabiniz acabilir.)'
    if (-not (Set-GsbCredential)) { Write-Host 'Kimlik girilmedi; ilk baglantida tekrar sorulacak.' -ForegroundColor Yellow }
}

# 3) Simgeler
$icoOn  = Join-Path $GsbDir 'baglan.ico'
$icoOff = Join-Path $GsbDir 'cikis.ico'
$b1 = New-GsbBitmap ([System.Drawing.Color]::FromArgb(22, 163, 74)) 'wifi' 256; Save-GsbIco $b1 $icoOn;  $b1.Dispose()
$b2 = New-GsbBitmap ([System.Drawing.Color]::FromArgb(220, 38, 38)) 'exit' 256; Save-GsbIco $b2 $icoOff; $b2.Dispose()

# 4) Kisayollar
$ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$wsh = New-Object -ComObject WScript.Shell
function New-Link($path, $script, $icon, $desc, [bool]$visible = $false) {
    $l = $wsh.CreateShortcut($path)
    if ($visible) {
        $l.TargetPath = $ps
        $l.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$GsbDir\$script`""
    } else {
        # Gizli baslatma wscript uzerinden: konsol penceresi/Windows Terminal devri olmaz
        $l.TargetPath = Join-Path $env:WINDIR 'System32\wscript.exe'
        $l.Arguments = "`"$GsbDir\GSB-Baslat.vbs`" $script"
    }
    $l.WorkingDirectory = $GsbDir
    $l.IconLocation = "$icon,0"
    $l.WindowStyle = 1
    $l.Description = $desc
    $l.Save()
}
foreach ($dir in @($desktop, $programs)) {
    New-Link (Join-Path $dir 'GSB Baglan.lnk') 'GSB-Baglan.ps1' $icoOn  'GSB WiFi: baglan ve baglantiyi izle'
    New-Link (Join-Path $dir 'GSB Cikis.lnk')  'GSB-Cikis.ps1'  $icoOff 'GSB WiFi: cikis yap ve baglantiyi kapat'
}
New-Link (Join-Path $programs 'GSB Teshis.lnk') 'GSB-Teshis.ps1' $icoOn 'GSB WiFi: portal teshis raporu' $true
New-Link (Join-Path $programs 'GSB WiFi Optimize.lnk') 'GSB-Optimize.ps1' $icoOn 'GSB WiFi: kart ayarlarini iyilestir (yonetici)' $true
New-Link (Join-Path $programs 'GSB GoodbyeDPI Izni.lnk') 'GSB-DpiIzin.ps1' $icoOn 'GSB girisinde GoodbyeDPI durdurma izni (yonetici, bir kez)' $true
New-Link (Join-Path $programs 'GSB Geri Al.lnk') 'GSB-GeriAl.ps1' $icoOff 'GSB scriptlerinin yaptigi tum degisiklikleri geri al' $true
Write-Host 'Masaustu ve Baslat menusune "GSB Baglan" ve "GSB Cikis" eklendi (Baslat menusunde ayrica Teshis ve Optimize).' -ForegroundColor Green

# 5) Windows acilisinda otomatik baslat
$auto = $null
if ($OtomatikBaslat) { $auto = $true } elseif ($OtomatikBaslatma) { $auto = $false }
else { $auto = (Read-Host 'Windows acildiginda otomatik baslasin mi? (E/H)') -match '^[eEyY]' }
$startLink = Join-Path $startup 'GSB Baglan.lnk'
if ($auto) { New-Link $startLink 'GSB-Baglan.ps1' $icoOn 'GSB WiFi otomatik baglanti'; Write-Host 'Otomatik baslatma acik.' }
else { Remove-Item $startLink -ErrorAction SilentlyContinue }

# 6) GSBWIFI profilini otomatik baglan yap (profil yoksa sessizce gecer)
$cfg = Get-GsbConfig
& netsh wlan set profileparameter name="$($cfg.Ssid)" connectionmode=auto 2>&1 | Out-Null

Write-Host ''
Write-Host 'Bitti. Masaustundeki "GSB Baglan" simgesine tiklayin.' -ForegroundColor Cyan
Write-Host 'Saatin yanindaki simge: yesil=internet var, sari=baglaniyor, kirmizi=yok, gri=baska ag.'
