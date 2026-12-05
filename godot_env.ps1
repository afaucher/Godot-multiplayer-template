# godot_env.ps1 - install and VERIFY the pinned engine, export templates and GodotSteam inside the repo.
# Dot-sourced by build.ps1, test_runner.ps1, run.ps1, editor.ps1 and tools\*.ps1. Windows PowerShell 5.1 and pwsh 7 on
# Windows or Linux. Ported from bridge-to-friendship / inkwood (godot.manifest, deps in the repo, version refusal,
# APPDATA/XDG redirect) and babamech (import stamp); sha256 pinning is new.
#
# THE BUILD BRINGS ITS OWN DEPENDENCIES AND TOUCHES NOTHING ELSE ON THE MACHINE:
#   - nothing outside the repo is READ: a Godot on PATH or in another project is never used (MPT_GODOT is the one,
#     explicit, override: a worktree pointing at the main checkout's engine, or a trial);
#   - nothing outside the repo is WRITTEN: Godot's user-data / export-template directory is redirected into build/deps
#     (APPDATA on Windows, XDG_* on Linux) for every process started from here.
#
# Layout (build/ and tmp/ are gitignored; each gets a .gdignore so Godot never scans or packs them):
#   build/deps/downloads/                         verified archives (engine zips kept; the template .tpz removed after use)
#   build/deps/godot/<tag>/                       the engine (Windows: Godot_v<tag>_win64[_console].exe; Linux: Godot_v<tag>_linux.x86_64)
#   build/deps/godot-data/                        Godot's data dir: export_templates/<ver>/ (Windows: Godot/export_templates)
#
# API:
#   $g = Resolve-GodotEngine                      # .Path (console binary) .Tag .TemplateVersion
#   Install-GodotTemplates -Engine $g -Targets windows,linux
#   Install-GodotSteam                            # from godotsteam.url, or MPT_GODOTSTEAM_FROM; no-op (Steam off) when neither
#   Update-GameImport $g.Path                     # (re)import when sources changed since the last import
#   Invoke-GameImport $g.Path

$ErrorActionPreference = "Stop"

# --- Names new_project.ps1 rewrites ------------------------------------------------------------------------
$GameName = "MPTemplate"          # executable / archive name
$GameEnvPrefix = "MPT"            # MPT_GODOT, MPT_ALLOW_UNPINNED, MPT_GODOTSTEAM_FROM, MPT_SHOW_WINDOWS ...

$GameRoot = $PSScriptRoot
$GameOnWindows = ($PSVersionTable.PSEdition -eq "Desktop") -or $IsWindows
$GameManifest = Join-Path $GameRoot "godot.manifest"
$GameDeps = Join-Path $GameRoot "build/deps"
$GameDownloads = Join-Path $GameDeps "downloads"
$GameDataDir = Join-Path $GameDeps "godot-data"
$GodotMirror = "https://github.com/godotengine/godot-builds/releases/download"

function Get-GameEnv([string]$Key) { return [Environment]::GetEnvironmentVariable("${GameEnvPrefix}_$Key") }
function Write-GameErr([string]$Message) { Write-Host $Message -ForegroundColor Red }
function Write-GameSay([string]$Message) { Write-Host $Message -ForegroundColor Cyan }

# --- Manifest ----------------------------------------------------------------------------------------------

# All `key = value` pairs of godot.manifest (comments and blank lines skipped; an empty value is "").
function Read-GameManifest {
    if (-not (Test-Path -LiteralPath $GameManifest)) { throw "No godot.manifest at $GameManifest (it is committed: the checkout is incomplete)." }
    $out = [ordered]@{}
    foreach ($line in Get-Content -LiteralPath $GameManifest) {
        $m = [regex]::Match(($line -replace '#.*$', ''), '^\s*([A-Za-z0-9_.\-]+)\s*=\s*(.*?)\s*$')
        if ($m.Success) { $out[$m.Groups[1].Value] = $m.Groups[2].Value }
    }
    return $out
}

