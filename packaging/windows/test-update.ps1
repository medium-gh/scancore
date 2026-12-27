# An in-app update has to land in the copy you open. With SCANCORE installed
# both for this user and for everyone, the installer the app runs keeps one
# copy, updated, and removes the other; with one copy, it updates that one
# where it is. Installs and uninstalls SCANCORE (a stand-in payload), so it
# runs only on a throwaway Windows machine: the release workflow's runner.
# -Arch arm64: the ARM installer, updating x64 copies (one mechanism does
# both, and changing over is the harder half).
param([Parameter(Mandatory)][string]$Version, [ValidateSet('x64', 'arm64')][string]$Arch = 'x64')
$ErrorActionPreference = 'Stop'

$root = Resolve-Path "$PSScriptRoot\..\.."
$work = Join-Path ([IO.Path]::GetTempPath()) 'scancore-update-test'
Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force "$work\payload" | Out-Null
# A program that exits at once stands in for scancore.exe, which the
# installer starts after a silent install.
Copy-Item "$env:SystemRoot\System32\hostname.exe" "$work\payload\scancore.exe"

$iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
# The copies already installed came from installers without the step that
# removes the other copy (OldInstaller).
& $iscc /Q '/DAppVersion=1.0.0' '/DOldInstaller' "/DSourceDir=$work\payload" "/O$work" '/Fsetup-1.0.0' "$root\packaging\windows\scancore.iss"
if ($LASTEXITCODE) { throw 'ISCC failed for the old installer' }
& $iscc /Q "/DAppVersion=$Version" "/DArch=$Arch" "/DSourceDir=$work\payload" "/O$work" "/Fsetup-$Version" "$root\packaging\windows\scancore.iss"
if ($LASTEXITCODE) { throw "ISCC failed for $Version" }
$old = "$work\setup-1.0.0.exe"
$new = "$work\setup-$Version.exe"

