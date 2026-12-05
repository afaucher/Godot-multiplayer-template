# test_runner.ps1 - run headless Godot tests from tests/<name>.gd. Ported from babamech / cast, cross-platform.
#
#   .\test_runner.ps1 -TestName test_smoke                  # one test (comma-separate several)
#   .\test_runner.ps1 -TestAll                              # every tests/test_*.gd, in parallel
#   .\test_runner.ps1 -TestAll -Skip test_perf              # leave some out (comma-separate)
#   .\test_runner.ps1 -TestAll -NoImport                    # skip the import check (build.ps1 already imported)
#   .\test_runner.ps1 -TestName test_net_x -Link coast      # a net test under one link preset only
#   .\test_runner.ps1 -Visual                               # the VISUAL tests, in a real window, one at a time
#
# PASS RULE: exit code 0 AND the ">>> [TEST PASSED] <name> <<<" marker AND no "SCRIPT ERROR", "Parse Error", or engine
# "ERROR:" / "WARNING:" line in the output (flap: a warning is a bug we haven't read yet). Ordinary tests run headless
# under --fixed-fps 60 with the Dummy audio driver, each with its own --log-file under test_logs/godot/ (never the
# player's user://logs). Logs: test_logs/<name>.log / .err.log.
#
# ORDER: test_smoke runs first, alone; if it fails nothing else runs (inkwood gate.ps1). Then the parallel batch
# (max(2, min(12, cores - 4)) at a time), then NET runs, then SERIAL tests, one at a time with nothing else going.
# -TestAll takes a machine-wide lock so two gates never share the machine (inkwood): the second waits.
#
# MARKERS in a test's source:
#   const TEST_TIMEOUT := N    wall-clock limit max(-TimeoutSec, 1.5 N + 30) s (also a literal `timeout_sec = N`)
#   const SERIAL := true       measures wall-clock time: runs after everything else, alone
#   const REALTIME := true     paced by the real clock (a solo session, whose clock is the wall clock): runs under
#                              --max-fps 60 instead of --fixed-fps 60, so it doesn't spin a core waiting on real time
#   const VISUAL := true       needs real pixels: skipped by -TestAll, run by -Visual (windowed; MPT_SHOW_WINDOWS=1 is
#                              implied on Linux, which has no hidden desktop: use xvfb-run for a display-less box)
#   const PEERS := N           a NET test: N processes over ENet on localhost (a host, then N-1 clients) with
#                              --net-role host|client --net-index i --net-port P --net-peers N --net-link L, once per
#                              link in `const LINKS := [...]` (default "off", "coast"). Real time (--max-fps 60).
#                              Passes only if EVERY process exits 0, the host printed the marker and no log fails the
#                              rule above. Every run gets a random free UDP port; a host that can't bind is retried.
param(
    [string]$TestName = "",
    [switch]$TestAll,
    [switch]$NoImport,
    [int]$TimeoutSec = 120,
    [string]$Link = "",
    [int]$NetTimeoutSec = 90,
    [switch]$Visual,
    [string]$Skip = ""
)
. "$PSScriptRoot/godot_env.ps1"
$ErrorActionPreference = "Continue"
$engine = Resolve-GodotEngine
$godot = $engine.Path
[void](Install-GodotSteam)
$testsDir = Join-Path $PSScriptRoot "tests"
$logDir = Join-Path $PSScriptRoot "test_logs"
$script:godotLogs = Join-Path $logDir "godot"
New-Item -ItemType Directory -Force -Path $script:godotLogs | Out-Null

if (-not $Visual -and -not $TestAll -and $TestName -eq "") {
    Write-Host "Usage: ./test_runner.ps1 -TestName <name> | -TestAll | -Visual" -ForegroundColor Yellow
    Get-ChildItem (Join-Path $testsDir "test_*.gd") | ForEach-Object { Write-Host "  $($_.BaseName)" }
    exit 1
}
if (-not $NoImport) { Update-GameImport $godot }

$script:quiet = "--audio-driver Dummy"

function Start-Godot([string]$Name, [string]$Extra = "", [string]$Timing = "--fixed-fps 60", [string]$Display = "--headless") {
    $tag = $Name
    foreach ($k in @("--net-link", "--net-role", "--net-index")) {
        $m = [regex]::Match($Extra, [regex]::Escape($k) + '\s+(\S+)')
        if ($m.Success) { $tag += "." + $m.Groups[1].Value }
    }
    $glog = Join-Path $script:godotLogs "$tag.log"
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $godot
    $psi.Arguments = "--path `"$PSScriptRoot`" $Display $Timing $script:quiet --log-file `"$glog`" -- --run-test $Name $Extra"
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    return [PSCustomObject]@{ Proc = $p; Out = $p.StandardOutput.ReadToEndAsync(); Err = $p.StandardError.ReadToEndAsync() }
}

