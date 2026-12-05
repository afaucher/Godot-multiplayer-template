# pack_logs.ps1 - shipped beside the game (build.ps1 copies it into the Windows build; docs/SPEC.md 8.6).
# Zips the game's logs, net telemetry, results, settings.cfg and the build stamp into
#   <Game>_logs_v<version>_<UTC time>.zip   on the Desktop (or next to this script when there is no Desktop)
# for a playtest bug report. Settings > About > "Pack logs" does the same from inside the game (LogPack).
# Runs on Windows PowerShell 5.1 and pwsh 7 (Windows or Linux). Reads only; deletes nothing.
#
#   .\pack_logs.ps1                 # or double-click Pack_logs.bat
#   .\pack_logs.ps1 -Out D:\reports
param([string]$Out = "")
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# The project's config/name (new_project.ps1 rewrites it): Godot keeps user data in app_userdata/<name>.
$GameTitle = "Godot Multiplayer Template"
$ExeName = "MPTemplate"

function Get-UserDataDir {
    if ($env:APPDATA) { $base = Join-Path $env:APPDATA "Godot/app_userdata" }
    elseif ($env:XDG_DATA_HOME) { $base = Join-Path $env:XDG_DATA_HOME "godot/app_userdata" }
    else { $base = Join-Path $HOME ".local/share/godot/app_userdata" }
    return Join-Path $base $GameTitle
}

$data = Get-UserDataDir
if (-not (Test-Path -LiteralPath $data)) {
    Write-Host "No logs yet: $data does not exist. Run the game once, then try again." -ForegroundColor Yellow
    exit 1
}
$stampFile = Join-Path $PSScriptRoot "version.txt"
$version = if (Test-Path -LiteralPath $stampFile) { (Get-Content -LiteralPath $stampFile -Raw).Trim() } else { "unknown" }
$safeVersion = ($version -replace '[^0-9A-Za-z.\-]', '_')
if ($Out -eq "") {
    $desk = [Environment]::GetFolderPath("Desktop")
    $Out = if ($desk -and (Test-Path -LiteralPath $desk)) { $desk } else { $PSScriptRoot }
}
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$zipPath = Join-Path $Out ("{0}_logs_v{1}_{2}.zip" -f $ExeName, $safeVersion, [DateTime]::UtcNow.ToString("yyyyMMdd_HHmmss"))

$maxBytes = 32MB
$count = 0
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($sub in @("logs", "net", "results")) {
        $dir = Join-Path $data $sub
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        $root = (Resolve-Path -LiteralPath $dir).Path
        foreach ($f in Get-ChildItem -LiteralPath $dir -File -Recurse) {
            if ($f.Length -gt $maxBytes) { continue }
            $entry = "$sub/" + $f.FullName.Substring($root.Length).TrimStart('\', '/').Replace('\', '/')
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.FullName, $entry)
            $count++
        }
    }
    foreach ($f in @((Join-Path $data "settings.cfg"), $stampFile)) {
        if (Test-Path -LiteralPath $f) {
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f, (Split-Path -Leaf $f))
            $count++
        }
    }
} finally {
    $zip.Dispose()
}
Write-Host "Packed $count files into $zipPath" -ForegroundColor Green
Write-Host "Attach that file to your bug report."
exit 0
