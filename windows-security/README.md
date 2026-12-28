# Windows security policies

Makes four security policies for Windows in Microsoft Intune, from a list you can read and change first. No PC gets them until you assign them.

| Policy | Settings | What it does |
| --- | --- | --- |
| Windows security | 23 | Safer sign-ins and prompts, no AutoPlay, signed file share traffic, no basic sign-in for remote management |
| Defender Antivirus | 23 | Real-time and cloud protection, network protection, unwanted apps blocked, a daily quick scan |
| Firewall | 9 | On for all networks, incoming connections blocked, outgoing allowed |
| Attack surface reduction | 18 | 3 rules block, 15 only report at first |

`settings.csv` lists every setting in plain words, with a note where something could stop working.

Video: [Set Up Windows Security Policies in Intune With One Script](https://youtu.be/c4nkcbREUQc), or [the Short](https://youtube.com/shorts/RDfFLsXGSOk)

## What you need

- Microsoft Intune, which is included in Microsoft 365 Business Premium
- An Intune Administrator for the sign-in. The first time, a Global Administrator has to approve the permission to read and change Intune policies.
- Windows PowerShell 5.1, which is part of Windows, or PowerShell 7
- Microsoft Defender Antivirus as the PCs' antivirus, for the Defender and attack surface reduction policies

The script signs in with Microsoft's own PowerShell module. If it's missing, install it:

```
Install-Module Microsoft.Graph.Authentication -Scope CurrentUser
```

## Look first

Download the folder, read the scripts, and open PowerShell in it. If Windows blocks them, run `Unblock-File .\*.ps1`. If scripts are turned off on the PC, `Set-ExecutionPolicy -Scope Process RemoteSigned` allows them in this one window.

1. Open `settings.csv` in Excel or Notepad. Delete the lines you don't want, and save it as CSV. Some lines belong together, such as "firewall on" and the two lines below it, or "AutoPlay off" and the line below it. Keep or delete them together. The last column, `Under`, shows which setting a line belongs to.
2. See what the script would do. It signs in, but changes nothing:

   ```
   .\New-SecurityPolicies.ps1 -WhatIf
   ```

The script looks for settings that your settings catalog and endpoint security policies already have, lists them, and leaves them out. That way two policies don't fight over one setting. It doesn't compare the values, and it marks policies that aren't assigned to anyone: no PC gets the settings in those. To include everything anyway, add `-IncludeExisting`.

It can't see older kinds, such as device restriction profiles, older security baselines, or Group Policy, so check those yourself.

## Make the policies

```
.\New-SecurityPolicies.ps1
```

Then in Intune, open **Devices > Configuration**. The names start with "Security - ". Look at each policy, and assign it to a group with **one test PC**. Restart that PC, and work on it for a few days: open file shares, print, use your line-of-business apps. Then add more PCs.

These are the settings that cause trouble most often:

- **Signed file share traffic, and only NTLMv2:** old NAS boxes and scanners can lose access.
- **Only exclusions from Intune count:** antivirus exclusions set on a PC stop working. Add the ones you need to a policy in Intune first.
- **Prompts on the secure desktop:** a remote support tool may not show them, so the helper can't confirm.
- **Limited rights for local administrators over the network:** remote tools that sign in with a local account can stop working.
- **Incoming connections blocked:** a program that waits for connections needs its own firewall rule.

The attack surface reduction rules marked "Audit" block nothing. They write what they would have blocked to the event log, under **Applications and Services Logs > Microsoft > Windows > Windows Defender > Operational**, event 1122. When nothing you need shows up there, change a rule to Block in Intune.

If you manage more than one tenant, use a separate copy of this folder for each, and add `-TenantId <your tenant ID>`. If the sign-in picks the wrong account, add `-Account <your admin sign-in name>`.

## Take it back

To stop a policy, remove its assignment in Intune. To delete the policies that the script made:

```
.\Remove-SecurityPolicies.ps1
```

It uses `created-policies.csv`, which the first script saved in this folder, and asks before each policy. It never deletes a policy it didn't make.

PCs that already had a policy can keep some settings after it's gone. To be sure, set the old value in a policy, wait until the PC has it, and then delete the policy.

## What we tested

On December 27, 2026, with Windows PowerShell 5.1: Intune knew all 73 settings. The script made the four policies in a small tenant, every value in Intune matched `settings.csv`, and the removal deleted exactly those four. The other policies there didn't change.

For the test we signed in with our own app registration, so the normal sign-in window isn't tested yet. We also haven't assigned these four policies to a PC, so start with one test PC.

The scripts come with no warranty.

## AI disclosure

These scripts and instructions were written with AI, and tested as described above. Please read each script, and check important steps in Microsoft's documentation, before you use it at work.