# Set (or add, at the end) `key = value` in godot.manifest, keeping every other line and comment as it is.
function Set-GameManifestValue([string]$Key, [string]$Value) {
    $lines = @(Get-Content -LiteralPath $GameManifest)
    $pattern = '^\s*' + [regex]::Escape($Key) + '\s*='
    $found = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $pattern) { $lines[$i] = "$Key = $Value"; $found = $true }
    }
    if (-not $found) { $lines += "$Key = $Value" }
    # UTF-8 without BOM, LF: the file is read by bash too.
    [IO.File]::WriteAllText($GameManifest, (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
}

# The engine pin: the godot-builds tag (4.7-stable) and the dotted form Godot reports and names its template dir with.
function Get-GodotPin {
    $tag = (Read-GameManifest)["godot"]
    if (-not $tag -or $tag -notmatch '^\d+(\.\d+){1,2}-(stable|beta\d*|rc\d*|dev\d*)$') {
        throw "godot.manifest: 'godot = $tag' is not a Godot release tag (e.g. 4.7-stable, 4.8-beta2)."
    }
    return [PSCustomObject]@{ Tag = $tag; TemplateVersion = $tag.Replace('-', '.') }
}

# --- Verified downloads ------------------------------------------------------------------------------------

function Get-FileSha256([string]$Path) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

# Download $Url into build/deps/downloads/$Name (reused when already there) and check it against the manifest's
# `sha256.<Key>`. A mismatch deletes the file and throws. No hash recorded: refused unless MPT_ALLOW_UNPINNED=1
# (tools/pin_deps.ps1 sets it, then records the hash).
function Get-VerifiedDownload([string]$Url, [string]$Name, [string]$Key) {
    New-Item -ItemType Directory -Force -Path $GameDownloads | Out-Null
    $file = Join-Path $GameDownloads $Name
    if (-not (Test-Path -LiteralPath $file)) {
        Write-GameSay "Downloading $Url"
        $part = "$file.part"
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12   # PS 5.1
        $old = $ProgressPreference; $ProgressPreference = "SilentlyContinue"   # the progress bar makes PS 5.1 crawl
        try { Invoke-WebRequest -Uri $Url -OutFile $part -UseBasicParsing -ErrorAction Stop }
        catch { Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue; throw "Download failed: $Url ($($_.Exception.Message))" }
        finally { $ProgressPreference = $old }
        Move-Item -LiteralPath $part -Destination $file -Force
    }
    $want = (Read-GameManifest)["sha256.$Key"]
    $have = Get-FileSha256 $file
    if (-not $want) {
        if ((Get-GameEnv "ALLOW_UNPINNED") -ne "1") {
            throw "godot.manifest has no sha256.$Key for $Name. Run .\tools\pin_deps.ps1 (or set ${GameEnvPrefix}_ALLOW_UNPINNED=1 for an unshippable trial)."
        }
        Write-Host "  UNPINNED $Name sha256 $have" -ForegroundColor Yellow
    } elseif ($want.ToLowerInvariant() -ne $have) {
        Remove-Item -LiteralPath $file -Force
        throw "sha256 MISMATCH for $Name`n  expected $want`n  got      $have`nThe file was deleted. If the pin is out of date, run .\tools\pin_deps.ps1; otherwise do not trust this download."
    }
    return [PSCustomObject]@{ Path = $file; Sha256 = $have }
}

# --- Data dir (export templates, editor settings) --------------------------------------------------------------

function Set-GodotDataDir {
    New-Item -ItemType Directory -Force -Path $GameDataDir | Out-Null
    # Godot looks for export templates in its user data dir: %APPDATA%\Godot on Windows, $XDG_DATA_HOME/godot on Linux.
    $env:APPDATA = $GameDataDir
    $env:XDG_DATA_HOME = $GameDataDir
    $env:XDG_CONFIG_HOME = Join-Path $GameDataDir "config"
    $env:XDG_CACHE_HOME = Join-Path $GameDataDir "cache"
    # build/ and tmp/ are inside res://: without a .gdignore Godot scans them and export_filter="all_resources" packs
    # them (bridge-to-friendship shipped its own editor settings and a tmp/ copy of two scripts that way).
    foreach ($d in @("build", "tmp", "test_logs")) {
        $dir = Join-Path $GameRoot $d
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $ig = Join-Path $dir ".gdignore"
        if (-not (Test-Path -LiteralPath $ig)) { New-Item -ItemType File -Path $ig -Force | Out-Null }
    }
}

function Get-GodotTemplateDir([string]$TemplateVersion) {
    if ($GameOnWindows) { return (Join-Path $GameDataDir "Godot/export_templates/$TemplateVersion") }
    return (Join-Path $GameDataDir "godot/export_templates/$TemplateVersion")
}

# --- Engine ------------------------------------------------------------------------------------------------

function Get-GodotAsset([string]$Tag, [string]$Platform) {
    if ($Platform -eq "windows") { return [PSCustomObject]@{ Zip = "Godot_v${Tag}_win64.exe.zip"; Key = "godot.windows"; Bin = "Godot_v${Tag}_win64_console.exe" } }
    return [PSCustomObject]@{ Zip = "Godot_v${Tag}_linux.x86_64.zip"; Key = "godot.linux"; Bin = "Godot_v${Tag}_linux.x86_64" }
}

# True when the binary at $Path answers --version with the pinned version ("4.7.stable.official.<hash>").
function Test-GodotVersion([string]$Path, [string]$TemplateVersion) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $false }
    try { $first = ((& $Path --version 2>&1 | Out-String).Trim() -split "`r?`n")[0] } catch { return $false }
    return ($first -eq $TemplateVersion -or $first.StartsWith("$TemplateVersion."))
}