# The lines that fail a test whatever its exit code. "ERROR:" / "WARNING:" at the start of a line is how the engine
# reports push_error / push_warning and its own problems (leaked instances at exit, a missing resource ...).
$script:badLine = '(?m)^(SCRIPT ERROR|Parse Error|ERROR:|WARNING:)'
# -Visual only: lines the DISPLAY causes, not the game. Each entry needs a reason. Never applies to -TestAll.
#  - xvfb's software OpenGL (Mesa llvmpipe) has no swap control, so the engine can't set V-Sync on a virtual display.
$script:visualEnvLines = @("^WARNING: Could not set V-Sync mode, as changing V-Sync mode is not supported by the graphics driver\.")
function Test-Bad([string]$Text) {
    if ($Visual) {
        $kept = $Text -split "`r?`n" | Where-Object { $l = $_; -not ($script:visualEnvLines | Where-Object { $l -match $_ }) }
        $Text = $kept -join "`n"
    }
    return $Text -match $script:badLine
}
function Show-Bad([string]$Text, [string]$Prefix = "", [int]$Max = 15) {
    $Text -split "`r?`n" | Where-Object { $_ -match "ASSERT FAILED|SCRIPT ERROR|Parse Error|^ERROR:|^WARNING:|TEST FAILED|^\s+at:" } |
        Select-Object -First $Max | ForEach-Object { Write-Host "        $Prefix$_" }
}

function Get-TestSource([string]$Name) { return Get-Content -Raw (Join-Path $testsDir "$Name.gd") }
function Test-Marker([string]$Name, [string]$Const) { return (Get-TestSource $Name) -match "(?m)^const $Const\s*:=\s*true" }

# The largest literal value of `pattern` in tests/<name>.gd and the scripts it extends by path (several levels); 0 if none.
function Get-DeclaredMax([string]$Name, [string]$Pattern) {
    $best = 0.0
    $file = Join-Path $testsDir "$Name.gd"
    for ($depth = 0; $depth -lt 6 -and (Test-Path -LiteralPath $file); $depth++) {
        $src = Get-Content -Raw -LiteralPath $file
        foreach ($m in [regex]::Matches($src, $Pattern)) { $best = [Math]::Max($best, [double]$m.Groups[1].Value) }
        $e = [regex]::Match($src, '(?m)^extends\s+"res://([^"]+)"')
        if (-not $e.Success) { break }
        $file = Join-Path $PSScriptRoot $e.Groups[1].Value
    }
    return $best
}

function Get-TestTimeout([string]$Name) {
    $declared = [Math]::Max((Get-DeclaredMax $Name '(?m)^const TEST_TIMEOUT\s*:=\s*(\d+)'),
        (Get-DeclaredMax $Name '(?m)^\s*timeout_sec\s*=\s*(\d+(?:\.\d+)?)\s*(?:#.*)?$'))
    if ($declared -le 0) { return $TimeoutSec }
    return [Math]::Max($TimeoutSec, [int][Math]::Ceiling($declared * 1.5 + 30))
}

# A random UDP port free right now and not handed to another run of this runner. Random over 40000 ports so runners in
# other sessions rarely collide; the host-bind retry covers the rest.
$script:usedPorts = @{}
function Get-FreePort {
    for ($try = 0; $try -lt 200; $try++) {
        $p = Get-Random -Minimum 20000 -Maximum 60000
        if ($script:usedPorts.ContainsKey($p)) { continue }
        try { $u = [System.Net.Sockets.UdpClient]::new($p); $u.Close() } catch { continue }
        $script:usedPorts[$p] = $true
        return $p
    }
    throw "no free UDP port found"
}

function Start-Test([string]$Name, [string]$Display = "--headless") {
    $timing = if (Test-Marker $Name "REALTIME") { "--max-fps 60" } else { "--fixed-fps 60" }
    $g = Start-Godot $Name "--net-port $(Get-FreePort)" $timing $Display
    return [PSCustomObject]@{ Name = $Name; Proc = $g.Proc; Out = $g.Out; Err = $g.Err; Watch = [Diagnostics.Stopwatch]::StartNew(); Timeout = (Get-TestTimeout $Name) }
}

