# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.
<#
Installs a list of apps for everyone on the PC. Runs as an Intune Win32 app with install behavior "System".

Edit the $Apps list here, then paste the same list into Detect-Apps.ps1.
  Id    the exact winget ID. Find it with: winget search <name>
  File  a file that exists only after the app is installed for everyone
  Own   only for apps that a person can install just for themselves: the same file in that person's folder.
        The * stands for every person on the PC.

Apps that are already there are left alone, also when a person installed one just for themselves. The apps this script adds are written to
C:\ProgramData\InstallApps\added.txt, so Uninstall-Apps.ps1 can remove those and nothing else.

Exit codes: 0 = every app is there. 1 = at least one is missing. 1618 = winget isn't ready, so Intune tries again.
#>
$Apps = @(
    @{ Id = '7zip.7zip';           File = 'C:\Program Files\7-Zip\7zFM.exe' }
    @{ Id = 'Google.Chrome';       File = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
       Own = 'C:\Users\*\AppData\Local\Google\Chrome\Application\chrome.exe' }
    @{ Id = 'Microsoft.PowerToys'; File = 'C:\Program Files\PowerToys\PowerToys.exe'
       Own = 'C:\Users\*\AppData\Local\PowerToys\PowerToys.exe' }
    @{ Id = 'Notepad++.Notepad++'; File = 'C:\Program Files\Notepad++\notepad++.exe' }
    @{ Id = 'VideoLAN.VLC';        File = 'C:\Program Files\VideoLAN\VLC\vlc.exe' }
)

# Intune starts scripts in 32-bit PowerShell. Start again in 64-bit.
if ($env:PROCESSOR_ARCHITEW6432) {
    & "$env:WINDIR\SysNative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath
    exit $LASTEXITCODE
}

$Folder = 'C:\ProgramData\InstallApps'
New-Item -ItemType Directory -Force -Path $Folder | Out-Null
$Added = Join-Path $Folder 'added.txt'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
Start-Transcript -Path (Join-Path $Folder "install-$Stamp.log") | Out-Null

# The System account has no "winget" command, so find the program itself. Use the newest version.
$Winget = Get-ChildItem 'C:\Program Files\WindowsApps' -Directory -Filter 'Microsoft.DesktopAppInstaller_*__8wekyb3d8bbwe' -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '_(x64|arm64)__' -and (Test-Path (Join-Path $_.FullName 'winget.exe')) } |
    Sort-Object { [version]($_.Name -split '_')[1] } -Descending |
    Select-Object -First 1 |
    ForEach-Object { Join-Path $_.FullName 'winget.exe' }
if (-not $Winget) {
    Write-Output 'winget is not on this PC yet. Intune will try again.'
    Stop-Transcript | Out-Null
    exit 1618
}

# winget needs Microsoft's Visual C++ files, which the System account doesn't find by itself. Point to them.
$Type = if ($Winget -match '_arm64__') { 'arm64' } else { 'x64' }
$Runtime = Get-ChildItem 'C:\Program Files\WindowsApps' -Directory -Filter "Microsoft.VCLibs.140.00.UWPDesktop_*_${Type}__8wekyb3d8bbwe" -ErrorAction SilentlyContinue |
    Sort-Object { [version]($_.Name -split '_')[1] } -Descending |
    Select-Object -First 1
if ($Runtime) { $env:PATH = "$($Runtime.FullName);$env:PATH" }

foreach ($App in $Apps) {
    if (Test-Path $App.File) {
        Write-Output "$($App.Id): already there"
        continue
    }
    if ($App.Own -and (Test-Path $App.Own)) {
        Write-Output "$($App.Id): somebody's own copy, left alone"
        continue
    }
    Write-Output "$($App.Id): installing"
    & $Winget install --id $App.Id --exact --source winget --scope machine --silent `
        --accept-package-agreements --accept-source-agreements --disable-interactivity
    Write-Output "$($App.Id): winget finished with code $LASTEXITCODE"
    if (Test-Path $App.File) { Add-Content -Path $Added -Value $App.Id }
}

$Missing = @($Apps | Where-Object { -not (Test-Path $_.File) -and -not ($_.Own -and (Test-Path $_.Own)) } | ForEach-Object { $_.Id })
if ($Missing.Count -gt 0) {
    Write-Output "Missing: $($Missing -join ', ')"
    Stop-Transcript | Out-Null
    exit 1
}
Write-Output 'Every app is there.'
Stop-Transcript | Out-Null
exit 0
