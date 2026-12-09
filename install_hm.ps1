# Installs HOOD Malevolence (HM) next to HOOD: HOOD only for servers, like FiveM. The "HOOD Malevolence" folder gets
# HM.exe (a copy of your HOOD.exe with HM's icon), HM.pck (a hard link to your Steam copy's HOOD.pck: the same file
# under another name, no extra space; HM makes both again by itself after a Steam update), HM's own code in hm\ (its screen, Steam
# checks, DirectX 12; loaded by its override.cfg, not a mod), an empty mods folder for real mods, its own saves,
# settings and mod choices (%APPDATA%\HOOD_Malevolence) and a "HOOD Malevolence" desktop shortcut.
# Your normal HOOD is not touched.
param([string]$GameDir = '', [string]$HmDir = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'find_game.ps1')
$GameDir = Find-HoodDir $GameDir
if (-not $GameDir) { throw "HOOD.exe not found. Run: .\install_hm.ps1 -GameDir 'C:\path\to\HOOD'" }
if (-not $HmDir) { $HmDir = Join-Path (Split-Path $GameDir -Parent) 'HOOD Malevolence' }
$src = $PSScriptRoot
$hmUser = Join-Path $env:APPDATA 'HOOD_Malevolence'

New-Item -ItemType Directory -Force $HmDir, (Join-Path $HmDir 'mods'), $hmUser | Out-Null
foreach ($old in @('HM_launch.ps1', 'hood_game_path.txt', 'mods\hood_servers', 'mods\hood_malevolence',
        'HOOD Malevolence.exe', 'HOOD Malevolence.pck', 'hm')) {
    $p = Join-Path $HmDir $old   # earlier HM versions (and the old hm\ before the new copy)
    if (Test-Path $p) { Remove-Item $p -Recurse -Force }
}
Copy-Item (Join-Path $src 'override.cfg') (Join-Path $HmDir 'override.cfg') -Force
Copy-Item (Join-Path $src 'hm') (Join-Path $HmDir 'hm') -Recurse

# earlier HM versions were mods: their entries leave the mods choices
$cfg = Join-Path $hmUser 'mods.cfg'
if (Test-Path $cfg) {
    $text = [IO.File]::ReadAllText($cfg) -replace '(?m)^(hood_servers|hood_malevolence)=.*\r?\n', ''
    [IO.File]::WriteAllText($cfg, $text)
}

# HM.exe: a copy of HOOD.exe with HM's icon (hm\make_exe.ps1)
& (Join-Path $HmDir 'hm\make_exe.ps1') -GameDir $GameDir -HmDir $HmDir

# HM.pck and Steam's DLLs: hard links to the Steam copy (a plain copy on another drive than HOOD's)
$links = @{ 'HOOD.pck' = 'HM.pck'; 'steam_appid.txt' = 'steam_appid.txt' }
Get-ChildItem $GameDir -Filter '*.dll' | ForEach-Object { $links[$_.Name] = $_.Name }
foreach ($name in $links.Keys) {
    $from = Join-Path $GameDir $name
    $to = Join-Path $HmDir $links[$name]
    if (-not (Test-Path $from)) { continue }
    if (Test-Path $to) { Remove-Item $to -Force }
    try { New-Item -ItemType HardLink -Path $to -Target $from | Out-Null } catch { Copy-Item $from $to }
}

# The first time, HM starts with your HOOD's settings (video, controls, sound), never its saves.
$mine = Join-Path $env:APPDATA 'Godot\app_userdata\HOOD\settings.cfg'
if ((Test-Path $mine) -and -not (Test-Path (Join-Path $hmUser 'settings.cfg'))) { Copy-Item $mine $hmUser }

# HM.exe on DirectX 12, without HOOD's studio intro
$lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'HOOD Malevolence.lnk'
$sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
$sc.TargetPath = Join-Path $HmDir 'HM.exe'
$sc.Arguments = '--rendering-driver d3d12 -- --no-intro'
$sc.WorkingDirectory = $HmDir
$sc.IconLocation = (Join-Path $HmDir 'HM.exe') + ',0'
$sc.Save()
Write-Host "HOOD Malevolence installed in $HmDir"
Write-Host "Start it with the 'HOOD Malevolence' shortcut on the desktop."
