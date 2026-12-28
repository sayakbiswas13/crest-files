<#
.SYNOPSIS
  Installs Crest Files for the current user. Nothing here needs administrator rights except -Service.

.DESCRIPTION
  Copies crest-files.exe to a per-user folder and adds a Start menu shortcut.
  Optional switches:
    -StartWithWindows     start hidden in the tray at sign-in, so opening it is instant
    -DefaultFileManager   open folders (and Win+E) in Crest Files instead of File Explorer
    -Service              install the index service (run this script from an elevated prompt)
  Everything is undone by uninstall.ps1. explorer.exe itself is not touched: the desktop,
  taskbar and the file dialogs inside other apps stay Windows' own.

  The -ClassesRoot, -RunKey, -ExplorerKey and -StartMenuDir parameters exist so the script can be tested
  against scratch locations.
#>
[CmdletBinding()]
param(
    # Empty: the program beside this script (a downloaded release), else the build output of a source checkout.
    [string]$Source = '',
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'Programs\Crest Files'),
    [switch]$StartWithWindows,
    [switch]$DefaultFileManager,
    [switch]$Service,
    [string]$ServiceSource = (Join-Path $env:USERPROFILE '.bolt-target\release\bolt-service.exe'),
    [string]$ClassesRoot = 'HKCU:\Software\Classes',
    [string]$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
    [string]$ExplorerKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced',
    [string]$StartMenuDir = (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs')
)
$ErrorActionPreference = 'Stop'

if (-not $Source) {
    $beside = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) 'crest-files.exe'
    $Source = if (Test-Path -LiteralPath $beside -PathType Leaf) { $beside }
              else { Join-Path $env:USERPROFILE '.bolt-target\release\crest-files.exe' }
}

if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
    throw "'$Source' does not exist. Keep install.ps1 beside crest-files.exe, or build first (cargo build --release -p bolt-app)."
}

