# Weekly device and software report

One Excel workbook a week with every device and app that Intune knows about, and what's new since the last one.

| Sheet | What it shows |
| --- | --- |
| Summary | The counts, and each device that needs attention |
| Devices | User, model, serial number, Windows release, support end date, compliance, encryption and last check-in |
| Software | Each app with its versions and number of installs |
| New software | Apps that weren't in the last report, and the devices that have them |

It only reads. It never changes a device, an app or a policy.

Video: [Get a Weekly Report of Every Device and App From Intune](https://youtu.be/c1IKxFwn_vw), or [the Short](https://youtube.com/shorts/Hmj5xEdqL0g)

A device needs attention when it hasn't checked in for 30 days, isn't compliant, isn't encrypted, or runs a Windows version whose support has ended or ends within 90 days.

## What you need

- Microsoft Intune, which is included in Microsoft 365 Business Premium
- For the weekly run: a Windows PC or server that is usually on, where you're a local administrator
- An administrator who can register apps and grant permissions, such as a Global Administrator, for one sign-in

The setup installs Microsoft's own PowerShell module `Microsoft.Graph.Authentication` if it's missing.

## Try it once

Open Windows PowerShell in the folder with the scripts, and run:

```
Install-Module Microsoft.Graph.Authentication -Scope CurrentUser
.\New-DeviceReport.ps1 -OutputFolder C:\DeviceReports
```

Sign in as someone who can see your devices in Intune. An administrator may have to approve the read permission the first time.

If Windows blocks the script because it was downloaded, read it first, then run `Unblock-File .\*.ps1`.

## Run it every week

Open Windows PowerShell as administrator, and run:

```
.\Install-WeeklyReport.ps1 -OutputFolder C:\DeviceReports -Day Monday -Time 06:00
```

Sign in once. After that, it runs without anyone signed in. If the PC is off at that time, it runs when the PC is back on.

The setup makes the first report right away. That can take a few minutes, because a new permission doesn't work immediately. If a report ever fails, the reason is in `errors.txt` in the report folder.

To make one between two weekly runs:

```
Start-ScheduledTask -TaskName 'Weekly device report'
```

If you manage more than one tenant, add `-TenantId <your tenant ID>`. The setup then stops if you sign in to another one.

The sign-in opens in a Windows window or in your browser, sometimes behind other windows. If it picks the wrong account, add `-Account <your admin sign-in name>`. This works for the removal too.

Add `-WindowsEdition Enterprise` if your PCs run Windows Enterprise or Education, because those are supported a year longer than Pro.

## What the setup makes

- An app registration named "Weekly device report" with one permission, `DeviceManagementManagedDevices.Read.All`. It can read Intune devices and their software, and nothing else.
- A certificate on that PC, which the report uses instead of a password. Its private key can't be exported.
- A scheduled task that runs as the system, and a copy of the script in `C:\Program Files\WeeklyDeviceReport`.
- The report folder. If the setup creates it, only you, administrators and the system can open it.

Anyone who is an administrator on that PC can use the certificate, so pick a PC you trust.

## Undo it

Run `.\Remove-WeeklyReport.ps1` as administrator on the same PC. It removes the task, the app registration, the certificate and the program folder. Your reports and the PowerShell module stay. Entra keeps a deleted app registration for 30 days, and then it's gone for good.

The sign-in for setup may also leave approvals for "Microsoft Graph Command Line Tools" in Entra, under Enterprise applications. Review them there if you don't use that tool for anything else.

## Good to know

- The reports hold user names and serial numbers. Keep the folder private.
- The software list can be behind. Intune collects ordinary Windows programs once a day, and Store apps and phone apps once a week.
- For personal devices, Intune lists few apps or none.
- The software comes from Intune's Discovered apps. Microsoft plans to replace that with App inventory some day, and this script would then need a change.
- One device can have two versions of an app, and then it counts as two installs.
- Sometimes Intune counts an app but doesn't say which device has it. The report then says "Not listed by Intune".
- Old reports are never deleted. Clear them out when you no longer need them.
- The certificate lasts two years. The report warns you 60 days before it ends.
- The Windows support dates are in a list at the top of `New-DeviceReport.ps1`. Check them once a year. Long-term (LTSC) versions of Windows have other dates.

## AI disclosure

These scripts and instructions were written with AI. We tested them on a Windows 11 PC with a small Intune tenant. Please read each script, and check important steps in Microsoft's documentation, before you use it at work.
