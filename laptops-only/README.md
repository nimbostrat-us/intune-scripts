# Send an app to laptops only

A requirement rule for any Win32 app in Intune. Laptops and tablets get the app. Desktops, virtual machines and Cloud PCs skip it.

## Set it up

1. Open your Win32 app in Intune and edit its Requirements.
2. Under Configure additional requirement rules, select Add, and choose Script.
3. Upload `Require-Laptop.ps1`.
4. Set both 32-bit and logged on credentials to No.
5. Set the output data type to String, the operator to Equals, and the value to `Laptop`.

On a PC that isn't a laptop, Intune reports the app as not applicable.

## Check it

Run the script on a PC. It writes `Laptop` or `NotLaptop`.

## Undo it

Delete the requirement rule. Desktops then get the app too, if they're in the assigned group.

## Good to know

The PC's maker sets the case type. A few set it wrong, so check one of each model you own.

We tested the rule through Intune on a Cloud PC, and the app was skipped as intended. We haven't tested it on a real laptop yet, so try it on one of yours first.

## AI disclosure

These scripts and instructions were written with AI. We tested them through Microsoft Intune on a Cloud PC. Please read each script, and check important steps in Microsoft's documentation, before you use it at work.