$key = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{6B0C7E9E-2D51-4C1B-9E1B-5C0A3E2D7F41}_is1'
function Record($hive) { Get-ItemProperty "Registry::$hive\$key" -ErrorAction SilentlyContinue }
function Run($exe, [string[]]$arguments) {
    $p = Start-Process $exe -ArgumentList $arguments -Wait -PassThru
    if ($p.ExitCode) { throw "$exe $arguments exited with $($p.ExitCode)" }
}
function Install($mode) { Run $old @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', $mode) }
# What Updater::install passes the first time: before 3.0 nothing more,
# since 3.0 the mode of the copy that is running.
function Update([string]$mode) {
    $arguments = @('/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', "/LOG=$work\update.log")
    if ($mode) { $arguments += $mode }
    Run $new $arguments
}
function RemoveAll {
    foreach ($hive in 'HKEY_LOCAL_MACHINE', 'HKEY_CURRENT_USER') {
        $r = Record $hive
        if ($r -and $r.UninstallString -and (Test-Path ($r.UninstallString.Trim('"')))) {
            Run ($r.UninstallString.Trim('"')) @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART')
        }
        Remove-Item "Registry::$hive\$key" -Recurse -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 2
}
function Expect($what, $ok) {
    if (-not $ok) {
        Get-Content "$work\update.log" -ErrorAction SilentlyContinue | Select-Object -Last 40
        throw "Failed: $what"
    }
    Write-Host "ok - $what"
}
function Gone($folder) {
    # The uninstaller finishes from a copy of itself in TEMP.
    for ($i = 0; $i -lt 30 -and (Test-Path "$folder\scancore.exe"); $i++) { Start-Sleep -Seconds 1 }
    -not (Test-Path "$folder\scancore.exe")
}

RemoveAll

# Installed twice: for everyone and for this user.
Install '/ALLUSERS'
Install '/CURRENTUSER'
$everyone = (Record 'HKEY_LOCAL_MACHINE').InstallLocation
$mine = (Record 'HKEY_CURRENT_USER').InstallLocation
Expect 'two copies to start with' ($everyone -and $mine -and $everyone -ne $mine)
Update
$m = Record 'HKEY_LOCAL_MACHINE'
$u = Record 'HKEY_CURRENT_USER'
Write-Host "after the update: everyone=$($m.DisplayVersion) $($m.InstallLocation) you=$($u.DisplayVersion) $($u.InstallLocation)"
Expect 'one copy is left' (-not ($m -and $m.InstallLocation -and $u -and $u.InstallLocation))
$left = if ($m -and $m.InstallLocation) { $m } else { $u }
Expect "the copy left is $Version" ($left.DisplayVersion -eq $Version)
$other = if ($left.InstallLocation -eq $everyone) { $mine } else { $everyone }
Expect 'the other copy is gone' (Gone $other)
RemoveAll

# One copy, for this user: updated where it is.
Install '/CURRENTUSER'
Update
Expect 'your copy is updated' ((Record 'HKEY_CURRENT_USER').DisplayVersion -eq $Version)
Expect 'nothing is installed for everyone' (-not (Record 'HKEY_LOCAL_MACHINE'))
RemoveAll

# One copy, for everyone: updated where it is.
Install '/ALLUSERS'
Update
Expect 'the copy for everyone is updated' ((Record 'HKEY_LOCAL_MACHINE').DisplayVersion -eq $Version)
Expect 'nothing is installed for you' (-not ((Record 'HKEY_CURRENT_USER').InstallLocation))
RemoveAll

# Both installed, and 3.0 updating the copy for this user: that one is updated.
Install '/ALLUSERS'
Install '/CURRENTUSER'
Update '/CURRENTUSER'
Expect 'the copy for you, which ran, is updated' ((Record 'HKEY_CURRENT_USER').DisplayVersion -eq $Version)
RemoveAll

# A broken copy: files an older version left behind. They are cleared, what
# SCANCORE did not put there stays, and the copy is whole again.
Install '/ALLUSERS'
$folder = (Record 'HKEY_LOCAL_MACHINE').InstallLocation
New-Item -ItemType Directory -Force "$folder\qml\Old" | Out-Null
Set-Content "$folder\qml\Old\qmldir" 'module Old'
Set-Content "$folder\Qt6Old.dll" 'old'
Set-Content "$folder\notes.txt" 'yours'
Update
Expect 'files the old copy left are cleared' ((-not (Test-Path "$folder\qml\Old")) -and (-not (Test-Path "$folder\Qt6Old.dll")))
Expect 'other files stay' (Test-Path "$folder\notes.txt")
Expect 'the copy is whole' ((Test-Path "$folder\scancore.exe") -and ((Record 'HKEY_LOCAL_MACHINE').DisplayVersion -eq $Version))
Remove-Item "$folder\notes.txt"
RemoveAll

# The folder deleted by hand, its record left: installed there again.
Install '/ALLUSERS'
$folder = (Record 'HKEY_LOCAL_MACHINE').InstallLocation
Remove-Item -Recurse -Force $folder
Update
Expect 'installed again where it was' ((Test-Path "$folder\scancore.exe") -and ((Record 'HKEY_LOCAL_MACHINE').DisplayVersion -eq $Version))
RemoveAll

# The empty record 2.20 left for this user, beside a copy for everyone.
Install '/ALLUSERS'
New-Item -Force "Registry::HKEY_CURRENT_USER\$key" | Out-Null
Update
Expect 'the copy for everyone is updated' ((Record 'HKEY_LOCAL_MACHINE').DisplayVersion -eq $Version)
Expect 'the empty record is gone' (-not (Test-Path "Registry::HKEY_CURRENT_USER\$key"))
RemoveAll

# A record for this user of a folder that is gone.
Install '/ALLUSERS'
New-Item -Force "Registry::HKEY_CURRENT_USER\$key" | Out-Null
New-ItemProperty "Registry::HKEY_CURRENT_USER\$key" -Name InstallLocation -Value "$work\gone\" | Out-Null
New-ItemProperty "Registry::HKEY_CURRENT_USER\$key" -Name UninstallString -Value "`"$work\gone\unins000.exe`"" | Out-Null
New-ItemProperty "Registry::HKEY_CURRENT_USER\$key" -Name DisplayVersion -Value '1.0.0' | Out-Null
Update
Expect 'the copy for everyone is updated' ((Record 'HKEY_LOCAL_MACHINE').DisplayVersion -eq $Version)
Expect 'the record of the missing copy is gone' (-not (Test-Path "Registry::HKEY_CURRENT_USER\$key"))
RemoveAll
