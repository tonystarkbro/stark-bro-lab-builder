# Verification

Checked 8 December 2026.

- Pester 5.7.1 passed all 10 tests using filesystem fixtures, mocked approval, and synthetic VirtualBox status. Coverage includes default plan, WhatIf, declining approval, hash mismatches, VM name and UUID collisions, external storage references, host shares, snapshots, and incorrect network state.
- Windows PowerShell 5.1 parsed all three PowerShell files. PowerShell 7 ran the Pester tests.
- PSScriptAnalyzer 1.24.0 returned zero diagnostics with PSProvideCommentHelp and PSUseDeclaredVarsMoreThanAssignments excluded. The former raised a tool exception while inspecting module exports. The latter flagged Pester fixture variables shared between blocks.
- The already installed VirtualBox 7.2.22 binary provided its version and command help. A read-only live inventory call failed in this execution environment.
- No applications were installed, no Kali image was downloaded, and no VM was registered or booted. The physical installation, actual vendor bundle layout, real VM registration and isolation readback still need a separate end-to-end test before a stable release.

## Publication decision

Ready for a source preview after the first GitHub Actions run. The workflow performs source verification only. The first full Kali setup, recovery after an interrupted download, collision tests against real registered VMs, delivery of the offline configuration, and the first guest boot remain release gates for the stable version. Run those checks on a separate authorized host.
