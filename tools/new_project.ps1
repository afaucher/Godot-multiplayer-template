# new_project.ps1 - turn a fresh copy of the template into your game (docs/SPEC.md 10). Run it once, on a new clone made
# with GitHub's "Use this template" (or any copy), from the repo root:
#
#   pwsh ./tools/new_project.ps1 -Name "Star Hop"                    # exe StarHop, env prefix STARHOP, mode star_hop
#   pwsh ./tools/new_project.ps1 -Name "Star Hop" -Exe Hop -EnvPrefix HOP -KeepPlaceholder
#
# It rewrites the template's name everywhere it is written outside docs/ (project.godot config/name, which also names
# the user-data folder; the exe and archive name; the <PREFIX>_GODOT... environment variables; pack_logs; README), gives
# LOBBY_GAME_KEY a fresh random suffix (keeps the other app-480 projects out of your lobby list), removes the
# placeholder game (Rally) and writes a skeleton mode in its place unless -KeepPlaceholder, resets VERSION to 0.1.0
# and CHANGELOG.md, deletes itself (template-only tooling), then runs the tests (-SkipTests to skip).
# It commits nothing: review `git status`, then commit.
[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Mandatory = $true)][string]$Name,
    [string]$Exe = "",
    [string]$EnvPrefix = "",
    [switch]$KeepPlaceholder,
    [switch]$SkipTests,
    [switch]$Force
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

# --- The template's names (what is replaced) ---------------------------------------------------------------------
$OldTitle = "Godot Multiplayer Template"
$OldExe = "MPTemplate"
$OldPrefix = "MPT"
$PlaceholderDir = "scripts/game/rally"
# Files outside the placeholder folder that exist only for it (tests/test_replace_placeholder.gd keeps this honest).
$PlaceholderTests = @("tests/test_rally_rules.gd", "tests/test_net_ball.gd", "tests/test_net_goal.gd")

function Stop-New([string]$Message) { Write-Host "NEW PROJECT REFUSED: $Message" -ForegroundColor Red; exit 1 }

# --- Names -----------------------------------------------------------------------------------------------------------
$Name = $Name.Trim()
if ($Name -eq "" -or $Name -match '["\\\r\n]') { Stop-New "-Name must be a plain title (no quotes, backslashes or new lines)." }
if ($Name -eq $OldTitle) { Stop-New "pick a name other than the template's." }
$words = @([regex]::Matches($Name, '[A-Za-z0-9]+') | ForEach-Object { $_.Value })
if ($words.Count -eq 0) { Stop-New "-Name needs at least one letter or digit." }
if ($Exe -eq "") { $Exe = ($words | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1) }) -join "" }
if ($Exe -notmatch '^[A-Za-z][A-Za-z0-9_]{0,39}$') { Stop-New "-Exe '$Exe' must start with a letter and use letters, digits and _ only." }
if ($EnvPrefix -eq "") { $EnvPrefix = $Exe.ToUpperInvariant() }
if ($EnvPrefix.Length -gt 16) { $EnvPrefix = $EnvPrefix.Substring(0, 16) }
if ($EnvPrefix -notmatch '^[A-Z][A-Z0-9]{1,15}$') { Stop-New "-EnvPrefix '$EnvPrefix' must be 2-16 capital letters or digits, starting with a letter." }
$ModeId = (($words | ForEach-Object { $_.ToLowerInvariant() }) -join "_")
if ($ModeId -notmatch '^[a-z]') { $ModeId = "game_$ModeId" }
if ($ModeId -in @("stub", "rally")) { $ModeId = "${ModeId}_game" }
$ModeClass = (($ModeId -split '_') | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1) }) -join ""
$ModeClass += "Mode"
$bytes = New-Object byte[] 6
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$alphabet = "abcdefghijklmnopqrstuvwxyz0123456789"
$suffix = -join ($bytes | ForEach-Object { $alphabet[$_ % $alphabet.Length] })
$LobbyKey = "$($Exe.ToLowerInvariant())_$suffix"

