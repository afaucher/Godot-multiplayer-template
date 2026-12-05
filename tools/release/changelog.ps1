# changelog.ps1 - CHANGELOG.md and VERSION helpers for release.ps1 (dot-sourced). Pure string functions, no I/O, so
# they are easy to check by hand:  . ./tools/release/changelog.ps1; Get-BumpedVersion "0.1.9" "minor"   # 0.2.0
#
# CHANGELOG.md follows Keep a Changelog: a "## [Unreleased]" section, then "## [x.y.z] - yyyy-MM-dd" sections, newest
# first. A release moves Unreleased's entries under a new version heading and leaves an empty Unreleased on top.

function Get-BumpedVersion([string]$Version, [string]$Part) {
    if ($Version -notmatch '^(\d+)\.(\d+)\.(\d+)$') { throw "VERSION '$Version' is not a plain semver (x.y.z)." }
    $maj = [int]$Matches[1]; $min = [int]$Matches[2]; $pat = [int]$Matches[3]
    switch ($Part) {
        "major" { return "$($maj + 1).0.0" }
        "minor" { return "$maj.$($min + 1).0" }
        "patch" { return "$maj.$min.$($pat + 1)" }
        default { throw "Unknown bump '$Part' (patch, minor, major)." }
    }
}

# The lines of the "## [Unreleased]" section (without its heading), trimmed of blank lines at both ends.
function Get-UnreleasedLines([string]$Text) {
    $lines = $Text -split "`r?`n"
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^## \[Unreleased\]') { $start = $i; break } }
    if ($start -lt 0) { throw "CHANGELOG.md has no '## [Unreleased]' section." }
    $end = $lines.Count
    for ($i = $start + 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^## \[') { $end = $i; break } }
    $body = @($lines[($start + 1)..($end - 1)])
    if ($end -eq $start + 1) { $body = @() }
    while ($body.Count -gt 0 -and $body[0].Trim() -eq "") { $body = @($body | Select-Object -Skip 1) }
    while ($body.Count -gt 0 -and $body[$body.Count - 1].Trim() -eq "") { $body = @($body | Select-Object -SkipLast 1) }
    return , $body
}

# True when the Unreleased section has at least one entry ("- ..." line).
function Test-UnreleasedHasEntries([string]$Text) {
    return [bool](@(Get-UnreleasedLines $Text | Where-Object { $_ -match '^\s*[-*] \S' }).Count)
}

# The whole changelog with Unreleased's entries moved under "## [$Version] - $Date" and an empty Unreleased on top.
function Get-ReleasedChangelog([string]$Text, [string]$Version, [string]$Date) {
    $nl = if ($Text -match "`r`n") { "`r`n" } else { "`n" }
    $lines = $Text -split "`r?`n"
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^## \[Unreleased\]') { $start = $i; break } }
    if ($start -lt 0) { throw "CHANGELOG.md has no '## [Unreleased]' section." }
    if ($Text -match "(?m)^## \[$([regex]::Escape($Version))\]") { throw "CHANGELOG.md already has a section for $Version." }
    $end = $lines.Count
    for ($i = $start + 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^## \[') { $end = $i; break } }
    $body = Get-UnreleasedLines $Text
    $out = @()
    if ($start -gt 0) { $out += $lines[0..($start - 1)] }
    $out += @("## [Unreleased]", "", "## [$Version] - $Date", "") + $body + @("")
    if ($end -lt $lines.Count) { $out += $lines[$end..($lines.Count - 1)] }
    return (($out -join $nl).TrimEnd() + $nl)
}

# The release notes for one version: its section's lines, without the heading.
function Get-VersionNotes([string]$Text, [string]$Version) {
    $lines = $Text -split "`r?`n"
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match "^## \[$([regex]::Escape($Version))\]") { $start = $i; break } }
    if ($start -lt 0) { throw "CHANGELOG.md has no section for $Version." }
    $end = $lines.Count
    for ($i = $start + 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^## \[') { $end = $i; break } }
    if ($end -eq $start + 1) { return "" }
    return (@($lines[($start + 1)..($end - 1)]) -join "`n").Trim() + "`n"
}
