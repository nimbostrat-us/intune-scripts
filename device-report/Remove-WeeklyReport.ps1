# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.
#Requires -Version 5.1
#Requires -RunAsAdministrator
#Requires -Modules Microsoft.Graph.Authentication

<#
.SYNOPSIS
Takes away what Install-WeeklyReport.ps1 made: the task, the app registration, the certificate and the program folder.

.DESCRIPTION
Your reports stay where they are. The module Microsoft.Graph.Authentication also stays, because other scripts may use it.
#>
[CmdletBinding()]
param(
    [string]$Account    # the administrator to sign in with, such as admin@contoso.com: helps when this PC knows several accounts
)
$ErrorActionPreference = 'Stop'
$name = 'Weekly device report'
$program = Join-Path $env:ProgramFiles 'WeeklyDeviceReport'

$task = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
if (-not $task) { throw "There is no task '$name' on this PC." }
$arguments = $task.Actions[0].Arguments
$tenantId = [regex]::Match($arguments, '-TenantId (\S+)').Groups[1].Value
$clientId = [regex]::Match($arguments, '-ClientId (\S+)').Groups[1].Value
$thumbprint = [regex]::Match($arguments, '-CertificateThumbprint (\S+)').Groups[1].Value
if (-not ($tenantId -and $clientId -and $thumbprint)) { throw 'The task was changed, so this script can not tell which app registration to remove.' }

Write-Output 'Sign in as an administrator who can delete app registrations.'
$signIn = @{ TenantId = $tenantId; Scopes = 'Application.ReadWrite.All'; ContextScope = 'Process'; NoWelcome = $true }
if ($Account) { $signIn.LoginHint = $Account }
Connect-MgGraph @signIn
$signedInAs = (Get-MgContext).Account
Write-Output "Signed in as $signedInAs."
try {
    # The app is found by its ID, so an app with the same name is never touched
    $app = (Invoke-MgGraphRequest -Method GET -OutputType PSObject -Uri "v1.0/applications?`$filter=appId eq '$clientId'&`$select=id,displayName").value
    if ($app) {
        Invoke-MgGraphRequest -Method DELETE -Uri "v1.0/applications/$($app[0].id)" | Out-Null
        Write-Output "Removed the app registration '$($app[0].displayName)'."
    } else {
        Write-Output 'The app registration was already gone.'
    }
} catch {
    if ("$_" -match 'Forbidden|Insufficient privileges') { throw "$signedInAs may not delete app registrations. Nothing was removed. Run this again with -Account and an administrator's sign-in name." }
    throw
} finally { Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null }

if (Test-Path "Cert:\LocalMachine\My\$thumbprint") { Remove-Item "Cert:\LocalMachine\My\$thumbprint" -DeleteKey }
Unregister-ScheduledTask -TaskName $name -Confirm:$false
if (Test-Path "$program\New-DeviceReport.ps1") { Remove-Item "$program\New-DeviceReport.ps1" }
if ((Test-Path $program) -and -not (Get-ChildItem $program -Force)) { Remove-Item $program }
Write-Output 'Done. The weekly report is removed. Your saved reports are still there.'
