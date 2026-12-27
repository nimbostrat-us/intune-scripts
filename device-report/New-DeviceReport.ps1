# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.
#Requires -Version 5.1
#Requires -Modules Microsoft.Graph.Authentication

<#
.SYNOPSIS
Makes one Excel workbook of the devices and software in Microsoft Intune.

.DESCRIPTION
The script only reads from Intune. It never changes a device, an app or a policy.
It saves a dated workbook and a small file (last-run.json) that it uses to find what is new next time.

Sheets: Summary, Devices, Software, New software.

.EXAMPLE
.\New-DeviceReport.ps1 -OutputFolder C:\DeviceReports
Signs you in and makes the report once.

.EXAMPLE
.\New-DeviceReport.ps1 -OutputFolder C:\DeviceReports -TenantId <id> -ClientId <id> -CertificateThumbprint <thumbprint>
Runs without a sign-in. Install-WeeklyReport.ps1 sets this up for you.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputFolder,
    [string]$TenantId,
    [string]$ClientId,
    [string]$CertificateThumbprint,
    [ValidateSet('Pro', 'Enterprise')][string]$WindowsEdition = 'Pro',   # which Windows support dates to use
    [int]$StaleDays = 30,         # flag a device that has not checked in for this many days
    [int]$SupportWarnDays = 90    # flag Windows this many days before its support ends
)
$ErrorActionPreference = 'Stop'
$now = Get-Date
$notes = New-Object 'System.Collections.Generic.List[string]'

# If something goes wrong, write the reason to errors.txt, then stop
New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null
$OutputFolder = (Resolve-Path $OutputFolder).ProviderPath
trap {
    Add-Content -Path (Join-Path $OutputFolder 'errors.txt') -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm') $_" -Encoding UTF8
    break
}

# ---------------------------------------------------------------- settings you may need to update
# Last day of updates for each Windows version. Check it once a year:
# https://learn.microsoft.com/windows/release-health/windows11-release-information
$windowsSupport = @{
    '19045' = @{ Name = 'Windows 10 22H2'; Pro = '2025-10-14'; Enterprise = '2025-10-14' }
    '22000' = @{ Name = 'Windows 11 21H2'; Pro = '2023-10-10'; Enterprise = '2024-10-08' }
    '22621' = @{ Name = 'Windows 11 22H2'; Pro = '2024-10-08'; Enterprise = '2025-10-14' }
    '22631' = @{ Name = 'Windows 11 23H2'; Pro = '2025-11-11'; Enterprise = '2026-11-10' }
    '26100' = @{ Name = 'Windows 11 24H2'; Pro = '2026-10-13'; Enterprise = '2027-10-12' }
    '26200' = @{ Name = 'Windows 11 25H2'; Pro = '2027-10-12'; Enterprise = '2028-10-10' }
    '28000' = @{ Name = 'Windows 11 26H1'; Pro = '2028-03-14'; Enterprise = '2029-03-13' }
    '26300' = @{ Name = 'Windows 11 26H2'; Pro = '2028-10-10'; Enterprise = '2029-10-09' }
}

# ---------------------------------------------------------------- sign in
if ($ClientId) {
    $cert = Get-Item "Cert:\LocalMachine\My\$CertificateThumbprint"
    $signIn = @{ TenantId = $TenantId; ClientId = $ClientId; Certificate = $cert; NoWelcome = $true }
    Connect-MgGraph @signIn
    $daysLeft = [int]($cert.NotAfter - $now).TotalDays
    if ($daysLeft -lt 60) { $notes.Add("The certificate for this report expires in $daysLeft days. Run Remove-WeeklyReport.ps1, then Install-WeeklyReport.ps1.") }
} else {
    Connect-MgGraph -Scopes 'DeviceManagementManagedDevices.Read.All' -ContextScope Process -NoWelcome
}

