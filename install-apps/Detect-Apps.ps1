# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.
# Tells Intune whether every app is on the PC. Upload this file in the app's detection rules.
# Intune counts the app as installed only when this script writes a line and ends with code 0.
# Keep this list the same as the one in Install-Apps.ps1.
$Apps = @(
    @{ Id = '7zip.7zip';           File = 'C:\Program Files\7-Zip\7zFM.exe' }
    @{ Id = 'Google.Chrome';       File = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
       Own = 'C:\Users\*\AppData\Local\Google\Chrome\Application\chrome.exe' }
    @{ Id = 'Microsoft.PowerToys'; File = 'C:\Program Files\PowerToys\PowerToys.exe'
       Own = 'C:\Users\*\AppData\Local\PowerToys\PowerToys.exe' }
    @{ Id = 'Notepad++.Notepad++'; File = 'C:\Program Files\Notepad++\notepad++.exe' }
    @{ Id = 'VideoLAN.VLC';        File = 'C:\Program Files\VideoLAN\VLC\vlc.exe' }
)
foreach ($App in $Apps) {
    if (Test-Path $App.File) { continue }
    # Somebody's own copy counts too. Install-Apps.ps1 leaves it alone.
    if ($App.Own -and (Test-Path $App.Own)) { continue }
    exit 1
}
Write-Output "All $($Apps.Count) apps are there"
exit 0