# Until 0.2.0 the app was called Rusty Files. An install under that name is moved over: what it changed is
# put back first (so the "previous" values recorded below are Windows' own, not the old name's), its
# program, shortcut and sign-in entry are removed, and its choices and settings are kept.
$oldDir = Join-Path (Split-Path -Parent $InstallDir) 'Rusty Files'
$oldExe = Join-Path $oldDir 'rusty-files.exe'
$oldDirShell = Join-Path $ClassesRoot 'Directory\shell'
if ((Test-Path -LiteralPath $oldDirShell) -and (Get-Item -LiteralPath $oldDirShell).GetValue('') -eq 'rustyfiles') {
    $DefaultFileManager = $true
}
if (Test-Path -LiteralPath $ExplorerKey) {
    $previous = (Get-Item -LiteralPath $ExplorerKey).GetValue('RustyFilesPreviousDisabledHotkeys')
    if ($null -ne $previous) {
        if ($previous) { Set-ItemProperty -LiteralPath $ExplorerKey -Name 'DisabledHotkeys' -Value $previous }
        else { Remove-ItemProperty -LiteralPath $ExplorerKey -Name 'DisabledHotkeys' -ErrorAction SilentlyContinue }
        Remove-ItemProperty -LiteralPath $ExplorerKey -Name 'RustyFilesPreviousDisabledHotkeys'
    }
}
$oldAddedAutostart = $false
foreach ($class in 'Directory', 'Drive') {
    $shellKey = Join-Path $ClassesRoot "$class\shell"
    if (-not (Test-Path -LiteralPath $shellKey)) { continue }
    $key = Get-Item -LiteralPath $shellKey
    if ($key.GetValue('') -eq 'rustyfiles') {
        $previous = $key.GetValue('RustyFilesPrevious')
        if ($previous) { Set-ItemProperty -LiteralPath $shellKey -Name '(default)' -Value $previous }
        else { Clear-ItemProperty -LiteralPath $shellKey -Name '(default)' }
    }
    if ($null -ne $key.GetValue('RustyFilesAddedAutostart')) { $oldAddedAutostart = $true }
    Remove-ItemProperty -LiteralPath $shellKey -Name 'RustyFilesPrevious' -ErrorAction SilentlyContinue
    Remove-ItemProperty -LiteralPath $shellKey -Name 'RustyFilesAddedAutostart' -ErrorAction SilentlyContinue
    $verb = Join-Path $shellKey 'rustyfiles'
    if (Test-Path -LiteralPath $verb) { Remove-Item -LiteralPath $verb -Recurse -Force }
}
if ((Test-Path -LiteralPath $RunKey) -and $null -ne (Get-Item -LiteralPath $RunKey).GetValue('RustyFiles')) {
    # A sign-in entry the old name's "default file manager" choice added comes back with that choice;
    # one the user asked for on its own is kept as their choice.
    if (-not $oldAddedAutostart) { $StartWithWindows = $true }
    Remove-ItemProperty -LiteralPath $RunKey -Name 'RustyFiles'
}
$oldRunning = @(Get-Process -Name 'rusty-files' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $oldExe })
if ($oldRunning.Count -gt 0) {
    $oldRunning | Stop-Process -Force
    $oldRunning | Wait-Process -Timeout 10 -ErrorAction SilentlyContinue
}
if (Test-Path -LiteralPath $oldExe) {
    foreach ($try in 1..40) {
        try { Remove-Item -LiteralPath $oldExe -Force; break } catch { Start-Sleep -Milliseconds 250 }
    }
    if ((Test-Path -LiteralPath $oldDir) -and -not (Get-ChildItem -LiteralPath $oldDir -Force)) {
        Remove-Item -LiteralPath $oldDir -Force
    }
    Write-Host 'Moved over from Rusty Files (the app''s old name)'
}
$oldLink = Join-Path $StartMenuDir 'Rusty Files.lnk'
if (Test-Path -LiteralPath $oldLink) { Remove-Item -LiteralPath $oldLink -Force }
$oldSettings = Join-Path $env:APPDATA 'Rusty Files'
$newSettings = Join-Path $env:APPDATA 'Crest Files'
if ((Test-Path -LiteralPath $oldSettings) -and -not (Test-Path -LiteralPath $newSettings)) {
    Rename-Item -LiteralPath $oldSettings -NewName 'Crest Files'
    Write-Host 'Kept your settings and pinned folders'
}

