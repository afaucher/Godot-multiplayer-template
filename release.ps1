# release.ps1 - cut a release on this machine (docs/SPEC.md 8.4, docs/release.md). There is no CI and no Steam upload.
#
#   .\release.ps1 -Bump patch            # 0.1.0 -> 0.1.1
#   .\release.ps1 -Bump minor -Prerelease
#   .\release.ps1 -Bump patch -DryRun    # everything up to the build in a scratch worktree; prints the notes; pushes nothing
#
# 1. Refuses a dirty tree, a branch other than main / master, a branch behind its remote, an existing tag and an empty
#    "## [Unreleased]" in CHANGELOG.md.
# 2. Bumps VERSION, moves Unreleased's entries under "## [x.y.z] - <today>", commits "Release vx.y.z", tags vx.y.z.
# 3. Runs build.ps1 (the full test gate, then the Windows .zip and Linux .tar.gz). If it fails, the release commit and
#    tag are taken back off (they were made by this run on a clean tree) and nothing is pushed.
# 4. Writes build/SHA256SUMS.txt, pushes the commit and the tag, and runs `gh release create` with both archives, the
#    sums and that version's CHANGELOG section as the notes.
# Needs git, and gh logged in (`gh auth login`) for a real release.
[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Mandatory = $true)][ValidateSet("patch", "minor", "major")][string]$Bump,
    [switch]$DryRun,
    [switch]$Prerelease,
    [string]$Remote = "origin"
)
. "$PSScriptRoot/godot_env.ps1"
. "$PSScriptRoot/tools/release/changelog.ps1"
$ErrorActionPreference = "Stop"

