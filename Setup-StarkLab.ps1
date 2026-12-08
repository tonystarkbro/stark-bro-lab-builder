#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9 -]{0,62}$')]
    [string]$VmName = 'STARK Kali Lab',
    [ValidateRange(2048,8192)]
    [int]$MemoryMiB = 4096,
    [ValidateRange(1,8)]
    [int]$CpuCount = 2,
    [switch]$Apply,
    [switch]$InstallMissingDependencies
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT -or
    -not [Environment]::Is64BitProcess -or
    [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'X64') {
    throw 'Run this script in 64-bit PowerShell on an x64 Windows host.'
}
if ($CpuCount -gt [Environment]::ProcessorCount) {
    throw 'The requested virtual CPU count exceeds the available host CPUs.'
}
$VmName = $VmName.TrimEnd()
if ($VmName -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') {
    throw 'Choose a VM name that is also a valid Windows folder name.'
}
Import-Module (Join-Path $PSScriptRoot 'LabSafety.psm1') -ErrorAction Stop

function Resolve-InstalledProgram {
    param([string]$RelativePath)

    $roots = @([Environment]::GetFolderPath('ProgramFiles'), [Environment]::GetFolderPath('ProgramFilesX86'))
    foreach ($root in ($roots | Where-Object { $_ } | Select-Object -Unique)) {
        $candidate = Join-Path $root $RelativePath
        if ([IO.File]::Exists($candidate)) { return $candidate }
    }
}

function Invoke-LabCommand {
    param([string]$File, [string[]]$Arguments)

    $result = & $File @Arguments
    if ($LASTEXITCODE -ne 0) {
        $result | Out-Host
        throw "$([IO.Path]::GetFileName($File)) exited with code $LASTEXITCODE. Check the command output before retrying."
    }
    $result
}

function Install-LabPrerequisite {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$PackageId)

    if ($PSCmdlet.ShouldProcess($PackageId, 'Install with Windows Package Manager')) {
        $winget = (Get-Command winget.exe -CommandType Application -ErrorAction Stop).Source
        Invoke-LabCommand -File $winget -Arguments @(
            'install','--id',$PackageId,'--exact','--source','winget','--interactive'
        ) | Out-Host
    }
}

$localData = [Environment]::GetFolderPath('LocalApplicationData')
if (-not $localData) { throw 'Local AppData is unavailable.' }
$root = Join-Path $localData 'StarkBroLab'
$vmRoot = Join-Path (Join-Path $root 'Machines') $VmName
$downloads = Join-Path $root 'Downloads'
$archiveName = 'kali-linux-2026.3-virtualbox-amd64.7z'
$archiveUrl = "https://cdimage.kali.org/kali-2026.3/$archiveName"
$expectedHash = '84863c4fa46b2f1b29b152348583c6fb20f68f91971617c0d684e0eb163aab6d'
$archive = Join-Path $downloads $archiveName
$vbox = Resolve-InstalledProgram 'Oracle\VirtualBox\VBoxManage.exe'
$sevenZip = Resolve-InstalledProgram '7-Zip\7z.exe'

Assert-LabLocalDirectory -Path $vmRoot
Assert-LabLocalDirectory -Path $downloads
$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))

[pscustomobject]@{
    ApplyRequested = [bool]$Apply
    DependencyInstallationAllowed = [bool]$InstallMissingDependencies
    ExistingDestination = Test-Path -LiteralPath $vmRoot
    AvailableDiskGiB = [math]::Round($drive.AvailableFreeSpace / 1GB, 1)
    VmName = $VmName
    MemoryMiB = $MemoryMiB
    CpuCount = $CpuCount
    VirtualBoxInstalled = [bool]$vbox
    SevenZipInstalled = [bool]$sevenZip
    Image = $archiveUrl
    VmDirectory = $vmRoot
    GuestNetworking = 'Disabled'
    StartGuest = $false
}

if (-not $Apply -or -not $PSCmdlet.ShouldProcess($VmName, 'Prepare dependencies, verify the Kali image and create an offline VM')) {
    return
}

if ((Read-Host 'Type SETUP to approve creating the new offline VM') -cne 'SETUP') {
    Write-Information 'Setup cancelled.' -InformationAction Continue
    return
}

if (Test-Path -LiteralPath $vmRoot) {
    throw "VM destination already exists. Review it in VirtualBox before starting another setup: $vmRoot"
}

if ($drive.AvailableFreeSpace -lt 30GB) {
    throw 'The lab requires a fixed local drive with at least 30 GiB free before setup.'
}

