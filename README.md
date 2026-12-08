# STARK BRO Lab Builder

Set up the official Kali VirtualBox image from PowerShell. This is a source preview for Windows 11 x64 and VirtualBox 7.2 or newer. Run the script by itself to see what it would do before you download anything.

[Download](#download) · [Try the preview](#try-the-preview) · [Test the full setup](#test-the-full-setup) · [Test results](VERIFICATION.md)

## Download

Open the [Releases page](https://github.com/tonystarkbro/stark-bro-lab-builder/releases) and choose **Source code (zip)** under the preview release. You can also use **Code → Download ZIP** on the repository page. Extract the ZIP and keep `Setup-StarkLab.ps1` and `LabSafety.psm1` together. The ZIP is small because the script downloads Kali during setup. [GitHub download guide](https://docs.github.com/en/repositories/working-with-files/using-files/downloading-source-code-archives)

## Try the preview

Open the extracted folder in File Explorer. Click the address bar, type `powershell`, and press **Enter**. Then run:

```powershell
.\Setup-StarkLab.ps1
```

Look at the VM name, where its files would go, how much disk space is available, and whether VirtualBox and 7-Zip are installed. This command only shows the plan. It leaves VirtualBox alone and makes no downloads.

## Test the full setup

Use a separate Windows 11 x64 test machine with 64-bit PowerShell, hardware virtualization, VirtualBox 7.2+, 7-Zip, and at least 30 GiB free on the local drive that holds Local AppData. The default VM gets 4 GiB of RAM and two vCPUs.

```powershell
.\Setup-StarkLab.ps1 -Apply -WhatIf
.\Setup-StarkLab.ps1 -Apply
```

The first command rehearses the setup. The second asks you to type `SETUP` before proceeding. To let WinGet install missing prerequisites on the test machine, add `-InstallMissingDependencies`. You will see the installers and can review their prompts. [Microsoft WinGet reference](https://learn.microsoft.com/en-us/windows/package-manager/winget/install)

The script checks Kali's published SHA-256 before extraction and stops if the VM or disk UUID is already registered. It puts the new VM under `%LOCALAPPDATA%\StarkBroLab\Machines` and checks that it is powered off with networking and host sharing disabled. If verification fails, it tries to unregister the new VM and leaves the files available for inspection.

After setup, open VirtualBox Manager and check **STARK Kali Lab**. Start it manually when you're ready to test the first boot. Sign in at the offline Kali console and change the default password before turning on guest networking. [Kali's VirtualBox import guide](https://www.kali.org/docs/virtualization/import-premade-virtualbox/) · [Kali's initial credentials](https://www.kali.org/docs/introduction/default-credentials/)

## What we've tested

All **10 Pester tests passed locally**. They exercise preview and cancellation, bad checksums, duplicate VM identities, disk paths outside the archive, shared folders, and unsafe network settings. All three PowerShell files also parsed in Windows PowerShell 5.1. The [verification record](VERIFICATION.md) lists the analyzer exclusions and what still needs testing.

The first setup with the real Kali archive is still pending. That includes download, registration, checking the live VM settings, and first boot. The [GitHub Actions workflow](.github/workflows/validate.yml) checks the source on a Windows runner. Its first hosted run is also pending. [Test source](tests/LabSafety.Tests.ps1) · [Preview release notes](RELEASE-NOTES.md)

## If setup stops

| Message | What to do |
| --- | --- |
| Missing prerequisite or low disk space | Check the preview and resolve the requirement on the test machine before trying setup again. |
| VM, disk, or destination already exists | Look in VirtualBox Manager and check the lab folder. A different VM name won't resolve an existing image UUID. |
| Checksum mismatch or interrupted download | Leave the archive unextracted. Review the error and any `.partial` file under the lab's Downloads folder. Check the image against Kali's published checksum. |
| Isolation check failed | Leave the new VM powered off. Check whether it was unregistered and review the retained files before retrying. |

If you open an issue, include your Windows, PowerShell and VirtualBox versions, the option you ran, and a short error excerpt. Remove personal paths and credentials before posting.

## Official references

- [Kali downloads and VirtualBox image checksum](https://www.kali.org/get-kali/)
- [How Kali recommends verifying downloads](https://www.kali.org/docs/introduction/download-images-securely/)
- [Oracle VirtualBox command reference](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/vboxmanage.html)
