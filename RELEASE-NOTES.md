# STARK BRO Lab Builder v0.1.0 Preview 1

This is the first source preview for Windows 11 x64 and VirtualBox 7.2 or newer. Start by running `Setup-StarkLab.ps1` with no arguments. You'll see where the Kali VM would go, which tools are already installed, and how much disk space is available.

The setup path checks the official image checksum, stops on VM or disk conflicts, and leaves the VM powered off with networking disabled. Use it on a separate test machine if you want to try the full setup.

All 10 local Pester tests passed. The first run with the actual Kali image, including VM registration and boot, is still pending. [Download and usage](README.md) · [Test results](VERIFICATION.md)
