# AI disclosure: This script was written with AI. Read it and test it on one PC before you use it at work.
# Intune requirement script: lets an app install on physical laptops and tablets only.
# In the app's requirements, choose output data type String, operator Equals, value Laptop.
# It reads the case type, not the battery, because a desktop on a USB battery backup can look like it has one.
$System = Get-CimInstance Win32_ComputerSystem
$Case = @((Get-CimInstance Win32_SystemEnclosure).ChassisTypes)

# Portable, laptop, notebook, sub notebook, tablet, convertible, detachable
$Portable = 8, 9, 10, 14, 30, 31, 32
$IsPortable = @($Case | Where-Object { $_ -in $Portable }).Count -gt 0
$IsVirtual = $System.Model -match 'Virtual|Cloud PC' -or $System.Manufacturer -match 'VMware|QEMU|Xen'

if ($IsPortable -and -not $IsVirtual) { Write-Output 'Laptop' } else { Write-Output 'NotLaptop' }
exit 0
