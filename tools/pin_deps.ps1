# tools/pin_deps.ps1 - download every dependency in godot.manifest (both platforms' engines, the export templates,
# GodotSteam when godotsteam.url is set) and write their sha256 into godot.manifest.
#
#   .\tools\pin_deps.ps1            # pin what is not pinned yet (after editing a version or URL)
#   .\tools\pin_deps.ps1 -Repin     # re-download and re-pin everything (the old hashes are replaced)
#
# Godot's own downloads are checked against the release's SHA512-SUMS.txt before their sha256 is recorded, so a pin
# can't capture a corrupted or substituted file. GodotSteam has no published sums: check its release page by hand.
# Then commit godot.manifest. Nothing else writes hashes.
param([switch]$Repin)
. "$PSScriptRoot/../godot_env.ps1"

$env:MPT_ALLOW_UNPINNED = "1"
$m = Read-GameManifest
$pin = Get-GodotPin
$items = @()
foreach ($plat in @("windows", "linux")) {
    $a = Get-GodotAsset $pin.Tag $plat
    $items += [PSCustomObject]@{ Key = $a.Key; Url = "$GodotMirror/$($pin.Tag)/$($a.Zip)"; Name = $a.Zip }
}
$tpz = "Godot_v$($pin.Tag)_export_templates.tpz"
$items += [PSCustomObject]@{ Key = "templates"; Url = "$GodotMirror/$($pin.Tag)/$tpz"; Name = $tpz }
if ($m["godotsteam.url"]) {
    $u = $m["godotsteam.url"]
    $items += [PSCustomObject]@{ Key = "godotsteam"; Url = $u; Name = [IO.Path]::GetFileName(([Uri]$u).AbsolutePath) }
}

# The release's published SHA-512 list: file name -> hash.
$sums = @{}
$sumsFile = Join-Path $GameDownloads "SHA512-SUMS-$($pin.Tag).txt"
New-Item -ItemType Directory -Force -Path $GameDownloads | Out-Null
Invoke-WebRequest -Uri "$GodotMirror/$($pin.Tag)/SHA512-SUMS.txt" -OutFile $sumsFile -UseBasicParsing
foreach ($line in Get-Content -LiteralPath $sumsFile) {
    $p = $line -split '\s+', 2
    if ($p.Count -eq 2) { $sums[$p[1].Trim()] = $p[0].ToLowerInvariant() }
}

foreach ($it in $items) {
    if ($m["sha256.$($it.Key)"] -and -not $Repin) { Write-Host "  pinned   $($it.Key)" -ForegroundColor DarkGray; continue }
    if ($Repin) { Set-GameManifestValue "sha256.$($it.Key)" ""; Remove-Item -LiteralPath (Join-Path $GameDownloads $it.Name) -Force -ErrorAction SilentlyContinue }
    $dl = Get-VerifiedDownload $it.Url $it.Name $it.Key
    if ($it.Key -ne "godotsteam") {
        $want = $sums[$it.Name]
        $have = (Get-FileHash -LiteralPath $dl.Path -Algorithm SHA512).Hash.ToLowerInvariant()
        if (-not $want -or $want -ne $have) {
            Remove-Item -LiteralPath $dl.Path -Force
            throw "$($it.Name) does not match Godot's SHA512-SUMS.txt (expected $want). Deleted; not pinned."
        }
        Write-Host "  verified $($it.Name) against SHA512-SUMS.txt" -ForegroundColor DarkGray
    }
    Set-GameManifestValue "sha256.$($it.Key)" $dl.Sha256
    Write-Host "  PINNED   $($it.Key) = $($dl.Sha256)" -ForegroundColor Green
    if ($it.Key -eq "templates") { Remove-Item -LiteralPath $dl.Path -Force }   # ~1 GB; Install-GodotTemplates fetches it again when needed
}
Write-Host "godot.manifest updated. Review the diff and commit it." -ForegroundColor Cyan