function Finish-Test($r, [string]$Note = "") {
    $left = [Math]::Max(0, [int](($r.Timeout - $r.Watch.Elapsed.TotalSeconds) * 1000))
    $timedOut = $false
    if (-not $r.Proc.WaitForExit($left)) { $timedOut = $true; try { $r.Proc.Kill($true) } catch {}; $r.Proc.WaitForExit() }
    $out = $r.Out.Result; $err = $r.Err.Result
    Set-Content -LiteralPath (Join-Path $logDir "$($r.Name).log") -Value $out
    Set-Content -LiteralPath (Join-Path $logDir "$($r.Name).err.log") -Value $err
    # A script error inside a coroutine can abort a test silently and still end in a PASS marker: the bad-line rule.
    $ok = (-not $timedOut) -and ($r.Proc.ExitCode -eq 0) -and ($out -match [regex]::Escape(">>> [TEST PASSED] $($r.Name) <<<")) -and -not (Test-Bad ($out + "`n" + $err))
    # The process's own run time: a test collected late (after a slower one ahead of it) still reports what it took.
    $secs = $r.Watch.Elapsed.TotalSeconds
    try { $secs = ($r.Proc.ExitTime - $r.Proc.StartTime).TotalSeconds } catch {}
    $secs = $secs.ToString("F1")
    if ($ok) { Write-Host "  PASS  $($r.Name)  ($secs s$Note)" -ForegroundColor Green }
    else {
        $why = if ($timedOut) { "timed out after $($r.Timeout) s" } else { "exit $($r.Proc.ExitCode)" }
        Write-Host "  FAIL  $($r.Name)  ($secs s, $why$Note)" -ForegroundColor Red
        Show-Bad ($out + "`n" + $err)
    }
    return $ok
}

# --- Net tests: several processes per run ------------------------------------------------------------------

function Get-NetSpec([string]$Name) {
    $src = Get-TestSource $Name
    $m = [regex]::Match($src, '(?m)^const PEERS\s*:=\s*(\d+)')
    if (-not $m.Success) { return $null }
    $links = @("off", "coast")
    $lm = [regex]::Match($src, '(?m)^const LINKS\s*:=\s*\[([^\]]*)\]')
    if ($lm.Success) { $links = @([regex]::Matches($lm.Groups[1].Value, '"([a-z]+)"') | ForEach-Object { $_.Groups[1].Value }) }
    if ($Link -ne "") { $links = @($Link) }
    $timeout = [Math]::Max($NetTimeoutSec, [int](Get-DeclaredMax $Name '(?m)^const NET_TIMEOUT\s*:=\s*(\d+)'))
    $own = Get-DeclaredMax $Name '(?m)^\s*net_timeout\s*=\s*(\d+(?:\.\d+)?)\s*(?:#.*)?$'
    if ($own -gt 0) { $timeout = [Math]::Max($timeout, [int][Math]::Ceiling($own + 20)) }
    return @{ Peers = [int]$m.Groups[1].Value; Links = $links; Timeout = $timeout }
}

function Start-NetRun([string]$Name, [int]$Peers, [string]$LinkName, [int]$Retry = 0) {
    $port = Get-FreePort
    $common = "--net-port $port --net-peers $Peers --net-link $LinkName"
    $procs = @([PSCustomObject]@{ Role = "host"; G = (Start-Godot $Name "--net-role host --net-index 0 $common" "--max-fps 60") })
    Start-Sleep -Milliseconds 400   # the host binds first; clients also retry while it starts
    for ($i = 1; $i -lt $Peers; $i++) {
        $procs += [PSCustomObject]@{ Role = "c$i"; G = (Start-Godot $Name "--net-role client --net-index $i $common" "--max-fps 60") }
    }
    return [PSCustomObject]@{ Name = $Name; Link = $LinkName; Peers = $Peers; Port = $port; Retry = $Retry; Label = "$Name [$LinkName]"; Procs = $procs; Watch = [Diagnostics.Stopwatch]::StartNew(); Timeout = (Get-NetSpec $Name).Timeout }
}

function Test-NetRunExited($run) { return @($run.Procs | Where-Object { -not $_.G.Proc.HasExited }).Count -eq 0 }