# --- Checks ----------------------------------------------------------------------------------------------------------
$projectFile = Join-Path $root "project.godot"
if (-not (Select-String -LiteralPath $projectFile -SimpleMatch "config/name=`"$OldTitle`"" -Quiet)) {
    Stop-New "project.godot is not named '$OldTitle': this copy was already renamed."
}
if ((Get-Command git -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath (Join-Path $root ".git"))) {
    if (-not $Force -and (& git -C $root status --porcelain)) { Stop-New "the working tree has uncommitted changes (commit them, or pass -Force)." }
}
Write-Host "New project: '$Name'  exe $Exe  env ${EnvPrefix}_*  lobby key $LobbyKey" -ForegroundColor Cyan
if (-not $KeepPlaceholder) { Write-Host "  placeholder game removed; skeleton mode '$ModeId' ($ModeClass) in scripts/game/$ModeId/" -ForegroundColor Cyan }

# --- Rewrite names in every text file outside docs/ --------------------------------------------------------------
$skipDirs = @(".git", ".godot", "build", "tmp", "test_logs", "docs")
$textExt = @(".gd", ".ps1", ".md", ".cfg", ".godot", ".manifest", ".bat", ".txt", ".tscn", ".tres", ".json", ".gitignore", ".url")
$self = @((Join-Path $root "tools/new_project.ps1"), (Join-Path $root "tools/new_project"))
$changed = 0
$files = Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object {
    $rel = $_.FullName.Substring($root.Length).TrimStart('\', '/').Replace('\', '/')
    $top = ($rel -split '/')[0]
    ($skipDirs -notcontains $top) -and ($textExt -contains $_.Extension.ToLowerInvariant() -or $_.Name -eq ".gitignore")
}
foreach ($f in $files) {
    if ($f.FullName -eq $self[0] -or $f.FullName.StartsWith($self[1] + [IO.Path]::DirectorySeparatorChar)) { continue }
    $text = [IO.File]::ReadAllText($f.FullName)
    $new = [regex]::Replace($text, 'const LOBBY_GAME_KEY := "[^"]*"', "const LOBBY_GAME_KEY := `"$LobbyKey`"")
    $new = $new.Replace($OldTitle, $Name).Replace($OldExe, $Exe)
    $new = $new.Replace("`$GameEnvPrefix = `"$OldPrefix`"", "`$GameEnvPrefix = `"$EnvPrefix`"")
    $new = [regex]::Replace($new, "\b${OldPrefix}_", "${EnvPrefix}_")
    $new = $new.Replace("$($OldPrefix.ToLowerInvariant())_imported", "$($EnvPrefix.ToLowerInvariant())_imported")
    if ($new -cne $text) {
        [IO.File]::WriteAllText($f.FullName, $new)
        $changed++
    }
}
Write-Host "  names rewritten in $changed files"

# --- The placeholder game -----------------------------------------------------------------------------------------
if (-not $KeepPlaceholder) {
    Remove-Item -LiteralPath (Join-Path $root $PlaceholderDir) -Recurse -Force
    foreach ($t in $PlaceholderTests) {
        foreach ($p in @($t, "$t.uid")) { Remove-Item -LiteralPath (Join-Path $root $p) -Force -ErrorAction SilentlyContinue }
    }
    $modeDir = Join-Path $root "scripts/game/$ModeId"
    New-Item -ItemType Directory -Force -Path $modeDir | Out-Null
    $skeleton = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "new_project/skeleton_mode.gd.tmpl"))
    $skeleton = $skeleton.Replace("__CLASS__", $ModeClass).Replace("__ID__", $ModeId).Replace("__TITLE__", $Name)
    [IO.File]::WriteAllText((Join-Path $modeDir "mode.gd"), $skeleton)
    $reg = Join-Path $root "scripts/flow/mode_registry.gd"
    $text = [IO.File]::ReadAllText($reg)
    $text = $text.Replace("`"rally`": `"res://$PlaceholderDir/mode.gd`",", "`"$ModeId`": `"res://scripts/game/$ModeId/mode.gd`",")
    [IO.File]::WriteAllText($reg, $text)
    $agents = Join-Path $root "AGENTS.md"
    $text = [IO.File]::ReadAllText($agents)
    $text = [regex]::Replace($text, '(?m)^scripts/game/rally/ +THE PLACEHOLDER.*$', ("scripts/game/$ModeId/").PadRight(20) + " the game (docs/game-mode-contract.md)")
    [IO.File]::WriteAllText($agents, $text)
}

# --- Version and changelog ------------------------------------------------------------------------------------------
[IO.File]::WriteAllText((Join-Path $root "VERSION"), "0.1.0`n")
$from = ""
if (Get-Command git -ErrorAction SilentlyContinue) { $from = (& git -C $root rev-parse --short=7 HEAD 2>$null) }
$log = @"
# Changelog

All notable changes to this project are written here, newest first ([Keep a Changelog](https://keepachangelog.com/en/1.1.0/)).
Every change adds a line under **Unreleased** (Added / Changed / Fixed / Removed). ``release.ps1 -Bump`` moves them under
the new version and the section becomes the GitHub release notes.

## [Unreleased]

### Added
- Started $Name from the Godot multiplayer template$(if ($from) { " (template commit $from)" }).

"@
[IO.File]::WriteAllText((Join-Path $root "CHANGELOG.md"), $log.Replace("`r`n", "`n"))

# --- Template-only tooling goes ---------------------------------------------------------------------------------------
Remove-Item -LiteralPath (Join-Path $PSScriptRoot "new_project") -Recurse -Force
Remove-Item -LiteralPath $PSCommandPath -Force
Remove-Item -LiteralPath (Join-Path $root ".godot") -Recurse -Force -ErrorAction SilentlyContinue   # class names changed: import fresh

Write-Host "Renamed. Next: read docs/game-mode-contract.md and replace scripts/game/ with your game." -ForegroundColor Green
if ($SkipTests) { exit 0 }
& (Join-Path $root "test_runner.ps1") -TestAll
exit $LASTEXITCODE