function Install-GodotEngine([PSCustomObject]$Pin, [string]$Dir) {
    $plat = if ($GameOnWindows) { "windows" } else { "linux" }
    $a = Get-GodotAsset $Pin.Tag $plat
    $dl = Get-VerifiedDownload "$GodotMirror/$($Pin.Tag)/$($a.Zip)" $a.Zip $a.Key
    $tmp = Join-Path $GameDeps (".engine." + [IO.Path]::GetRandomFileName())   # same volume: the move is atomic
    try {
        Expand-Archive -LiteralPath $dl.Path -DestinationPath $tmp -Force
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        $files = Get-ChildItem -LiteralPath $tmp -Recurse -File | Where-Object { $_.Name -like "Godot_v*" }
        if (-not $files) { throw "$($a.Zip) holds no Godot binary." }
        foreach ($f in $files) { Move-Item -LiteralPath $f.FullName -Destination (Join-Path $Dir $f.Name) -Force }
        if (-not $GameOnWindows) { & chmod +x (Join-Path $Dir $a.Bin) }
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

# The pinned engine, installed on first use. Returns .Path (the console binary on Windows), .Tag, .TemplateVersion.
function Resolve-GodotEngine {
    $pin = Get-GodotPin
    Set-GodotDataDir
    $override = Get-GameEnv "GODOT"
    if ($override) {
        if (-not (Test-GodotVersion $override $pin.TemplateVersion)) { throw "${GameEnvPrefix}_GODOT=$override is not Godot $($pin.TemplateVersion) (godot.manifest)." }
        return [PSCustomObject]@{ Path = $override; Tag = $pin.Tag; TemplateVersion = $pin.TemplateVersion }
    }
    $plat = if ($GameOnWindows) { "windows" } else { "linux" }
    $dir = Join-Path $GameDeps "godot/$($pin.Tag)"
    $bin = Join-Path $dir (Get-GodotAsset $pin.Tag $plat).Bin
    if (-not (Test-GodotVersion $bin $pin.TemplateVersion)) {
        Write-GameSay "Installing Godot $($pin.Tag) into $dir ..."
        Install-GodotEngine $pin $dir
        if (-not (Test-GodotVersion $bin $pin.TemplateVersion)) { throw "The installed engine at $bin does not report $($pin.TemplateVersion)." }
    }
    return [PSCustomObject]@{ Path = $bin; Tag = $pin.Tag; TemplateVersion = $pin.TemplateVersion }
}

# --- Export templates --------------------------------------------------------------------------------------

function Get-GodotTemplateFiles([string]$Target) {
    switch ($Target) {
        "windows" { return @("windows_release_x86_64.exe", "windows_release_x86_64_console.exe") }
        "linux" { return @("linux_release.x86_64") }
        default { throw "Unknown export target '$Target' (windows, linux)." }
    }
}

# Install the release templates for $Targets from the pinned .tpz (~1 GB), extracting only those files.
function Install-GodotTemplates([PSCustomObject]$Engine, [string[]]$Targets) {
    $dir = Get-GodotTemplateDir $Engine.TemplateVersion
    $needed = @($Targets | ForEach-Object { Get-GodotTemplateFiles $_ })
    $missing = @($needed | Where-Object { -not (Test-Path -LiteralPath (Join-Path $dir $_)) })
    if ($missing.Count -eq 0) { return $dir }
    $name = "Godot_v$($Engine.Tag)_export_templates.tpz"
    Write-GameSay "Export templates $($Engine.TemplateVersion) missing ($($missing -join ', ')): fetching $name (~1 GB) ..."
    $dl = Get-VerifiedDownload "$GodotMirror/$($Engine.Tag)/$name" $name "templates"
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($dl.Path)
    try {
        foreach ($e in $zip.Entries) {
            if ($missing -contains $e.Name) { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $dir $e.Name), $true) }
        }
    } finally { $zip.Dispose() }
    Set-Content -LiteralPath (Join-Path $dir "version.txt") -Value $Engine.TemplateVersion
    foreach ($f in $needed) { if (-not (Test-Path -LiteralPath (Join-Path $dir $f))) { throw "Template $f is not in $name." } }
    if (-not $GameOnWindows) { Get-ChildItem -LiteralPath $dir -File -Filter "linux_*" | ForEach-Object { & chmod +x $_.FullName } }
    # The .tpz is large and every file we need is out: keep the disk (its hash stays pinned for the next fetch).
    if ((Get-GameEnv "KEEP_TPZ") -ne "1") { Remove-Item -LiteralPath $dl.Path -Force }
    return $dir
}