# ---------------------------------------------------------------- helpers
function Invoke-Graph([string]$Uri) {
    # In the first minutes after setup, Intune can refuse a new app, and then accept it, and refuse it again.
    # So a refused request signs in again and tries for about 10 minutes. When Intune is busy, it waits too.
    for ($try = 1; ; $try++) {
        try { return Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject }
        catch {
            $busy = "$_" -match 'TooManyRequests|Too Many Requests'
            $refused = $ClientId -and "$_" -match 'Unauthorized|Forbidden'
            if ($try -ge 20 -or -not ($busy -or $refused)) { throw }
            Start-Sleep -Seconds 30
            if ($refused) { Disconnect-MgGraph | Out-Null; Connect-MgGraph @signIn }
        }
    }
}
function Get-GraphList([string]$Uri) {
    # Microsoft Graph sends long lists in pages. This follows every page.
    while ($Uri) {
        $page = Invoke-Graph $Uri
        foreach ($item in $page.value) { $item }
        $Uri = $page.'@odata.nextLink'
    }
}
function Format-Day($Value) {
    # Intune uses the year 1 for "never"
    if ($Value -and ([datetime]$Value).Year -gt 1) { ([datetime]$Value).ToString('yyyy-MM-dd') } else { '' }
}

# ---------------------------------------------------------------- read Intune
$select = 'id,deviceName,userPrincipalName,manufacturer,model,serialNumber,managedDeviceOwnerType,operatingSystem,osVersion,complianceState,isEncrypted,enrolledDateTime,lastSyncDateTime,totalStorageSpaceInBytes,freeStorageSpaceInBytes'
$managed = @(Get-GraphList "v1.0/deviceManagement/managedDevices?`$select=$select")
$detected = @(Get-GraphList 'v1.0/deviceManagement/detectedApps' | Where-Object { $_.displayName -and $_.deviceCount -gt 0 })

# What the last report saw
$stateFile = Join-Path $OutputFolder 'last-run.json'
$last = if (Test-Path $stateFile) { Get-Content $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json }

# ---------------------------------------------------------------- devices
$knownDevices = @{}
if ($last) { foreach ($id in $last.devices) { $knownDevices[$id] = $true } }

$devices = @(foreach ($d in $managed | Sort-Object deviceName) {
    $onWindows = $d.operatingSystem -eq 'Windows'
    $isCloudPc = $d.model -like 'Cloud PC*'
    $attention = @()

    if ($d.lastSyncDateTime -and ([datetime]$d.lastSyncDateTime).Year -gt 1) {
        $days = [int][math]::Floor(($now - [datetime]$d.lastSyncDateTime).TotalDays)
        if ($days -gt $StaleDays) { $attention += "No check-in for $days days" }
    }
    if ($d.complianceState -ne 'compliant') { $attention += "Compliance: $($d.complianceState)" }
    if ($onWindows -and -not $isCloudPc -and -not $d.isEncrypted) { $attention += 'Not encrypted' }

    $release = ''; $supportEnds = ''
    if ($onWindows) {
        $build = ("$($d.osVersion)" -split '\.')[2]
        $known = if ($build) { $windowsSupport[$build] }
        if ($known) {
            $release = $known.Name
            $supportEnds = $known[$WindowsEdition]
            # Updates still arrive on the last day itself
            $daysLeft = ([datetime]$supportEnds - $now.Date).Days
            if ($daysLeft -lt 0) { $attention += "$release support ended $supportEnds" }
            elseif ($daysLeft -le $SupportWarnDays) { $attention += "$release support ends $supportEnds" }
        } elseif (-not $build) {
            $attention += 'Windows version not reported yet'
        } else {
            $release = "Build $build"
            $attention += "Check support for Windows build $build"
        }
    }

    [pscustomobject][ordered]@{
        'Device'          = $d.deviceName
        'Needs attention' = $attention -join '; '
        'New'             = $(if ($last -and -not $knownDevices.ContainsKey($d.id)) { 'Yes' } else { '' })
        'User'            = $d.userPrincipalName
        'Manufacturer'    = $d.manufacturer
        'Model'           = $d.model
        'Serial number'   = $d.serialNumber
        'Owner'           = $(switch ($d.managedDeviceOwnerType) { 'company' { 'Company' } 'personal' { 'Personal' } default { 'Unknown' } })
        'System'          = $d.operatingSystem
        'Version'         = $d.osVersion
        'Windows release' = $release
        'Support ends'    = $supportEnds
        'Compliance'      = $d.complianceState
        'Encrypted'       = $(if ($isCloudPc) { 'By the platform' } elseif ($d.isEncrypted) { 'Yes' } else { 'No' })
        'Storage GB'      = [int][math]::Round($d.totalStorageSpaceInBytes / 1GB)
        'Free GB'         = [int][math]::Round($d.freeStorageSpaceInBytes / 1GB)
        'Enrolled'        = Format-Day $d.enrolledDateTime
        'Last check-in'   = Format-Day $d.lastSyncDateTime
    }
})