if ((-not $vbox -or -not $sevenZip) -and -not $InstallMissingDependencies) {
    throw 'VirtualBox and 7-Zip must already be installed unless InstallMissingDependencies is explicitly supplied.'
}

if (-not $vbox) {
    Install-LabPrerequisite -PackageId 'Oracle.VirtualBox' -Confirm:$false
    $vbox = Resolve-InstalledProgram 'Oracle\VirtualBox\VBoxManage.exe'
    if (-not $vbox) { throw 'VirtualBox was not found in Program Files. Finish its installer or restart Windows and retry.' }
}
$version = @(Invoke-LabCommand -File $vbox -Arguments @('--version'))[0]
if ($version -notmatch '^(\d+\.\d+\.\d+)') { throw 'Could not identify the VirtualBox version.' }
if ([version]$Matches[1] -lt [version]'7.2.0') { throw 'Install VirtualBox 7.2 or newer and retry.' }

$registered = @(Invoke-LabCommand -File $vbox -Arguments @('list','vms'))
Assert-LabUniqueIdentity -Inventory $registered -Names @($VmName)
if (-not $sevenZip) {
    Install-LabPrerequisite -PackageId '7zip.7zip' -Confirm:$false
    $sevenZip = Resolve-InstalledProgram '7-Zip\7z.exe'
    if (-not $sevenZip) { throw '7-Zip was not found in Program Files after installation.' }
}

[void][IO.Directory]::CreateDirectory($downloads)
if (-not (Test-Path -LiteralPath $archive)) {
    $partial = "$archive.$([guid]::NewGuid().ToString('N')).partial"
    Write-Information 'Downloading the official Kali VirtualBox image. This can take several minutes.' -InformationAction Continue
    Invoke-WebRequest -UseBasicParsing -Uri $archiveUrl -OutFile $partial
    Assert-LabImageHash -Path $partial -ExpectedHash $expectedHash
    [IO.File]::Move($partial, $archive)
} else {
    Assert-LabImageHash -Path $archive -ExpectedHash $expectedHash
}

$machineParent = Split-Path -Parent $vmRoot
[void][IO.Directory]::CreateDirectory($machineParent)
# New-Item without -Force fails if another run creates the destination first.
$null = New-Item -ItemType Directory -Path $vmRoot
Invoke-LabCommand -File $sevenZip -Arguments @('x', "-o$vmRoot", '-aos', '--', $archive) | Out-Host
$configs = @(Get-ChildItem -LiteralPath $vmRoot -Recurse -File | Where-Object Extension -eq '.vbox')
if ($configs.Count -ne 1) { throw 'Expected exactly one VirtualBox definition in the verified archive.' }

$image = Get-LabImageIdentity -Path $configs[0].FullName
$uuid = $image.Uuid
$registered = @(Invoke-LabCommand -File $vbox -Arguments @('list','vms'))
Assert-LabUniqueIdentity -Inventory $registered -Names @($VmName, $image.OriginalName) -Uuid $uuid
$registeredDisks = @(Invoke-LabCommand -File $vbox -Arguments @('list','hdds'))
foreach ($diskId in $image.DiskUuids) {
    if ($registeredDisks -match ('^UUID:\s+' + [regex]::Escape($diskId) + '\s*$')) {
        throw 'A bundled disk UUID is already registered. Existing virtual disks were left alone.'
    }
}

Invoke-LabCommand -File $vbox -Arguments @('registervm', $configs[0].FullName) | Out-Host
$settings = @('modifyvm', $uuid, '--name', $VmName, '--memory', "$MemoryMiB", '--cpus', "$CpuCount",
    '--clipboard-mode', 'disabled', '--drag-and-drop', 'disabled', '--vrde', 'off', '--autostart-enabled', 'off')
foreach ($number in 1..8) { $settings += @("--nic$number", 'none') }
try {
    Invoke-LabCommand -File $vbox -Arguments $settings | Out-Host
    $observed = @(Invoke-LabCommand -File $vbox -Arguments @('showvminfo', $uuid, '--machinereadable'))
    Assert-LabOfflineState -Settings $observed
} catch {
    $setupError = $_
    # Only deregister the VM created by this run. Keep extracted files for inspection.
    try {
        Invoke-LabCommand -File $vbox -Arguments @('unregistervm', $uuid) | Out-Host
    } catch {
        Write-Warning "Automatic rollback failed for the new VM ($uuid). Leave it powered off and inspect it in VirtualBox."
    }
    throw $setupError
}
Write-Information "VM '$VmName' is registered, verified offline, and powered off." -InformationAction Continue
