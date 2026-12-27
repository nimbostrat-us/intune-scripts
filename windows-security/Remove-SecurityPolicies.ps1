# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.

<#
.SYNOPSIS
Deletes the policies that New-SecurityPolicies.ps1 made, and nothing else.

.DESCRIPTION
It reads created-policies.csv, shows each policy with its assignments, and asks before it deletes one.
A policy that was renamed in the meantime is left alone.

PCs that already had a policy may keep some of its settings after it's gone. To change a setting back
on those PCs, set the value you want in a policy first, and delete that policy later.

.EXAMPLE
.\Remove-SecurityPolicies.ps1 -WhatIf       shows what it would delete, and changes nothing
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param([string]$Account)   # the administrator to sign in with, such as admin@contoso.com: helps when this PC knows several accounts
$ErrorActionPreference = 'Stop'
$preview = [bool]$WhatIfPreference; $WhatIfPreference = $false; $ConfirmPreference = 'High'   # -WhatIf and -Confirm count only where a policy is deleted
$list = Join-Path $PSScriptRoot 'created-policies.csv'
$graph = 'beta/deviceManagement/configurationPolicies'
$plain = if ($PSVersionTable.PSVersion.Major -lt 6) { @{ NoTypeInformation = $true } } else { @{} }
if (-not (Test-Path $list)) { throw 'created-policies.csv is missing, so there is nothing to remove.' }
$left = @(Import-Csv $list)
$tenant = @($left.TenantId | Sort-Object -Unique)
if ($tenant.Count -ne 1) { throw 'created-policies.csv has policies from more than one tenant. Split it into one file for each tenant first.' }

Import-Module Microsoft.Graph.Authentication
$signIn = @{ Scopes = 'DeviceManagementConfiguration.ReadWrite.All'; TenantId = $tenant[0]; NoWelcome = $true; ContextScope = 'Process' }
if ($Account) { $signIn.LoginHint = $Account }
Connect-MgGraph @signIn
try {
    if ((Get-MgContext).TenantId -ne $tenant[0]) { throw 'You signed in to another tenant. Nothing was changed.' }
    foreach ($p in $left) {
        $now = $null
        try { $now = Invoke-MgGraphRequest -Method GET -Uri "$graph/$($p.Id)?`$expand=assignments" -OutputType PSObject }
        catch { if ("$($_.Exception.Message) $($_.ErrorDetails.Message)" -notmatch 'NotFound|404') { throw } }
        if ($now -and $now.name -ne $p.Name) { "Left alone, because it now has another name: $($now.name)"; continue }
        if ($now) {
            $count = @($now.assignments).Count
            $text = if ($count) { "$($p.Name), ASSIGNED to $count group(s)" } else { "$($p.Name), not assigned" }
            if ($preview) { "What if: would delete $text"; continue }
            if (-not $PSCmdlet.ShouldProcess($text, 'Delete the policy')) { continue }
            Invoke-MgGraphRequest -Method DELETE -Uri "$graph/$($p.Id)" | Out-Null
            "Deleted: $($p.Name)"
        }
        else { "Already gone: $($p.Name)" }
        if ($preview) { continue }
        $left = @($left | Where-Object Id -ne $p.Id)
        if ($left) { $left | Export-Csv $list @plain -Encoding UTF8 } else { Remove-Item $list }
    }
}
finally { Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null }
