Set-StrictMode -Version Latest

function Assert-LabLocalDirectory {
    <#
    .SYNOPSIS
    Rejects nonlocal storage and linked directory components.
    #>
    param([Parameter(Mandatory)][string]$Path)

    $directory = [IO.DirectoryInfo]::new($Path)
    if ([IO.DriveInfo]::new($directory.Root.FullName).DriveType -ne [IO.DriveType]::Fixed) {
        throw 'Lab storage must be on a fixed local drive.'
    }
    while ($null -ne $directory) {
        if ([IO.File]::Exists($directory.FullName)) { throw 'Lab path contains a file.' }
        if ($directory.Exists -and ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Lab path contains a directory link.'
        }
        $directory = $directory.Parent
    }
}

function Assert-LabImageHash {
    <#
    .SYNOPSIS
    Verifies an ordinary archive against its expected SHA-256.
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedHash
    )

    $attributes = [IO.File]::GetAttributes($Path)
    if ($attributes -band [IO.FileAttributes]'Directory, ReparsePoint') {
        throw 'Expected an ordinary archive file.'
    }
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash -ine $ExpectedHash) {
        throw 'Archive differs from the published checksum. Extraction is blocked.'
    }
}

function Get-LabImageIdentity {
    <#
    .SYNOPSIS
    Validates the bundle storage layout and returns its registered identities.
    #>
    param([Parameter(Mandatory)][string]$Path)

    $config = Get-Item -LiteralPath $Path -ErrorAction Stop
    Assert-LabLocalDirectory -Path $config.DirectoryName
    if ($config.Attributes -band [IO.FileAttributes]'Directory, ReparsePoint') {
        throw 'Expected an ordinary VM definition file.'
    }
    $reader = [Xml.XmlReader]::Create($config.FullName, [Xml.XmlReaderSettings]::new())
    try {
        $definition = [Xml.XmlDocument]::new()
        $definition.XmlResolver = $null
        $definition.Load($reader)
    } finally {
        $reader.Dispose()
    }

    $machine = $definition.SelectSingleNode('/*[local-name()="VirtualBox"]/*[local-name()="Machine"]')
    if ($null -eq $machine) { throw 'The archive lacks a VirtualBox machine definition.' }
    if ($definition.SelectNodes('//*[local-name()="SharedFolder" or local-name()="Snapshot"]').Count -gt 0) {
        throw 'The VM definition contains a host shared folder or existing snapshot.'
    }

    $disks = $machine.SelectNodes('.//*[local-name()="HardDisk"]')
    if ($disks.Count -lt 1) { throw 'No bundled virtual hard disk was found.' }
    $diskIds = @{}
    foreach ($disk in $disks) {
        $name = $disk.GetAttribute('location')
        if ($name -notmatch '^[A-Za-z0-9][A-Za-z0-9._ -]*\.vdi$') {
            throw 'A virtual hard disk points outside the approved disk layout.'
        }
        $diskPath = Join-Path $config.DirectoryName $name
        $attributes = [IO.File]::GetAttributes($diskPath)
        if ($attributes -band [IO.FileAttributes]'Directory, ReparsePoint') {
            throw 'Expected an ordinary bundled virtual disk file.'
        }
        $id = [guid]::Parse($disk.GetAttribute('uuid')).ToString()
        if ($diskIds.ContainsKey($id)) { throw 'The VM definition repeats a disk UUID.' }
        $diskIds[$id] = $true
    }

    $attachments = $machine.SelectNodes('.//*[local-name()="AttachedDevice"]/*[local-name()="Image" or local-name()="HostDrive"]')
    foreach ($attachment in $attachments) {
        $id = [guid]::Empty
        if ($attachment.LocalName -ne 'Image' -or
            -not [guid]::TryParse($attachment.GetAttribute('uuid'), [ref]$id) -or
            -not $diskIds.ContainsKey($id.ToString())) {
            throw 'The VM references a storage device outside the archive.'
        }
    }

    [pscustomobject]@{
        Uuid = [guid]::Parse($machine.GetAttribute('uuid')).ToString()
        OriginalName = $machine.GetAttribute('name')
        DiskUuids = @($diskIds.Keys)
    }
}

function Assert-LabUniqueIdentity {
    <#
    .SYNOPSIS
    Rejects name and UUID collisions with registered virtual machines.
    #>
    param([string[]]$Inventory, [string[]]$Names, [guid]$Uuid)

    foreach ($line in $Inventory) {
        if ($line -notmatch '^"(.*)"\s+\{([0-9a-fA-F-]+)\}$') {
            throw 'The registered VM inventory could not be interpreted safely.'
        }
        $registeredName = $Matches[1]
        $registeredId = $Matches[2]
        if ($registeredName -in $Names -or ($Uuid -ne [guid]::Empty -and $registeredId -eq $Uuid.ToString())) {
            throw 'The destination name or source UUID is already registered. Existing VMs were left alone.'
        }
    }
}

function Assert-LabOfflineState {
    <#
    .SYNOPSIS
    Checks the initial power state and isolation reported by VirtualBox.
    #>
    param([Parameter(Mandatory)][string[]]$Settings)

    $adapters = @($Settings -match '^nic[1-8]=')
    if ($adapters.Count -ne 8) { throw 'VirtualBox did not report all eight network adapters.' }
    foreach ($number in 1..8) {
        $reported = @($adapters -match "^nic$number=")
        if ($reported.Count -ne 1 -or $reported[0] -cne ('nic{0}="none"' -f $number)) {
            throw "Could not verify that VM network adapter $number is disabled."
        }
    }
    $otherLinks = @($Settings -match '^nic(?:9|[1-9][0-9]+)=')
    if ($otherLinks -cnotmatch '^nic[0-9]+="none"$') {
        throw 'VirtualBox reported an additional active network adapter.'
    }
    foreach ($expected in 'clipboard="disabled"','draganddrop="disabled"','vrde="off"','VMState="poweroff"','autostart-enabled="off"') {
        if ($Settings -cnotcontains $expected) { throw "Required initial VM setting could not be verified: $expected" }
    }
}
