# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.

<#
.SYNOPSIS
Makes four Windows security policies in Intune from the list in settings.csv. No device gets them until you assign them.

.DESCRIPTION
  1. reads settings.csv, where each line is one setting in plain words
  2. asks an administrator to sign in
  3. checks that Intune knows every setting and value
  4. looks for settings that another settings catalog or endpoint security policy already sets, and leaves those out
  5. makes the policies, without assigning them to anyone
  6. saves their names and IDs in created-policies.csv, which Remove-SecurityPolicies.ps1 uses

It never changes a policy that already exists.

.EXAMPLE
.\New-SecurityPolicies.ps1 -WhatIf       shows what it would make, and changes nothing

.EXAMPLE
.\New-SecurityPolicies.ps1 -Policy Firewall, 'Defender Antivirus'       makes only these two
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('Windows security', 'Defender Antivirus', 'Firewall', 'Attack surface reduction')]
    [string[]]$Policy = @('Windows security', 'Defender Antivirus', 'Firewall', 'Attack surface reduction'),
    [string]$Prefix = 'Security - ',   # goes in front of each policy's name
    [string]$TenantId,                 # your tenant ID, if you manage more than one: the script stops when you sign in to another one
    [string]$Account,                  # the administrator to sign in with, such as admin@contoso.com: helps when this PC knows several accounts
    [switch]$IncludeExisting           # also sets what another policy already sets
)
$ErrorActionPreference = 'Stop'
$preview = [bool]$WhatIfPreference; $WhatIfPreference = $false; $ConfirmPreference = 'High'   # -WhatIf and -Confirm count only where a policy is made
$list = Join-Path $PSScriptRoot 'created-policies.csv'
$graph = 'beta/deviceManagement'       # Intune offers these policies only in Graph's beta version
$plain = if ($PSVersionTable.PSVersion.Major -lt 6) { @{ NoTypeInformation = $true } } else { @{} }
$type = '#microsoft.graph.deviceManagementConfiguration'

$csv = Join-Path $PSScriptRoot 'settings.csv'
$between = if ((Get-Content $csv -TotalCount 1) -match ';') { ';' } else { ',' }   # Excel saves with semicolons in some countries
$rows = @(Import-Csv $csv -Delimiter $between | Where-Object { $Policy -contains $_.Policy })
if (-not $rows) { throw 'settings.csv has no settings for these policies.' }
$twice = @($rows | Group-Object Id | Where-Object Count -gt 1)
if ($twice) { throw "settings.csv has a setting twice: $($twice.Name -join ', ')" }

# Attack surface reduction rules belong to a group. Every other setting below another one needs that line too.
$alone = @($rows | Where-Object { $_.Under -and $_.Under -notin $rows.Id -and $_.Under -notlike '*_attacksurfacereductionrules' })
if ($alone) { throw "settings.csv has '$($alone[0].What)', but not the line it belongs to ($($alone[0].Under)). Keep both or delete both." }

if (-not (Get-Module -ListAvailable Microsoft.Graph.Authentication)) {
    throw "Microsoft's module is missing. Install it with: Install-Module Microsoft.Graph.Authentication -Scope CurrentUser"
}
Import-Module Microsoft.Graph.Authentication

function Get-All([string]$Uri) {
    while ($Uri) {
        $page = Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject
        $page.value
        $Uri = $page.'@odata.nextLink'
    }
}

# Every setting ID in a policy, also those below another setting
function Get-SettingId($Instance) {
    foreach ($i in $Instance) {
        if (-not $i) { continue }
        $i.settingDefinitionId
        Get-SettingId $i.choiceSettingValue.children
        foreach ($g in $i.groupSettingCollectionValue) { Get-SettingId $g.children }
    }
}

function New-Instance($Row, $All) {
    if ($Row.Type -eq 'number') {
        return @{ '@odata.type' = "${type}SimpleSettingInstance"; settingDefinitionId = $Row.Id
            simpleSettingValue = @{ '@odata.type' = "${type}IntegerSettingValue"; value = [int]$Row.Value } }
    }
    $below = @($All | Where-Object Under -eq $Row.Id | ForEach-Object { New-Instance $_ $All })
    @{ '@odata.type' = "${type}ChoiceSettingInstance"; settingDefinitionId = $Row.Id
        choiceSettingValue = @{ '@odata.type' = "${type}ChoiceSettingValue"; value = "$($Row.Id)_$($Row.Value)"; children = $below } }
}