# ---------------------------------------------------------------- software
$knownSoftware = @{}
if ($last) { foreach ($key in $last.software) { $knownSoftware[$key] = $true } }

# Intune lists each version on its own line. This puts the versions of one app together.
$groups = @($detected | Group-Object { "$($_.displayName)|$($_.publisher)|$($_.platform)".ToLowerInvariant() })
$software = @(foreach ($g in $groups | Sort-Object Name) {
    $versions = @($g.Group | ForEach-Object version | Where-Object { $_ } | Sort-Object -Unique)
    $shown = ($versions | Select-Object -First 10) -join ', '
    if ($versions.Count -gt 10) { $shown += " and $($versions.Count - 10) more" }
    [pscustomobject][ordered]@{
        'Software'  = $g.Group[0].displayName
        'Publisher' = $g.Group[0].publisher
        'System'    = $g.Group[0].platform
        'Installs'  = [int]($g.Group | Measure-Object deviceCount -Sum).Sum
        'Versions'  = $shown
        'New'       = $(if ($last -and -not $knownSoftware.ContainsKey($g.Name)) { 'Yes' } else { '' })
    }
})

# For new software, also ask Intune which devices have it (first 100 titles)
$newSoftware = @(if ($last) {
    $newGroups = @($groups | Where-Object { -not $knownSoftware.ContainsKey($_.Name) } | Sort-Object Name)
    if ($newGroups.Count -gt 100) { $notes.Add('More than 100 new software titles. The sheet New software shows the first 100.') }
    foreach ($g in $newGroups | Select-Object -First 100) {
        $on = @(foreach ($app in $g.Group) { Get-GraphList "v1.0/deviceManagement/detectedApps/$($app.id)/managedDevices?`$select=id,deviceName" })
        $names = @($on | ForEach-Object deviceName | Sort-Object -Unique)
        $shown = ($names | Select-Object -First 20) -join ', '
        if (-not $names.Count) { $shown = 'Not listed by Intune' }
        if ($names.Count -gt 20) { $shown += " and $($names.Count - 20) more" }
        [pscustomobject][ordered]@{
            'Software'  = $g.Group[0].displayName
            'Publisher' = $g.Group[0].publisher
            'Versions'  = (@($g.Group | ForEach-Object version | Where-Object { $_ } | Sort-Object -Unique) -join ', ')
            'On devices' = $shown
        }
    }
})

# ---------------------------------------------------------------- summary
$summary = New-Object 'System.Collections.Generic.List[object]'
function Add-Line($Item, $Value = '') { $summary.Add([pscustomobject][ordered]@{ 'Item' = $Item; 'Value' = $Value }) }

$flagged = @($devices | Where-Object 'Needs attention')
Add-Line 'Report made' $now.ToString('yyyy-MM-dd HH:mm')
Add-Line 'Compared with' $(if ($last) { $last.made } else { 'This is the first report. The next one shows what is new.' })
Add-Line 'Devices' $devices.Count
foreach ($g in $devices | Group-Object System | Sort-Object Name) { Add-Line "    $($g.Name)" $g.Count }
if ($last) { Add-Line 'New devices' @($devices | Where-Object New).Count }
Add-Line 'Devices that need attention' $flagged.Count
Add-Line 'Software titles' $software.Count
if ($last) { Add-Line 'New software titles' @($software | Where-Object New).Count }
Add-Line 'Windows support dates' "$WindowsEdition editions"
foreach ($n in $notes) { Add-Line 'Note' $n }
foreach ($d in $flagged) { Add-Line $d.Device $d.'Needs attention' }