function Finish-NetRun($run) {
    $deadline = [DateTime]::Now.AddSeconds([Math]::Max(0, $run.Timeout - $run.Watch.Elapsed.TotalSeconds))
    foreach ($p in $run.Procs) {
        $left = [Math]::Max(0, ($deadline - [DateTime]::Now).TotalMilliseconds)
        if (-not $p.G.Proc.WaitForExit([int]$left)) { try { $p.G.Proc.Kill($true) } catch {}; $p.G.Proc.WaitForExit() }
    }
    $ok = $true; $why = @()
    foreach ($p in $run.Procs) {
        $out = $p.G.Out.Result; $err = $p.G.Err.Result
        $base = Join-Path $logDir "$($run.Name).$($run.Link).$($p.Role)"
        Set-Content -LiteralPath "$base.log" -Value $out
        Set-Content -LiteralPath "$base.err.log" -Value $err
        if ($p.G.Proc.ExitCode -ne 0) { $ok = $false; $why += "$($p.Role) exit $($p.G.Proc.ExitCode)" }
        if (Test-Bad ($out + "`n" + $err)) { $ok = $false; $why += "$($p.Role) error/warning lines" }
        if ($p.Role -eq "host" -and -not ($out -match [regex]::Escape(">>> [TEST PASSED] $($run.Name) <<<"))) { $ok = $false; $why += "no PASS marker from the host" }
        $p | Add-Member -NotePropertyName Text -NotePropertyValue ($out + "`n" + $err) -Force
    }
    $secs = $run.Watch.Elapsed.TotalSeconds.ToString("F1")
    $script:usedPorts.Remove($run.Port)
    $hostText = ($run.Procs | Where-Object { $_.Role -eq "host" }).Text
    if (-not $ok -and $run.Retry -lt 2 -and $hostText -match "the host opens port") {
        Write-Host "  RETRY $($run.Label)  (the host could not bind port $($run.Port); new port)" -ForegroundColor Yellow
        return "retry"
    }
    if ($ok) { Write-Host "  PASS  $($run.Label)  ($secs s, $($run.Procs.Count) processes)" -ForegroundColor Green }
    else {
        Write-Host "  FAIL  $($run.Label)  ($secs s: $($why -join ', '))" -ForegroundColor Red
        foreach ($p in $run.Procs) { Show-Bad $p.Text "[$($p.Role)] " 8 }
    }
    return $ok
}

# --- Schedule ----------------------------------------------------------------------------------------------

$names = if ($TestAll -or ($Visual -and $TestName -eq "")) { Get-ChildItem (Join-Path $testsDir "test_*.gd") | ForEach-Object { $_.BaseName } | Sort-Object } else { @($TestName -split '[\s,]+' | Where-Object { $_ -ne "" }) }
$skipNames = @($Skip -split '[\s,]+' | Where-Object { $_ -ne "" })
if ($skipNames.Count -gt 0) {
    $names = @($names | Where-Object { $skipNames -notcontains $_ })
    Write-Host "  (skipped by -Skip: $($skipNames -join ', '))" -ForegroundColor DarkGray
}
$failed = @(); $total = 0
$missing = @($names | Where-Object { -not (Test-Path -LiteralPath (Join-Path $testsDir "$_.gd")) })
foreach ($n in $missing) { Write-Host "  FAIL  $n  (no tests/$n.gd)" -ForegroundColor Red; $failed += $n; $total += 1 }
$names = @($names | Where-Object { $missing -notcontains $_ })

