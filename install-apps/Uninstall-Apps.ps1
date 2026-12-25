# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.
# Removes the apps that Install-Apps.ps1 added. Apps that were there before are left alone.
if ($env:PROCESSOR_ARCHITEW6432) {
    & "$env:WINDIR\SysNative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath
    exit $LASTEXITCODE
}

$Folder = 'C:\ProgramData\InstallApps'
$Added = Join-Path $Folder 'added.txt'
if (-not (Test-Path $Added)) { exit 0 }
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
Start-Transcript -Path (Join-Path $Folder "uninstall-$Stamp.log") | Out-Null

$Winget = Get-ChildItem 'C:\Program Files\WindowsApps' -Directory -Filter 'Microsoft.DesktopAppInstaller_*__8wekyb3d8bbwe' -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '_(x64|arm64)__' -and (Test-Path (Join-Path $_.FullName 'winget.exe')) } |
    Sort-Object { [version]($_.Name -split '_')[1] } -Descending |
    Select-Object -First 1 |
    ForEach-Object { Join-Path $_.FullName 'winget.exe' }
if (-not $Winget) {
    Write-Output 'winget is not on this PC. Intune will try again.'
    Stop-Transcript | Out-Null
    exit 1618
}

# winget needs Microsoft's Visual C++ files, which the System account doesn't find by itself. Point to them.
$Type = if ($Winget -match '_arm64__') { 'arm64' } else { 'x64' }
$Runtime = Get-ChildItem 'C:\Program Files\WindowsApps' -Directory -Filter "Microsoft.VCLibs.140.00.UWPDesktop_*_${Type}__8wekyb3d8bbwe" -ErrorAction SilentlyContinue |
    Sort-Object { [version]($_.Name -split '_')[1] } -Descending |
    Select-Object -First 1
if ($Runtime) { $env:PATH = "$($Runtime.FullName);$env:PATH" }

$Left = @()
foreach ($Id in @(Get-Content $Added | Where-Object { $_ } | Select-Object -Unique)) {
    & $Winget uninstall --id $Id --exact --source winget --scope machine --silent --accept-source-agreements --disable-interactivity
    Write-Output "${Id}: winget finished with code $LASTEXITCODE"
    # -1978335212 means winget didn't find the app, so someone already removed it.
    if ($LASTEXITCODE -notin 0, -1978335212) { $Left += $Id }
}

# Keep the apps that failed on the list, so the next try finds them.
if ($Left.Count -gt 0) {
    Set-Content -Path $Added -Value $Left
    Write-Output "Not removed: $($Left -join ', ')"
    Stop-Transcript | Out-Null
    exit 1
}
Remove-Item $Added
Stop-Transcript | Out-Null
exit 0
