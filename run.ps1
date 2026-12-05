# run.ps1 - run the game (or open the editor) with the pinned engine from godot.manifest, fetched and checked by
# godot_env.ps1. Never kills anything.
#
#   .\run.ps1                         # the game, windowed
#   .\run.ps1 -Editor                 # the Godot editor on this project
#   .\run.ps1 -Crew 4 -Link coast     # 4 windows on this PC over ENet: the first hosts, the others join it; each has its
#                                     # own settings file and name. -AutoLaunch starts the match once all are in;
#                                     # -AutoPlay lets the bot behaviour play every window's own seat too.
#   .\run.ps1 -Seed 42 -Screen settings
#   .\run.ps1 -Shot tmp/menu.png      # save a screenshot of the menu and quit
#   .\run.ps1 -- --scene res://...    # anything after -- goes to the game (Boot: --help lists every flag).
#                                     # Call it from a pwsh prompt: `pwsh -File run.ps1 -- ...` rejects the bare --.
#   .\run.ps1 -Headless -- --help     # no window (a box without a display)
[CmdletBinding(PositionalBinding = $false)]
param(
    [switch]$Editor,
    [switch]$Headless,
    [int]$Crew = 0,
    [ValidateSet("off", "coast", "rough")][string]$Link = "off",
    [switch]$AutoLaunch,
    [switch]$AutoPlay,
    [int]$Port = 24600,
    [int]$Seed = 0,
    [string]$Scene = "",
    [string]$Screen = "",
    [string]$Shot = "",
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$GameArgs = @()
)
. "$PSScriptRoot/godot_env.ps1"
$ErrorActionPreference = "Stop"
$engine = Resolve-GodotEngine
[void](Install-GodotSteam)
Update-GameImport $engine.Path
$GameArgs = @($GameArgs | Where-Object { $_ -ne "--" })
if ($Seed -ne 0) { $GameArgs += @("--seed", "$Seed") }
if ($Scene -ne "") { $GameArgs += @("--scene", $Scene) }
if ($Screen -ne "") { $GameArgs += @("--menu-screen", $Screen) }
if ($Shot -ne "") { $GameArgs += @("--menu-shot", [IO.Path]::GetFullPath($Shot)) }

if ($Editor) {
    & $engine.Path --path $PSScriptRoot --editor
    exit $LASTEXITCODE
}
$engineArgs = @("--path", $PSScriptRoot)
if ($Headless) { $engineArgs += "--headless" }

if ($Crew -le 1) {
    & $engine.Path @engineArgs -- @GameArgs
    exit $LASTEXITCODE
}

# -Crew N: N windows tiled across the screen. Each gets its own settings file under tmp/crew/ so their names, colours
# and window sizes never fight over user://settings.cfg.
$crewDir = Join-Path $PSScriptRoot "tmp/crew"
New-Item -ItemType Directory -Force -Path $crewDir | Out-Null
$procs = @()
for ($i = 0; $i -lt $Crew; $i++) {
    $name = if ($i -eq 0) { "Host" } else { "Player $($i + 1)" }
    $settings = Join-Path $crewDir "settings_$i.cfg"
    $a = @("--settings-file", $settings, "--net-name", $name, "--net-port", "$Port")
    if ($i -eq 0) {
        $a += @("--net-host", "--net-link", $Link)
        if ($AutoLaunch) { $a += @("--auto-launch", "$Crew") }
    } else {
        $a += @("--net-join", "127.0.0.1:$Port")
    }
    if ($AutoPlay) { $a += "--auto-play" }
    $col = $i % 2; $row = [Math]::Floor($i / 2)
    $win = @("--resolution", "960x540", "--position", "$(40 + $col * 980),$(40 + $row * 580)")
    $all = @($engineArgs) + $win + @("--") + $a + $GameArgs
    $procs += Start-Process -FilePath $engine.Path -ArgumentList $all -PassThru
    Start-Sleep -Milliseconds $(if ($i -eq 0) { 1500 } else { 300 })   # the host listens before anyone calls
}
Write-Host "Started $Crew windows (PIDs $($procs.Id -join ', ')). Close them to finish." -ForegroundColor Cyan
$procs | Wait-Process
exit 0