# ---------------------------------------------------------------- write the workbook
# An .xlsx file is a zip file with XML inside, so no Excel and no extra module is needed.
function Protect-Xml([string]$Text) { [Security.SecurityElement]::Escape(($Text -replace '[\x00-\x08\x0B\x0C\x0E-\x1F\uD800-\uDFFF\uFFFE\uFFFF]', '')) }
function Get-SheetXml($Rows, [string[]]$Columns) {
    $xml = New-Object Text.StringBuilder
    [void]$xml.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    [void]$xml.Append('<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>')
    for ($i = 0; $i -lt $Columns.Count; $i++) {
        $width = $Columns[$i].Length + 4
        foreach ($r in $Rows) { $width = [math]::Max($width, "$($r.($Columns[$i]))".Length + 2) }
        [void]$xml.Append("<col min=`"$($i + 1)`" max=`"$($i + 1)`" width=`"$([math]::Min($width, 60))`" customWidth=`"1`"/>")
    }
    [void]$xml.Append('</cols><sheetData><row>')
    foreach ($c in $Columns) { [void]$xml.Append("<c t=`"inlineStr`" s=`"1`"><is><t>$(Protect-Xml $c)</t></is></c>") }
    [void]$xml.Append('</row>')
    foreach ($r in $Rows) {
        [void]$xml.Append('<row>')
        foreach ($c in $Columns) {
            $v = $r.$c
            if ($v -is [int]) { [void]$xml.Append("<c><v>$v</v></c>") }
            elseif ("$v" -eq '') { [void]$xml.Append('<c/>') }
            else {
                $text = "$v"
                if ($text.Length -gt 32000) { $text = $text.Substring(0, 32000) }   # Excel's limit for one cell is 32,767
                $style = if ($c -eq 'Needs attention') { ' s="2"' } else { '' }
                [void]$xml.Append("<c t=`"inlineStr`"$style><is><t xml:space=`"preserve`">$(Protect-Xml $text)</t></is></c>")
            }
        }
        [void]$xml.Append('</row>')
    }
    [void]$xml.Append('</sheetData>')
    if (@($Rows).Count) { [void]$xml.Append("<autoFilter ref=`"A1:$([char](64 + $Columns.Count))$(@($Rows).Count + 1)`"/>") }
    [void]$xml.Append('</worksheet>')
    $xml.ToString()
}

$sheets = [ordered]@{
    'Summary'      = @{ Rows = $summary.ToArray(); Columns = 'Item', 'Value' }
    'Devices'      = @{ Rows = $devices; Columns = 'Device', 'Needs attention', 'New', 'User', 'Manufacturer', 'Model', 'Serial number', 'Owner', 'System', 'Version', 'Windows release', 'Support ends', 'Compliance', 'Encrypted', 'Storage GB', 'Free GB', 'Enrolled', 'Last check-in' }
    'Software'     = @{ Rows = $software; Columns = 'Software', 'Publisher', 'System', 'Installs', 'Versions', 'New' }
    'New software' = @{ Rows = $newSoftware; Columns = 'Software', 'Publisher', 'Versions', 'On devices' }
}
$types = ''; $list = ''; $links = ''; $n = 0
foreach ($name in $sheets.Keys) {
    $n++
    $types += "<Override PartName=`"/xl/worksheets/sheet$n.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml`"/>"
    $list += "<sheet name=`"$name`" sheetId=`"$n`" r:id=`"rId$n`"/>"
    $links += "<Relationship Id=`"rId$n`" Type=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet`" Target=`"worksheets/sheet$n.xml`"/>"
}
$head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
$parts = [ordered]@{
    '[Content_Types].xml' = "$head<Types xmlns=`"http://schemas.openxmlformats.org/package/2006/content-types`"><Default Extension=`"rels`" ContentType=`"application/vnd.openxmlformats-package.relationships+xml`"/><Default Extension=`"xml`" ContentType=`"application/xml`"/><Override PartName=`"/xl/workbook.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml`"/><Override PartName=`"/xl/styles.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml`"/>$types</Types>"
    '_rels/.rels' = "$head<Relationships xmlns=`"http://schemas.openxmlformats.org/package/2006/relationships`"><Relationship Id=`"rId1`" Type=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument`" Target=`"xl/workbook.xml`"/></Relationships>"
    'xl/workbook.xml' = "$head<workbook xmlns=`"http://schemas.openxmlformats.org/spreadsheetml/2006/main`" xmlns:r=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships`"><sheets>$list</sheets></workbook>"
    'xl/_rels/workbook.xml.rels' = "$head<Relationships xmlns=`"http://schemas.openxmlformats.org/package/2006/relationships`">$links<Relationship Id=`"rId$($n + 1)`" Type=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles`" Target=`"styles.xml`"/></Relationships>"
    'xl/styles.xml' = "$head<styleSheet xmlns=`"http://schemas.openxmlformats.org/spreadsheetml/2006/main`"><fonts count=`"3`"><font><sz val=`"11`"/><name val=`"Calibri`"/></font><font><b/><sz val=`"11`"/><color rgb=`"FFFFFFFF`"/><name val=`"Calibri`"/></font><font><sz val=`"11`"/><color rgb=`"FFB71C1C`"/><name val=`"Calibri`"/></font></fonts><fills count=`"3`"><fill><patternFill patternType=`"none`"/></fill><fill><patternFill patternType=`"gray125`"/></fill><fill><patternFill patternType=`"solid`"><fgColor rgb=`"FF1D5A8E`"/><bgColor indexed=`"64`"/></patternFill></fill></fills><borders count=`"1`"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=`"1`"><xf numFmtId=`"0`" fontId=`"0`" fillId=`"0`" borderId=`"0`"/></cellStyleXfs><cellXfs count=`"3`"><xf numFmtId=`"0`" fontId=`"0`" fillId=`"0`" borderId=`"0`" xfId=`"0`"/><xf numFmtId=`"0`" fontId=`"1`" fillId=`"2`" borderId=`"0`" xfId=`"0`" applyFont=`"1`" applyFill=`"1`"/><xf numFmtId=`"0`" fontId=`"2`" fillId=`"0`" borderId=`"0`" xfId=`"0`" applyFont=`"1`"/></cellXfs></styleSheet>"
}
$n = 0
foreach ($name in $sheets.Keys) { $n++; $parts["xl/worksheets/sheet$n.xml"] = Get-SheetXml $sheets[$name].Rows $sheets[$name].Columns }

Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$file = Join-Path $OutputFolder "Device report $($now.ToString('yyyy-MM-dd HHmmss')).xlsx"
$zip = [IO.Compression.ZipFile]::Open($file, 'Create')
try {
    foreach ($name in $parts.Keys) {
        $writer = New-Object IO.StreamWriter($zip.CreateEntry($name).Open(), (New-Object Text.UTF8Encoding($false)))
        try { $writer.Write($parts[$name]) } finally { $writer.Dispose() }
    }
} finally { $zip.Dispose() }

# Remember this run only after the workbook is saved
@{ made = $now.ToString('yyyy-MM-dd HH:mm'); devices = @($managed | ForEach-Object id); software = @($groups | ForEach-Object Name) } |
    ConvertTo-Json | Set-Content $stateFile -Encoding UTF8

Disconnect-MgGraph | Out-Null
Write-Output "Saved: $file"
Write-Output "Devices: $($devices.Count). Need attention: $($flagged.Count). Software titles: $($software.Count)."