function Invoke-Git {
    # Windows PowerShell 5.1 turns a native command's stderr into an error under "Stop"; git writes progress there.
    $ErrorActionPreference = "Continue"
    $out = & git -C $script:repo @args 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed:`n$out" }
    return $out
}

function Stop-Release([string]$Message) { Write-GameErr "RELEASE REFUSED: $Message"; exit 1 }

# --- Checks ----------------------------------------------------------------------------------------------------
$script:repo = $PSScriptRoot
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Stop-Release "git is not on PATH." }
$branch = (Invoke-Git rev-parse --abbrev-ref HEAD | Out-String).Trim()
if ($branch -notin @("main", "master")) { Stop-Release "releases are cut from main or master, not '$branch'." }
if ((Invoke-Git status --porcelain | Out-String).Trim() -ne "") { Stop-Release "the working tree has uncommitted changes (git status)." }
$current = (Get-Content -LiteralPath (Join-Path $repo "VERSION") -Raw).Trim().TrimStart([char]0xFEFF)
$next = Get-BumpedVersion $current $Bump
$tag = "v$next"
$changelogPath = Join-Path $repo "CHANGELOG.md"
$changelog = [IO.File]::ReadAllText($changelogPath)
if (-not (Test-UnreleasedHasEntries $changelog)) { Stop-Release "CHANGELOG.md's Unreleased section has no entries: say what changed first." }
if (& git -C $repo tag --list $tag) { Stop-Release "the tag $tag already exists." }
if (-not $DryRun) {
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { Stop-Release "the GitHub CLI (gh) is not on PATH (docs/release.md)." }
    & gh auth status *> $null
    if ($LASTEXITCODE -ne 0) { Stop-Release "gh is not logged in: run 'gh auth login' once (docs/release.md)." }
    Invoke-Git fetch $Remote $branch --tags | Out-Null
    $behind = [int]((Invoke-Git rev-list --count "HEAD..$Remote/$branch" | Out-String).Trim())
    if ($behind -gt 0) { Stop-Release "$branch is $behind commit(s) behind ${Remote}/${branch}: pull first." }
    if (& git -C $repo ls-remote --tags $Remote "refs/tags/$tag") { Stop-Release "$Remote already has the tag $tag." }
}
$date = [DateTime]::UtcNow.ToString("yyyy-MM-dd")
Write-GameSay "Release $current -> $next ($tag) on $branch$(if ($DryRun) { ' [DRY RUN]' })"

# --- Where the release commit is made ----------------------------------------------------------------------------
# A dry run works in a detached scratch worktree (tmp/release_dryrun) that shares this checkout's build/deps through a
# link, so the engine and templates are not fetched again. Nothing in this checkout changes.
$work = $repo
$depsLink = $null
if ($DryRun) {
    $work = Join-Path $repo "tmp/release_dryrun"
    if (Test-Path -LiteralPath $work) { try { Invoke-Git worktree remove --force $work | Out-Null } catch { }; Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    & git -C $repo worktree prune
    Invoke-Git worktree add --detach $work HEAD | Out-Null
    $deps = Join-Path $repo "build/deps"
    if (Test-Path -LiteralPath $deps) {
        New-Item -ItemType Directory -Force -Path (Join-Path $work "build") | Out-Null
        $depsLink = Join-Path $work "build/deps"
        $kind = if ($GameOnWindows) { "Junction" } else { "SymbolicLink" }
        New-Item -ItemType $kind -Path $depsLink -Target $deps | Out-Null
    }
    $script:repo = $work
}

$released = $false
$pushed = $false
try {
    [IO.File]::WriteAllText((Join-Path $work "VERSION"), "$next`n")
    $newLog = Get-ReleasedChangelog $changelog $next $date
    [IO.File]::WriteAllText((Join-Path $work "CHANGELOG.md"), $newLog)
    $notes = Get-VersionNotes $newLog $next
    $notesFile = Join-Path $PSScriptRoot "tmp/release_notes_$tag.md"
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $notesFile) | Out-Null
    [IO.File]::WriteAllText($notesFile, $notes)
    Invoke-Git add VERSION CHANGELOG.md | Out-Null
    Invoke-Git commit -q -m "Release $tag" | Out-Null
    if (-not $DryRun) { Invoke-Git tag -a $tag -m "Release $tag" | Out-Null }
    $released = $true

    # --- Build (tests first) -------------------------------------------------------------------------------------
    Write-GameSay "Building $tag (tests, then Windows and Linux)..."
    & (Join-Path $work "build.ps1") -Platforms windows, linux
    if ($LASTEXITCODE -ne 0) { throw "build.ps1 failed: see its output above." }
    $buildDir = Join-Path $work "build"
    $archives = @(Get-ChildItem -LiteralPath $buildDir -File | Where-Object { $_.Name -like "${GameName}_*_v$next+*" -and $_.Name -match '\.(zip|tar\.gz)$' })
    if ($archives.Count -ne 2) { throw "expected the Windows and Linux archives for $next in $buildDir, found: $($archives.Name -join ', ')" }
    foreach ($a in $archives) { if ($a.Name -match '\.(dirty|untested)') { throw "$($a.Name) is not a clean, tested build." } }
    $sums = Join-Path $buildDir "SHA256SUMS.txt"
    $lines = foreach ($a in $archives) { "$(Get-FileSha256 $a.FullName)  $($a.Name)" }
    [IO.File]::WriteAllText($sums, (($lines -join "`n") + "`n"))

    if ($DryRun) {
        $keep = Join-Path $PSScriptRoot "tmp/release_dryrun_out"
        if (Test-Path -LiteralPath $keep) { Remove-Item -LiteralPath $keep -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $keep | Out-Null
        foreach ($f in @($archives.FullName) + @($sums)) { Copy-Item -LiteralPath $f -Destination $keep }
        Copy-Item -LiteralPath $notesFile -Destination $keep
        Write-Host ""
        Write-Host "DRY RUN complete: nothing was committed, tagged or pushed here. Archives, sums and notes: $keep" -ForegroundColor Green
        Write-Host "--- release notes for $tag ---"
        Write-Host $notes
        exit 0
    }

    # --- Publish -------------------------------------------------------------------------------------------------
    Write-GameSay "Pushing $branch and $tag to $Remote..."
    $pushed = $true   # from here on, nothing is taken back: the remote may already have the commit
    Invoke-Git push $Remote $branch | Out-Null
    Invoke-Git push $Remote $tag | Out-Null
    $ghArgs = @("release", "create", $tag) + @($archives.FullName) + @($sums, "--title", $tag, "--notes-file", $notesFile, "--verify-tag")
    if ($Prerelease) { $ghArgs += "--prerelease" }
    & gh @ghArgs
    if ($LASTEXITCODE -ne 0) {
        Write-GameErr "gh release create failed. The commit and tag are pushed; retry by hand:"
        Write-Host "  gh $($ghArgs -join ' ')"
        exit 1
    }
    Write-Host "Released $tag." -ForegroundColor Green
    exit 0
} catch {
    $ErrorActionPreference = "Continue"
    Write-GameErr "RELEASE FAILED: $($_.Exception.Message)"
    if ($pushed) {
        Write-Host "The push had started: the release commit and tag stay. Fix the problem and finish by hand (docs/release.md)." -ForegroundColor Yellow
    } elseif ($released -and -not $DryRun) {
        # Take back this run's own commit and tag (the tree was clean before it started), so nothing half-done stays.
        & git -C $PSScriptRoot tag -d $tag 2>$null | Out-Null
        & git -C $PSScriptRoot reset -q --hard HEAD~1
        Write-Host "Took back the release commit and tag $tag; nothing was pushed." -ForegroundColor Yellow
    }
    exit 1
} finally {
    $ErrorActionPreference = "Continue"
    if ($DryRun) {
        # Remove the link first so removing the worktree can never reach the shared build/deps.
        if ($depsLink -and (Test-Path -LiteralPath $depsLink)) { [IO.Directory]::Delete($depsLink) }
        & git -C $PSScriptRoot worktree remove --force $work 2>$null
        & git -C $PSScriptRoot worktree prune
    }
}
