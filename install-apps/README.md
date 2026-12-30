# Install a list of apps on every PC

One Intune app that installs every program on your list. It uses winget, the app installer built into Windows 11.

The example list has 7-Zip, Google Chrome, PowerToys, Notepad++ and VLC. Change it to what you need.

Video: [Install your apps on every PC with Intune](https://youtu.be/TwSJYk0VTVA)

## What you need

- Microsoft Intune, which is included in Microsoft 365 Business Premium
- Windows 11 Pro, Enterprise or Education PCs that Intune manages
- The [Microsoft Win32 Content Prep Tool](https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool)

## Set it up

1. Edit the list in `Install-Apps.ps1`. Find each ID with `winget search <name> --source winget`. For `File`, use a file that exists only after the app is installed for everyone. For `Own`, use the same file in a person's folder. Leave `Own` out if the app can't be installed for one person.
2. Copy the same list into `Detect-Apps.ps1`.
3. Put `Install-Apps.ps1` and `Uninstall-Apps.ps1` in an empty folder, and package it:

   ```
   .\IntuneWinAppUtil.exe -c C:\Package -s Install-Apps.ps1 -o C:\Output
   ```

   Run this in PowerShell, from the folder that holds the tool. If `C:\Output` doesn't exist, the tool asks to create it. Answer Y.

4. In the Intune admin center, go to Apps > All Apps > Create, and choose Windows app (Win32). Select the `.intunewin` file.
5. Fill in the Program page:

   | Setting | Value |
   | --- | --- |
   | Install command | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File Install-Apps.ps1` |
   | Uninstall command | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File Uninstall-Apps.ps1` |
   | Install behavior | System |
   | Return code 1618 | Retry |

6. Under Detection rules, choose Use a custom detection script, and upload `Detect-Apps.ps1`. Leave the 32-bit setting on No.
7. Assign it as Required to a group with one test PC. When that works, add your other PCs.

## Check it

The logs are on the PC, in `C:\ProgramData\InstallApps`. Each one lists every app and how its install ended.

Intune's report can be behind. In our test, it still said Installed 8 minutes after the apps were removed. The log on the PC shows the result first.

## Undo it

Remove the Required assignment, then assign the app as Uninstall to the same group. It removes only the apps this script added. Programs that were there before stay.

## Good to know

- Installing isn't updating. An app that's already there stays at its version.
- A copy that someone installed only for themselves counts as there, if the app has an `Own` line. The script leaves it alone. Without the `Own` line, a person's own Chrome disappears: in our test it removed itself once Chrome was there for everyone, and after the uninstall that person had no Chrome. Other people on that PC don't get the app, so take the `Own` lines out for shared PCs.
- Your app updates may not reach a person's own copy. The log names it, so you know where to look.
- Uninstalling PowerToys leaves a small Windows package behind, `Microsoft.PowerToys.SparseApp`. The program itself is gone.
- If one app fails, Intune shows the whole app as failed. The log names the one that's missing.
- You're accepting each app's license terms for your organization, so read them first.

## AI disclosure

These scripts and instructions were written with AI. We tested them through Microsoft Intune on a Cloud PC. The `Own` lines are newer: we tested those on a Windows 11 PC, started as System like Intune does, but not through Intune. Please read each script, and check important steps in Microsoft's documentation, before you use it at work.
