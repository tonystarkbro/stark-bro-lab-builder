BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../LabSafety.psm1') -Force
    $guestUuid = '369d679c-92c7-41e9-8294-cc62c1eaa387'
    $diskUuid = 'ab58cc4c-c890-413e-8206-f8c651f7a94a'
    $offline = @('clipboard="disabled"','draganddrop="disabled"','vrde="off"','VMState="poweroff"','autostart-enabled="off"')
    $offline += @(1..8 | ForEach-Object { 'nic{0}="none"' -f $_ })
    $builder = Join-Path $PSScriptRoot '../Setup-StarkLab.ps1'
}

Describe 'Lab planning and safeguards' {
    It 'reports a preview without applying or starting a guest' {
        Mock Read-Host { throw 'Preview attempted to prompt.' }
        $plan = & $builder
        $plan.ApplyRequested | Should -BeFalse
        $plan.DependencyInstallationAllowed | Should -BeFalse
        $plan.StartGuest | Should -BeFalse
        $plan.GuestNetworking | Should -Be 'Disabled'
    }

    It 'does not prompt or create a VM with Apply and WhatIf' {
        Mock Read-Host { throw 'WhatIf attempted to prompt.' }
        $plan = & $builder -Apply -InstallMissingDependencies -WhatIf
        $plan.StartGuest | Should -BeFalse
        Should -Invoke Read-Host -Times 0 -Exactly
    }

    It 'returns without entering the setup workflow when approval is declined' {
        Mock Read-Host { 'cancel' }
        $plan = & $builder -Apply -InstallMissingDependencies
        $plan.StartGuest | Should -BeFalse
        Should -Invoke Read-Host -Times 1 -Exactly
    }

    It 'accepts an archive matching the pinned hash and rejects changed bytes' {
        $path = Join-Path $TestDrive 'archive.7z'
        [IO.File]::WriteAllText($path, 'abc')
        $hash = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
        { Assert-LabImageHash -Path $path -ExpectedHash $hash } | Should -Not -Throw
        [IO.File]::AppendAllText($path, 'changed')
        { Assert-LabImageHash -Path $path -ExpectedHash $hash } | Should -Throw '*checksum*'
    }

    It 'rejects a name or UUID that is already registered' {
        $inventory = @('"Prior lab" {' + $guestUuid + '}')
        { Assert-LabUniqueIdentity -Inventory $inventory -Names @('Prior lab') } |
            Should -Throw '*already registered*'
        { Assert-LabUniqueIdentity -Inventory $inventory -Names @('New') -Uuid $guestUuid } |
            Should -Throw '*already registered*'
        { Assert-LabUniqueIdentity -Inventory @('"Different" {ab58cc4c-c890-413e-8206-f8c651f7a94a}') -Names @('New') -Uuid $guestUuid } |
            Should -Not -Throw
    }

    It 'accepts only the complete powered-off and offline configuration' {
        { Assert-LabOfflineState -Settings $offline } | Should -Not -Throw
        $bridged = $offline -replace '^nic1=.*', 'nic1="bridged"'
        { Assert-LabOfflineState -Settings $bridged } | Should -Throw '*adapter 1*'
        { Assert-LabOfflineState -Settings ($offline + 'nic11="nat"') } | Should -Throw '*additional active*'
        $notVerified = $offline | Where-Object { $_ -notlike 'nic8=*' }
        { Assert-LabOfflineState -Settings $notVerified } | Should -Throw '*eight network*'
    }
}

Describe 'Bundled VM definition validation' {
    BeforeEach {
        $path = Join-Path $TestDrive 'guest.vbox'
        [IO.File]::WriteAllText((Join-Path $TestDrive 'guest.vdi'), 'test disk')
        $xml = @"
<VirtualBox xmlns="http://www.virtualbox.org/">
  <Machine uuid="{$guestUuid}" name="Vendor image">
    <MediaRegistry><HardDisks><HardDisk uuid="{$diskUuid}" location="guest.vdi" /></HardDisks></MediaRegistry>
    <StorageControllers><StorageController><AttachedDevice><Image uuid="{$diskUuid}" /></AttachedDevice></StorageController></StorageControllers>
  </Machine>
</VirtualBox>
"@
    }

    It 'accepts a sibling virtual disk and resolves the image UUID' {
        [IO.File]::WriteAllText($path, $xml)
        (Get-LabImageIdentity -Path $path).Uuid | Should -Be $guestUuid
    }

    It 'rejects disk paths that leave the image directory' {
        [IO.File]::WriteAllText($path, $xml.Replace('guest.vdi', '..\outside.vdi'))
        { Get-LabImageIdentity -Path $path } | Should -Throw '*outside*'
    }

    It 'rejects host drive attachments' {
        [IO.File]::WriteAllText($path, $xml.Replace('<Image uuid=', '<HostDrive uuid='))
        { Get-LabImageIdentity -Path $path } | Should -Throw '*outside the archive*'
    }

    It 'rejects shared folders and snapshots' {
        [IO.File]::WriteAllText($path, $xml.Replace('</Machine>', '<SharedFolder /></Machine>'))
        { Get-LabImageIdentity -Path $path } | Should -Throw '*shared folder*'
        [IO.File]::WriteAllText($path, $xml.Replace('</Machine>', '<Snapshot /></Machine>'))
        { Get-LabImageIdentity -Path $path } | Should -Throw '*snapshot*'
    }
}