$signIn = @{ Scopes = 'DeviceManagementConfiguration.ReadWrite.All'; NoWelcome = $true; ContextScope = 'Process' }
if ($TenantId) { $signIn.TenantId = $TenantId }
if ($Account) { $signIn.LoginHint = $Account }
Connect-MgGraph @signIn
try {
    $context = Get-MgContext
    if ($TenantId -and $context.TenantId -ne $TenantId) { throw 'You signed in to another tenant. Nothing was changed.' }

    # Does Intune know every setting and value?
    $n = 0
    foreach ($row in $rows) {
        $n++; Write-Progress -Activity 'Checking the settings' -Status $row.What -PercentComplete (100 * $n / $rows.Count)
        try { $known = Invoke-MgGraphRequest -Method GET -Uri "$graph/configurationSettings/$($row.Id)" -OutputType PSObject }
        catch { throw "Intune doesn't know the setting '$($row.What)' ($($row.Id)). Nothing was changed. $($_.Exception.Message)" }
        if ($row.Type -eq 'choice') {
            $option = @($known.options.itemId | Where-Object { $_ -eq "$($row.Id)_$($row.Value)" })
            if (-not $option) { throw "Intune doesn't know the value '$($row.Value)' for '$($row.What)'. Nothing was changed." }
            $row.Value = $option[0].Substring($row.Id.Length + 1)   # Intune's own spelling, because Excel turns true into TRUE
        }
    }
    Write-Progress -Activity 'Checking the settings' -Completed

    # What do other policies set already?
    $existing = @(Get-All "$graph/configurationPolicies?`$select=id,name,platforms,isAssigned" | Where-Object platforms -match 'windows10')
    $same = @($existing | Where-Object { $_.name -in ($Policy | ForEach-Object { "$Prefix$_" }) })
    if ($same) { throw "These policies already exist: $($same.name -join ', '). Nothing was changed. Remove them first, or use another -Prefix." }
    $setBy = @{}
    foreach ($p in $existing) {
        foreach ($id in Get-SettingId (Get-All "$graph/configurationPolicies/$($p.id)/settings").settingInstance) {
            if (-not $setBy[$id]) { $setBy[$id] = if ($p.isAssigned) { $p.name } else { "$($p.name) (not assigned to anyone)" } }
        }
    }
    # A setting with others below it is left out together with them
    $found = @($rows | Where-Object { $setBy[$_.Id] })
    $family = @($found.Id) + @($found.Under | Where-Object { $_ -in $rows.Id })
    $leftOut = @($rows | Where-Object { $_.Id -in $family -or $_.Under -in $family } | Where-Object { $_.Id })
    if ($leftOut) {
        if ($IncludeExisting) { 'Another policy already sets these. They are included anyway:' } else { 'Left out, because another policy already sets these:' }
        $leftOut | Select-Object Policy, What, @{ n = 'Already in'; e = { if ($setBy[$_.Id]) { $setBy[$_.Id] } else { 'Belongs to a setting next to it' } } } | Format-Table -AutoSize -Wrap | Out-String -Width 160
        if (-not $IncludeExisting) { $rows = @($rows | Where-Object Id -notin $leftOut.Id) }
    }

    $result = foreach ($name in $Policy) {
        $mine = @($rows | Where-Object Policy -eq $name)
        if (-not $mine) { [pscustomobject]@{ Policy = "$Prefix$name"; Settings = 0; Result = 'Not needed, all settings are already in other policies' }; continue }
        $top = @($mine | Where-Object { -not $_.Under } | ForEach-Object { New-Instance $_ $mine })
        # Attack surface reduction rules sit in a group that isn't a setting itself
        foreach ($group in $mine | Where-Object { $_.Under -and $_.Under -notin $mine.Id } | Group-Object Under) {
            $top += @{ '@odata.type' = "${type}GroupSettingCollectionInstance"; settingDefinitionId = $group.Name
                groupSettingCollectionValue = @(@{ children = @($group.Group | ForEach-Object { New-Instance $_ $mine }) }) }
        }
        $body = @{
            name = "$Prefix$name"; description = 'Made by New-SecurityPolicies.ps1. Test it on one PC before you assign it to everyone.'
            platforms = 'windows10'; technologies = 'mdm'; roleScopeTagIds = @('0')
            settings = @($top | ForEach-Object { @{ '@odata.type' = "${type}Setting"; settingInstance = $_ } })
        }
        if ($preview) { "What if: would make $Prefix$name with $($mine.Count) settings, not assigned" | Write-Host }
        if ($preview -or -not $PSCmdlet.ShouldProcess("$Prefix$name ($($mine.Count) settings)", 'Make the policy, not assigned')) {
            [pscustomobject]@{ Policy = "$Prefix$name"; Settings = $mine.Count; Result = 'Not made' }; continue
        }
        $made = Invoke-MgGraphRequest -Method POST -Uri "$graph/configurationPolicies" -Body ($body | ConvertTo-Json -Depth 20) -ContentType 'application/json' -OutputType PSObject
        [pscustomobject]@{ Name = $made.name; Id = $made.id; TenantId = $context.TenantId; Made = Get-Date -Format s } |
            Export-Csv $list -Append @plain -Encoding UTF8
        [pscustomobject]@{ Policy = $made.name; Settings = $mine.Count; Result = 'Made, not assigned' }
    }
    $result | Format-Table -AutoSize | Out-String -Width 160
    if (-not $preview) { 'Next: in Intune, open Devices > Configuration, look at each policy, and assign it to a group with one test PC.' }
}
finally { Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null }
