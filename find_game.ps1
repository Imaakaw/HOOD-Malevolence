# Finds the HOOD folder: next to this script, or in any Steam library. Used by install.ps1 / uninstall.ps1.
function Find-HoodDir([string]$Hint) {
    if ($Hint -and (Test-Path (Join-Path $Hint 'HOOD.exe'))) { return $Hint }
    foreach ($d in @($PSScriptRoot, (Split-Path $PSScriptRoot -Parent))) {
        if ($d -and (Test-Path (Join-Path $d 'HOOD.exe'))) { return $d }
    }
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    $libs = @()
    if ($steam) {
        $libs += $steam
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($m in Select-String -Path $vdf -Pattern '"path"\s+"([^"]+)"') { $libs += $m.Matches[0].Groups[1].Value.Replace('\\', '\') }
        }
    }
    foreach ($lib in $libs | Select-Object -Unique) {
        $d = Join-Path $lib 'steamapps\common\HOOD'
        if (Test-Path (Join-Path $d 'HOOD.exe')) { return $d }
    }
    return $null
}