New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
$exe = Join-Path $InstallDir 'crest-files.exe'
# A running copy of the installed app locks its file; close it (and only it) before replacing it.
$running = @(Get-Process -Name 'crest-files' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
if ($running.Count -gt 0) {
    $running | Stop-Process -Force
    $running | Wait-Process -Timeout 10 -ErrorAction SilentlyContinue
    Write-Host "Closed the running copy so it can be updated"
}
# Windows can hold the file for a moment after the process has gone (seen twice on one PC): try for 10 s.
$copied = $false
foreach ($try in 1..40) {
    try {
        Copy-Item -LiteralPath $Source -Destination $exe -Force
        $copied = $true
        break
    } catch {
        Start-Sleep -Milliseconds 250
    }
}
if (-not $copied) { throw "Could not replace '$exe': it is still in use." }
Write-Host "Installed $exe"

New-Item -ItemType Directory -Force -Path $StartMenuDir | Out-Null
$shell = New-Object -ComObject WScript.Shell
$link = $shell.CreateShortcut((Join-Path $StartMenuDir 'Crest Files.lnk'))
$link.TargetPath = $exe
$link.WorkingDirectory = $InstallDir
$link.Description = 'Crest Files'
$link.Save()
Write-Host 'Added the Start menu shortcut'

if ($StartWithWindows) {
    if (-not (Test-Path -LiteralPath $RunKey)) { New-Item -Path $RunKey | Out-Null }
    Set-ItemProperty -LiteralPath $RunKey -Name 'CrestFiles' -Value "`"$exe`" --tray"
    Write-Host 'Will start in the tray at sign-in'
}

if ($DefaultFileManager) {
    # Folders and drives opened from other apps: add our own verb and make it the default,
    # remembering the previous default so uninstall can put it back.
    foreach ($class in 'Directory', 'Drive') {
        $shellKey = Join-Path $ClassesRoot "$class\shell"
        New-Item -Force -Path (Join-Path $shellKey 'crestfiles\command') | Out-Null
        $previous = (Get-Item -LiteralPath $shellKey).GetValue('')
        if ($previous -ne 'crestfiles') {
            Set-ItemProperty -LiteralPath $shellKey -Name 'CrestFilesPrevious' -Value ([string]$previous)
        }
        Set-ItemProperty -LiteralPath (Join-Path $shellKey 'crestfiles') -Name '(default)' -Value 'Open in Crest Files'
        Set-ItemProperty -LiteralPath (Join-Path $shellKey 'crestfiles\command') -Name '(default)' -Value "`"$exe`" `"%1`""
        Set-ItemProperty -LiteralPath $shellKey -Name '(default)' -Value 'crestfiles'
    }
    # Win+E and "open a new window": a per-user override of the shell's launcher class.
    $launcher = Join-Path $ClassesRoot 'CLSID\{52205fd8-5dfb-447d-801a-d0b52f2e83e1}\shell\opennewwindow\command'
    New-Item -Force -Path $launcher | Out-Null
    Set-ItemProperty -LiteralPath $launcher -Name '(default)' -Value "`"$exe`""
    Set-ItemProperty -LiteralPath $launcher -Name 'DelegateExecute' -Value ''
    # Recent Windows builds ignore that override for the Win+E key itself, so Explorer is also
    # told not to claim Win+E (it reads this when it starts) and the resident app takes the key.
    if (-not (Test-Path -LiteralPath $ExplorerKey)) { New-Item -Path $ExplorerKey | Out-Null }
    $disabled = [string](Get-Item -LiteralPath $ExplorerKey).GetValue('DisabledHotkeys')
    if ($disabled -notmatch 'E') {
        Set-ItemProperty -LiteralPath $ExplorerKey -Name 'CrestFilesPreviousDisabledHotkeys' -Value $disabled
        Set-ItemProperty -LiteralPath $ExplorerKey -Name 'DisabledHotkeys' -Value ($disabled + 'E')
    }
    # Win+E only works while the app is running, so it starts hidden at sign-in.
    if (-not (Test-Path -LiteralPath $RunKey)) { New-Item -Path $RunKey | Out-Null }
    if ($null -eq (Get-Item -LiteralPath $RunKey).GetValue('CrestFiles')) {
        Set-ItemProperty -LiteralPath $RunKey -Name 'CrestFiles' -Value "`"$exe`" --tray"
        Set-ItemProperty -LiteralPath (Join-Path $ClassesRoot 'Directory\shell') -Name 'CrestFilesAddedAutostart' -Value '1'
    }
    Write-Host 'Folders now open in Crest Files. Win+E follows once Explorer restarts (sign out and in). Undo with uninstall.ps1'
}

if ($Service) {
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $admin) { throw '-Service needs an elevated PowerShell (Run as administrator).' }
    if (-not (Test-Path -LiteralPath $ServiceSource -PathType Leaf)) { throw "'$ServiceSource' does not exist." }
    # The service runs as SYSTEM, so its file must live where ordinary users cannot replace it.
    $serviceDir = Join-Path $env:ProgramFiles 'Crest Files'
    New-Item -ItemType Directory -Force -Path $serviceDir | Out-Null
    $serviceExe = Join-Path $serviceDir 'bolt-service.exe'
    if (Get-Service -Name 'BoltIndex' -ErrorAction SilentlyContinue) {
        Stop-Service -Name 'BoltIndex' -ErrorAction SilentlyContinue
    } else {
        New-Service -Name 'BoltIndex' -BinaryPathName "`"$serviceExe`"" -DisplayName 'Crest Files Index' `
            -Description 'Reads the NTFS file table so Crest Files can search instantly. Read-only.' `
            -StartupType Automatic | Out-Null
    }
    Copy-Item -LiteralPath $ServiceSource -Destination $serviceExe -Force
    Start-Service -Name 'BoltIndex'
    Write-Host 'Index service installed and started'
}