if ($Visual) {
    $names = @($names | Where-Object { Test-Marker $_ "VISUAL" })
    if ($names.Count -eq 0) { Write-Host "No visual tests (const VISUAL := true)." -ForegroundColor Yellow; exit 1 }
    foreach ($n in $names) {
        # A display without Vulkan (xvfb, a VM) would fall back to OpenGL with engine warnings, which fail the run:
        # Linux uses OpenGL from the start (MPT_VISUAL_DRIVER picks another, "" = the project's default).
        $drv = if ($null -ne $env:MPT_VISUAL_DRIVER) { $env:MPT_VISUAL_DRIVER } elseif ($IsLinux) { "opengl3" } else { "" }
        $extra = "--resolution 1600x900" + $(if ($drv -ne "") { " --rendering-driver $drv --disable-vsync" } else { "" })
        $r = Start-Test $n $extra
        $total += 1
        if (-not (Finish-Test $r ", visual")) { $failed += $n }
    }
} else {
    if ($TestAll) {
        $vis = @($names | Where-Object { Test-Marker $_ "VISUAL" })
        $names = @($names | Where-Object { $vis -notcontains $_ })
        if ($vis.Count -gt 0) { Write-Host "  (visual tests skipped, run with -Visual: $($vis -join ', '))" -ForegroundColor DarkGray }
        # One gate per machine (inkwood): a second -TestAll waits for the first.
        $script:gate = New-Object System.Threading.Mutex($false, "Global\${GameName}_test_gate")
        try { if (-not $script:gate.WaitOne(0)) { Write-Host "  (another -TestAll is running on this machine: waiting for it)" -ForegroundColor Yellow; [void]$script:gate.WaitOne() } }
        catch [System.Threading.AbandonedMutexException] { }
    }
    $netRuns = @()
    foreach ($n in $names) {
        $spec = Get-NetSpec $n
        if ($spec -ne $null) { foreach ($l in $spec.Links) { $netRuns += [PSCustomObject]@{ Name = $n; Peers = $spec.Peers; Link = $l; Retry = 0 } } }
    }
    $netNames = @($netRuns | ForEach-Object { $_.Name } | Select-Object -Unique)
    $plain = @($names | Where-Object { $netNames -notcontains $_ })
    $serial = @($plain | Where-Object { Test-Marker $_ "SERIAL" })
    $parallel = @($plain | Where-Object { $serial -notcontains $_ })

    # Smoke first, alone: a project that doesn't open makes every other failure noise.
    if ($TestAll -and $parallel -contains "test_smoke") {
        $parallel = @($parallel | Where-Object { $_ -ne "test_smoke" })
        $total += 1
        if (-not (Finish-Test (Start-Test "test_smoke"))) {
            Write-Host "test_smoke failed: the rest of the batch was not run." -ForegroundColor Red
            exit 1
        }
    }

    $max = [Math]::Max(2, [Math]::Min(12, [Environment]::ProcessorCount - 4))
    $running = @()
    foreach ($n in $parallel) {
        while ($true) {
            $done = @($running | Where-Object { $_.Proc.HasExited -or $_.Watch.Elapsed.TotalSeconds -gt $_.Timeout })
            foreach ($r in $done) {
                $total += 1
                if (-not (Finish-Test $r)) { $failed += $r.Name }
                $running = @($running | Where-Object { $_ -ne $r })
            }
            if ($running.Count -lt $max) { break }
            Start-Sleep -Milliseconds 50
        }
        $running += Start-Test $n
    }
    foreach ($r in $running) { $total += 1; if (-not (Finish-Test $r)) { $failed += $r.Name } }

    if ($netRuns.Count -gt 0) {
        $netMax = [Math]::Max(2, [Math]::Min(6, [int]([Environment]::ProcessorCount / 5)))
        $queue = [System.Collections.ArrayList]@($netRuns)
        $active = @()
        while ($queue.Count -gt 0 -or $active.Count -gt 0) {
            while ($queue.Count -gt 0 -and $active.Count -lt $netMax) {
                $next = $queue[0]; $queue.RemoveAt(0)
                $active += Start-NetRun $next.Name $next.Peers $next.Link $next.Retry
            }
            $doneRun = $active | Where-Object { (Test-NetRunExited $_) -or $_.Watch.Elapsed.TotalSeconds -gt $_.Timeout } | Select-Object -First 1
            if ($doneRun -eq $null) { Start-Sleep -Milliseconds 100; continue }
            $res = Finish-NetRun $doneRun
            if ($res -is [string]) {   # "retry" ($true -eq "retry" is true in PowerShell: test the type)
                $queue.Insert(0, [PSCustomObject]@{ Name = $doneRun.Name; Peers = $doneRun.Peers; Link = $doneRun.Link; Retry = $doneRun.Retry + 1 })
            } else {
                $total += 1
                if (-not $res) { $failed += $doneRun.Label }
            }
            $active = @($active | Where-Object { $_ -ne $doneRun })
        }
    }

    foreach ($n in $serial) {
        $total += 1
        if (-not (Finish-Test (Start-Test $n) ", serial")) { $failed += $n }
    }
}

# test_logs/passed.txt: the tree hash these tests last passed on (mutation_check.ps1 skips that baseline, flap).
$passed = $total - $failed.Count
if ($failed.Count -eq 0) {
    Write-Host "ALL $total PASSED" -ForegroundColor Green
    if ($TestAll) {
        $tree = (& git -C $PSScriptRoot stash create 2>$null); if (-not $tree) { $tree = (& git -C $PSScriptRoot rev-parse HEAD 2>$null) }
        if ($tree) { Set-Content -LiteralPath (Join-Path $logDir "passed.txt") -Value $tree }
    }
    exit 0
}
Write-Host "$passed / $total passed. FAILED: $($failed -join ', ')" -ForegroundColor Red
exit 1
