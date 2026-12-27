# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.
#Requires -Version 5.1
#Requires -RunAsAdministrator

<#
.SYNOPSIS
Sets up the device and software report so that it runs every week without a sign-in.

.DESCRIPTION
Run this once, on a PC or server that is on at the time of the report. It:
  1. installs Microsoft's PowerShell module Microsoft.Graph.Authentication, if it is missing
  2. asks an administrator to sign in once
  3. makes a certificate on this PC (its private key can't be exported)
  4. makes an app registration that can only read Intune devices and their software
  5. copies New-DeviceReport.ps1 to C:\Program Files\WeeklyDeviceReport
  6. makes a scheduled task that runs the report every week
  7. makes the first report, to check that everything works

Remove-WeeklyReport.ps1 takes all of it away again, except the module and the reports.
#>
[CmdletBinding()]
param(
    [string]$OutputFolder = 'C:\DeviceReports',
    [string]$TenantId,   # your tenant ID, if you manage more than one: the setup stops when you sign in to another one
    [string]$Account,    # the administrator to sign in with, such as admin@contoso.com: helps when this PC knows several accounts
    [ValidateSet('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')][string]$Day = 'Monday',
    [string]$Time = '06:00',
    [ValidateSet('Pro', 'Enterprise')][string]$WindowsEdition = 'Pro'
)
$ErrorActionPreference = 'Stop'
$name = 'Weekly device report'
$program = Join-Path $env:ProgramFiles 'WeeklyDeviceReport'
$OutputFolder = $OutputFolder.TrimEnd('\')
$at = [datetime]::ParseExact($Time, 'HH:mm', [Globalization.CultureInfo]::InvariantCulture)
$report = Join-Path $PSScriptRoot 'New-DeviceReport.ps1'
if (-not (Test-Path $report)) { throw 'Put New-DeviceReport.ps1 in the same folder as this script.' }
if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) { throw "The task '$name' already exists. Run Remove-WeeklyReport.ps1 first." }

# 1. Module, for all users, because the task doesn't run as you
$shared = Get-Module Microsoft.Graph.Authentication -ListAvailable | Where-Object { $_.ModuleBase -like "$env:ProgramFiles\*" }
if (-not $shared) {
    Write-Output 'Installing the module Microsoft.Graph.Authentication...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $provider = if ($PSVersionTable.PSVersion.Major -lt 6) { Get-PackageProvider NuGet -ListAvailable -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge '2.8.5.201' } } else { 'not needed' }
    if (-not $provider) { Install-PackageProvider NuGet -MinimumVersion 2.8.5.201 -Scope AllUsers -Force | Out-Null }
    Install-Module Microsoft.Graph.Authentication -Repository PSGallery -Scope AllUsers -Force
}

# 2. Sign in
Write-Output 'Sign in as a Global Administrator, or as an administrator who can register apps and grant permissions.'
$signIn = @{ Scopes = 'Application.ReadWrite.All', 'AppRoleAssignment.ReadWrite.All'; ContextScope = 'Process'; NoWelcome = $true }
if ($TenantId) { $signIn.TenantId = $TenantId }
if ($Account) { $signIn.LoginHint = $Account }
Connect-MgGraph @signIn
$signedInTenant = (Get-MgContext).TenantId
Write-Output "Signed in as $((Get-MgContext).Account)."
if ($TenantId -and $signedInTenant -ne $TenantId) {
    Disconnect-MgGraph | Out-Null
    throw 'You signed in to a different tenant. Nothing was changed there.'
}

$cert = $null; $app = $null
try {
    # 3. Certificate, valid for two years
    $cert = New-SelfSignedCertificate -Subject "CN=$name" -CertStoreLocation Cert:\LocalMachine\My -KeyExportPolicy NonExportable `
        -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 -NotAfter (Get-Date).AddYears(2)

    # 4. App registration with one read permission
    $graph = Invoke-MgGraphRequest -Method GET -OutputType PSObject -Uri "v1.0/servicePrincipals(appId='00000003-0000-0000-c000-000000000000')?`$select=id,appRoles"
    $role = $graph.appRoles | Where-Object { $_.value -eq 'DeviceManagementManagedDevices.Read.All' -and $_.allowedMemberTypes -contains 'Application' }
    $app = Invoke-MgGraphRequest -Method POST -OutputType PSObject -Uri 'v1.0/applications' -ContentType 'application/json' -Body (@{
        displayName            = $name
        signInAudience         = 'AzureADMyOrg'
        keyCredentials         = @(@{ type = 'AsymmetricX509Cert'; usage = 'Verify'; key = [Convert]::ToBase64String($cert.RawData) })
        requiredResourceAccess = @(@{ resourceAppId = '00000003-0000-0000-c000-000000000000'; resourceAccess = @(@{ id = $role.id; type = 'Role' }) })
    } | ConvertTo-Json -Depth 6)

    # A new app can take a few seconds to show up everywhere, so these two steps try again
    function Invoke-WithRetry([scriptblock]$Step) {
        for ($try = 1; ; $try++) {
            try { return & $Step } catch { if ($try -ge 6) { throw }; Start-Sleep -Seconds 10 }
        }
    }
    $principal = Invoke-WithRetry { Invoke-MgGraphRequest -Method POST -OutputType PSObject -Uri 'v1.0/servicePrincipals' -ContentType 'application/json' -Body (@{ appId = $app.appId } | ConvertTo-Json) }
    Invoke-WithRetry { Invoke-MgGraphRequest -Method POST -Uri "v1.0/servicePrincipals/$($principal.id)/appRoleAssignments" -ContentType 'application/json' -Body (@{ principalId = $principal.id; resourceId = $graph.id; appRoleId = $role.id } | ConvertTo-Json) } | Out-Null

    # 5. Files. Only administrators can change files in Program Files.
    New-Item -ItemType Directory -Path $program -Force | Out-Null
    Copy-Item $report $program -Force
    Unblock-File (Join-Path $program 'New-DeviceReport.ps1')
    if (Test-Path $OutputFolder) {
        Write-Output "$OutputFolder already exists, so its permissions stay as they are. The reports list your users and devices: check who can open the folder."
    } else {
        # The reports list users and devices, so only administrators, the system and you can open the folder
        New-Item -ItemType Directory -Path $OutputFolder | Out-Null
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        icacls $OutputFolder /inheritance:r /grant '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' "*${me}:(OI)(CI)RX" | Out-Null
        if ($LASTEXITCODE) { throw "Could not set permissions on $OutputFolder." }
    }

    # 6. Task
    $arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$program\New-DeviceReport.ps1`" -OutputFolder `"$OutputFolder`" -TenantId $signedInTenant -ClientId $($app.appId) -CertificateThumbprint $($cert.Thumbprint) -WindowsEdition $WindowsEdition"
    Register-ScheduledTask -TaskName $name -Description 'Makes the weekly Intune device and software report.' `
        -Action (New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $arguments) `
        -Trigger (New-ScheduledTaskTrigger -Weekly -DaysOfWeek $Day -At $at) `
        -Principal (New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest) `
        -Settings (New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2)) | Out-Null
} catch {
    # Take back the app registration and the certificate
    $problem = $_
    if ($app) { try { Invoke-MgGraphRequest -Method DELETE -Uri "v1.0/applications/$($app.id)" | Out-Null } catch { Write-Warning "Delete the app registration '$name' yourself." } }
    if ($cert) { Remove-Item "Cert:\LocalMachine\My\$($cert.Thumbprint)" -DeleteKey -ErrorAction SilentlyContinue }
    throw $problem
} finally {
    Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null
}

# 7. First report. A new permission can take a few minutes to work. The report keeps trying by itself.
Write-Output 'Setup is done. Making the first report, which can take a few minutes...'
Start-ScheduledTask -TaskName $name
do { Start-Sleep -Seconds 5 } while ((Get-ScheduledTask -TaskName $name).State -eq 'Running')
$worked = (Get-ScheduledTaskInfo -TaskName $name).LastTaskResult -eq 0
if ($worked) {
    Write-Output "Done. The first report is in $OutputFolder. The next one comes on $Day at $Time, and then every week."
} else {
    Write-Warning "The first report didn't work. The reason is in $OutputFolder\errors.txt. To try again: Start-ScheduledTask -TaskName '$name'"
}
