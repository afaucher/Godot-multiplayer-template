# run.ps1 - run the game (or open the editor) with the pinned engine from godot.manifest, fetched and checked by
# godot_env.ps1. Never kills anything.
#
#   .\run.ps1                         # the game, windowed
#   .\run.ps1 -Editor                 # the Godot editor on this project
#   .\run.ps1 -- --scene res://...    # anything after -- goes to the game (Boot: --scene, --run-test, --help).
#                                     # Call it from a pwsh prompt: `pwsh -File run.ps1 -- ...` rejects the bare --.
#   .\run.ps1 -Headless -- --help     # no window (a box without a display)
#
# M2 adds -Crew N (N windows on one PC over ENet, docs/SPEC.md section 9).
param(
    [switch]$Editor,
    [switch]$Headless,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$GameArgs = @()
)
. "$PSScriptRoot/godot_env.ps1"
$ErrorActionPreference = "Stop"
$engine = Resolve-GodotEngine
[void](Install-GodotSteam)
Update-GameImport $engine.Path
$GameArgs = @($GameArgs | Where-Object { $_ -ne "--" })
if ($Editor) {
    & $engine.Path --path $PSScriptRoot --editor
} else {
    $engineArgs = @("--path", $PSScriptRoot)
    if ($Headless) { $engineArgs += "--headless" }
    & $engine.Path @engineArgs -- @GameArgs
}
exit $LASTEXITCODE
