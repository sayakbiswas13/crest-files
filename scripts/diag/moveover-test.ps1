# Proves install.ps1 moves an install under the old name (Rusty Files) over, against scratch folders and
# scratch registry keys only. Usage: moveover-test.ps1 -Script <path to install.ps1>
param([string]$Script)
$ErrorActionPreference = 'Stop'
$t = Join-Path $env:TEMP ("cf-move-" + $PID); New-Item -ItemType Directory -Force $t | Out-Null
$env:APPDATA = Join-Path $t 'roaming'; New-Item -ItemType Directory -Force (Join-Path $env:APPDATA 'Rusty Files') | Out-Null
Set-Content (Join-Path $env:APPDATA 'Rusty Files\settings.txt') 'a=1'
$old = Join-Path $t 'Programs\Rusty Files'; New-Item -ItemType Directory -Force $old | Out-Null; Set-Content (Join-Path $old 'rusty-files.exe') 'x'
$src = Join-Path $t 'crest-files.exe'; Set-Content $src 'new'
$root = "HKCU:\Software\CrestFilesMoveTest$PID"; $classes = "$root\Classes"; $run = "$root\Run"; $exp = "$root\Explorer"
foreach ($c in 'Directory', 'Drive') { New-Item -Force "$classes\$c\shell\rustyfiles\command" | Out-Null
  Set-ItemProperty "$classes\$c\shell" '(default)' 'rustyfiles'; Set-ItemProperty "$classes\$c\shell" 'RustyFilesPrevious' 'none' }
Set-ItemProperty "$classes\Directory\shell" 'RustyFilesAddedAutostart' '1'
New-Item -Force $run | Out-Null; Set-ItemProperty $run 'RustyFiles' 'old --tray'
New-Item -Force $exp | Out-Null; Set-ItemProperty $exp 'DisabledHotkeys' 'XE'; Set-ItemProperty $exp 'RustyFilesPreviousDisabledHotkeys' 'X'
$menu = Join-Path $t 'menu'; New-Item -ItemType Directory -Force $menu | Out-Null; Set-Content (Join-Path $menu 'Rusty Files.lnk') 'x'
& $Script -Source $src -InstallDir (Join-Path $t 'Programs\Crest Files') -ClassesRoot $classes -RunKey $run -ExplorerKey $exp -StartMenuDir $menu
$d = Get-Item "$classes\Directory\shell"; $e = Get-Item $exp; $r = Get-Item $run
$checks = [ordered]@{
 'folders open with the new verb' = $d.GetValue('') -eq 'crestfiles'
 'previous default is the one from before the old name' = $d.GetValue('CrestFilesPrevious') -eq 'none'
 'old verb gone' = -not (Test-Path "$classes\Directory\shell\rustyfiles") -and -not (Test-Path "$classes\Drive\shell\rustyfiles")
 'old values gone' = $null -eq $d.GetValue('RustyFilesPrevious') -and $null -eq $d.GetValue('RustyFilesAddedAutostart') -and $null -eq $e.GetValue('RustyFilesPreviousDisabledHotkeys')
 'Win+E hotkey: original kept as previous, E still disabled' = $e.GetValue('CrestFilesPreviousDisabledHotkeys') -eq 'X' -and $e.GetValue('DisabledHotkeys') -eq 'XE'
 'sign-in entry is the new one only' = $null -eq $r.GetValue('RustyFiles') -and ([string]$r.GetValue('CrestFiles')) -like '*crest-files.exe" --tray'
 'autostart marked as added by the default choice' = $d.GetValue('CrestFilesAddedAutostart') -eq '1'
 'old program and folder gone' = -not (Test-Path $old)
 'new program installed' = Test-Path (Join-Path $t 'Programs\Crest Files\crest-files.exe')
 'shortcut renamed' = -not (Test-Path (Join-Path $menu 'Rusty Files.lnk')) -and (Test-Path (Join-Path $menu 'Crest Files.lnk'))
 'settings carried over' = (Get-Content (Join-Path $env:APPDATA 'Crest Files\settings.txt')) -eq 'a=1' -and -not (Test-Path (Join-Path $env:APPDATA 'Rusty Files'))
}
$bad = 0; foreach ($k in $checks.Keys) { if ($checks[$k]) { "PASS  $k" } else { "FAIL  $k"; $bad++ } }
Remove-Item $root -Recurse -Force; Remove-Item $t -Recurse -Force
if ($bad) { "FAILED $bad" } else { 'ALL PASSED' }
