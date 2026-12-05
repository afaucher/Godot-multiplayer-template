# build.ps1 - import, run the full test gate, then export stamped Windows and Linux builds and archive them.
#
#   .\build.ps1                          # tests, then export windows + linux
#   .\build.ps1 -Platforms linux         # one platform
#   .\build.ps1 -SkipTests               # export only: the stamp gets ".untested" (never release one)
#   .\build.ps1 -Force                   # export even when tests fail (stamp gets ".untested" too)
#
# Output (build/ is gitignored):
#   build/windows/<Game>.exe, <Game>.pck, steam_appid.txt, GodotSteam DLLs (when installed), pack_logs.ps1 + Pack_logs.bat, version.txt
#   build/linux/<Game>.x86_64, <Game>.pck, steam_appid.txt, GodotSteam .so files (when installed), version.txt
#   build/<Game>_windows_v<version>.zip   build/<Game>_linux_v<version>.tar.gz   (one top folder each; verified)
#
# THE STAMP (version.txt, packed into the .pck; BuildVersion): <VERSION>+<yyyyMMdd>.<HHmmss UTC>.g<git hash>[.dirty][.untested]
# Lobbies only pair identical stamps, so every player in a session runs the same archive.
#
# Never stops or kills anything: if a build in build/<platform> is running (a playtest of the last build), it says so
# and stops (babamech).
param(
    [string[]]$Platforms = @("windows", "linux"),
    [switch]$SkipTests,
    [switch]$Force
)
. "$PSScriptRoot/godot_env.ps1"
. "$PSScriptRoot/tools/archive.ps1"
$ErrorActionPreference = "Stop"
$Platforms = @($Platforms | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
foreach ($p in $Platforms) { if ($p -notin @("windows", "linux")) { throw "Unknown platform '$p' (windows, linux)." } }

# --- Stamp ---------------------------------------------------------------------------------------------------
$semver = (Get-Content -LiteralPath (Join-Path $PSScriptRoot "VERSION") -Raw).Trim().TrimStart([char]0xFEFF)
if ($semver -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.\-]+)?$') { throw "VERSION is not a semver: '$semver'" }
$hash = (& git -C $PSScriptRoot rev-parse --short=7 HEAD 2>$null)
if (-not $hash) { $hash = "0000000" }
$dirty = [bool](& git -C $PSScriptRoot status --porcelain 2>$null)
$stamp = "$semver+$([DateTime]::UtcNow.ToString('yyyyMMdd.HHmmss')).g$hash"
if ($dirty) { $stamp += ".dirty" }

# --- Engine, import, tests -----------------------------------------------------------------------------------
$engine = Resolve-GodotEngine
$godot = $engine.Path
$steam = Install-GodotSteam
Write-GameSay "Importing project..."
Invoke-GameImport $godot
if ($SkipTests) {
    $stamp += ".untested"
    Write-Host "SKIPPING TESTS: this build is UNVERIFIED ($stamp)." -ForegroundColor Yellow
} else {
    & (Join-Path $PSScriptRoot "test_runner.ps1") -TestAll -NoImport
    if ($LASTEXITCODE -ne 0) {
        if (-not $Force) { Write-GameErr "BUILD ABORTED: tests failed."; exit 1 }
        $stamp += ".untested"
        Write-Host "Tests FAILED; exporting anyway (-Force): $stamp" -ForegroundColor Yellow
    }
}
Write-GameSay "Build stamp: $stamp"
[void](Install-GodotTemplates -Engine $engine -Targets $Platforms)

# --- Export --------------------------------------------------------------------------------------------------
$presets = @{ windows = "Windows Desktop"; linux = "Linux" }
$binaries = @{ windows = "$GameName.exe"; linux = "$GameName.x86_64" }
$stampFile = Join-Path $PSScriptRoot "version.txt"
$archives = @()
# UTF-8 without BOM (BuildVersion trims a BOM anyway; other readers may not).
[IO.File]::WriteAllText($stampFile, "$stamp`n", (New-Object Text.UTF8Encoding($false)))
try {
    foreach ($plat in $Platforms) {
        $outDir = Join-Path $PSScriptRoot "build/$plat"
        $full = [IO.Path]::GetFullPath($outDir) + [IO.Path]::DirectorySeparatorChar
        $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
            try { $_.Path -and ([IO.Path]::GetFullPath($_.Path)).StartsWith($full, [StringComparison]::OrdinalIgnoreCase) } catch { $false } })
        if ($running.Count -gt 0) { Write-GameErr "BUILD ABORTED: a build is running from $outDir (pid $(($running | ForEach-Object { $_.Id }) -join ', ')); close it and build again."; exit 1 }
        if (Test-Path -LiteralPath $outDir) { Remove-Item -LiteralPath $outDir -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
        $bin = Join-Path $outDir $binaries[$plat]
        $log = Join-Path $PSScriptRoot "test_logs/godot/export_$plat.log"
        Write-GameSay "Exporting $($presets[$plat]) -> $bin"
        & $godot --path $PSScriptRoot --headless --log-file $log --export-release $presets[$plat] $bin 2>&1 |
            Where-Object { $_ -match "ERROR|WARNING" } | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
        # Godot exits 0 on "completed with warnings": success is the files existing.
        $pck = [IO.Path]::ChangeExtension($bin, ".pck")
        foreach ($f in @($bin, $pck)) { if (-not (Test-Path -LiteralPath $f)) { Write-GameErr "BUILD FAILED: $f missing (log: $log)"; exit 1 } }
        # Next to the game: the app id (480, docs/SPEC.md 7.2), the stamp (pack_logs reads it), the Steam libraries.
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot "steam_appid.txt") -Destination $outDir
        Copy-Item -LiteralPath $stampFile -Destination $outDir
        if ($plat -eq "windows") {
            foreach ($f in @("pack_logs.ps1", "Pack_logs.bat")) {
                $src = Join-Path $PSScriptRoot "tools/release/$f"
                if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $outDir }
            }
        }
        # GodotSteam: Godot copies an installed GDExtension's libraries (and the Steam API library it lists as a
        # dependency) next to the binary itself. Without the addon installed the build runs solo + ENet only.
        $root = "${GameName}_${plat}_v$stamp"
        $archive = if ($plat -eq "windows") { Join-Path $PSScriptRoot "build/$root.zip" } else { Join-Path $PSScriptRoot "build/$root.tar.gz" }
        Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot "build") -File -Filter "${GameName}_${plat}_v*" -ErrorAction SilentlyContinue | Remove-Item -Force
        Write-GameSay "Archiving $archive"
        if ($plat -eq "windows") { Write-VerifiedZip -SourceDir $outDir -OutPath $archive -Root $root }
        else {
            $execs = @(Get-ChildItem -LiteralPath $outDir -File | Where-Object { $_.Name -eq $binaries[$plat] } | ForEach-Object { $_.Name })
            Write-VerifiedTarGz -SourceDir $outDir -OutPath $archive -Root $root -Executable $execs
        }
        $archives += $archive
    }
} finally {
    # Leave no stamp behind in the project root: an editor run must never pack or show a stale one.
    Remove-Item -LiteralPath $stampFile -Force -ErrorAction SilentlyContinue
}

Write-Host "Build complete: $stamp" -ForegroundColor Green
if (-not $steam) { Write-Host "  (no GodotSteam: these builds run solo + ENet only)" -ForegroundColor DarkGray }
foreach ($a in $archives) { Write-Host "  $a  ($([Math]::Round((Get-Item -LiteralPath $a).Length / 1MB, 1)) MB)" }
exit 0