# --- GodotSteam ------------------------------------------------------------------------------------------------

# Puts GodotSteam into addons/godotsteam/ (everything there but README.md is gitignored). Source, in order:
#   MPT_GODOTSTEAM_FROM  a local addons/godotsteam folder or a plugin zip (not hash-checked: your own copy);
#   godotsteam.url       the pinned plugin zip (sha256.godotsteam).
# Neither: nothing is installed and the game runs without Steam (solo + ENet). Never an error: Steam is optional.
# The .gdextension comes with the binaries, so a checkout without them has no extension for Godot to fail to load.
function Install-GodotSteam {
    $dest = Join-Path $GameRoot "addons/godotsteam"
    $ext = Join-Path $dest "godotsteam.gdextension"
    $from = Get-GameEnv "GODOTSTEAM_FROM"
    $url = (Read-GameManifest)["godotsteam.url"]
    if (-not $from -and -not $url) {
        if (-not (Test-Path -LiteralPath $ext)) { Write-Host "  GodotSteam not installed (godotsteam.url empty): Steam is off; solo and ENet work." -ForegroundColor DarkGray }
        return $false
    }
    if (Test-Path -LiteralPath $ext) { return $true }
    $src = $from
    $tmp = $null
    try {
        if (-not $from) { $src = (Get-VerifiedDownload $url ([IO.Path]::GetFileName(([Uri]$url).AbsolutePath)) "godotsteam").Path }
        if ((Test-Path -LiteralPath $src -PathType Leaf) -and $src -like "*.zip") {
            $tmp = Join-Path $GameDeps (".godotsteam." + [IO.Path]::GetRandomFileName())
            Expand-Archive -LiteralPath $src -DestinationPath $tmp -Force
            $found = Get-ChildItem -LiteralPath $tmp -Recurse -File -Filter "godotsteam.gdextension" | Select-Object -First 1
            if (-not $found) { throw "$src has no godotsteam.gdextension." }
            $src = $found.Directory.FullName
        }
        if (-not (Test-Path -LiteralPath (Join-Path $src "godotsteam.gdextension"))) { throw "$src is not an addons/godotsteam folder (no godotsteam.gdextension)." }
        Write-GameSay "Installing GodotSteam from $src"
        Get-ChildItem -LiteralPath $src -Force | Where-Object { $_.Name -ne "README.md" } |
            ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $dest -Recurse -Force }
        return $true
    } finally { if ($tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } }
}

# --- Import ------------------------------------------------------------------------------------------------

# Headless runs never import by themselves: without this a new class_name is unknown ("Could not find type").
function Invoke-GameImport([string]$Godot) {
    $logDir = Join-Path $GameRoot "test_logs/godot"
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    # Its own --log-file: an import must never rotate the player's user://logs/godot.log (babamech W1.4).
    & $Godot --path $GameRoot --headless --log-file (Join-Path $logDir "import.log") --import 2>&1 | Out-Null
    $stamp = Join-Path $GameRoot ".godot/mpt_imported.stamp"
    if (Test-Path -LiteralPath (Split-Path $stamp)) { Set-Content -LiteralPath $stamp -Value (Get-Date -Format o) }
}

# Import only when a source file is newer than the last import (flap / babamech).
function Update-GameImport([string]$Godot) {
    $stamp = Join-Path $GameRoot ".godot/mpt_imported.stamp"
    $stale = -not (Test-Path -LiteralPath $stamp) -or -not (Test-Path -LiteralPath (Join-Path $GameRoot ".godot/global_script_class_cache.cfg"))
    if (-not $stale) {
        $since = (Get-Item -LiteralPath $stamp).LastWriteTime
        $dirs = @("scripts", "scenes", "assets", "tests", "addons") | ForEach-Object { Join-Path $GameRoot $_ } | Where-Object { Test-Path -LiteralPath $_ }
        $root = @("project.godot", "default_bus_layout.tres") | ForEach-Object { Join-Path $GameRoot $_ } | Where-Object { Test-Path -LiteralPath $_ }
        $stale = [bool](@(Get-ChildItem -Recurse -File -LiteralPath $dirs -ErrorAction SilentlyContinue) + @($root | ForEach-Object { Get-Item -LiteralPath $_ }) |
            Where-Object { $_.LastWriteTime -gt $since -and $_.Extension -ne ".import" -and $_.Extension -ne ".uid" } | Select-Object -First 1)
    }
    if ($stale) {
        Write-Host "Importing (sources changed since the last import)..."
        Invoke-GameImport $Godot
    }
}
