# Testing

```powershell
pwsh ./test_runner.ps1 -TestAll                 # the gate: run before every commit
pwsh ./test_runner.ps1 -TestName test_net_lobby # one (comma-separate several)
pwsh ./test_runner.ps1 -TestName test_net_ball -Link rough
pwsh ./test_runner.ps1 -Visual                  # real pixels (Linux without a display: xvfb-run pwsh ...)
pwsh ./run.ps1 -Crew 4 -Link coast -AutoLaunch  # four windows on one PC, a bad network, hands-off start
```

## The pass rule

A test passes only if it exits 0, prints `>>> [TEST PASSED] <name> <<<`, and its output has no `SCRIPT ERROR`,
`Parse Error`, `ERROR:` or `WARNING:` line. An ObjectDB leak at exit counts as a warning. Fix warnings; don't silence
them. The one exception is a decision for the project owner: under `-Visual` on Linux, `xvfb` prints a V-Sync
`WARNING:` that the runner ignores, and only in that mode (`$script:visualEnvLines` in `test_runner.ps1`).

Logs: `test_logs/<name>.log` and `.err.log`, plus Godot's own log in `test_logs/godot/`. Tests never write to the
player's `user://logs`.

## How tests run

`test_smoke` runs first, alone, and nothing else runs if it fails. Then come the ordinary tests in parallel, then the
net tests, then the `SERIAL` tests one at a time. `-TestAll` holds a machine-wide lock.

| Marker (a `const` in the test) | Effect |
|---|---|
| `TEST_TIMEOUT := N` | wall-clock limit of max(-TimeoutSec, 1.5 N + 30) seconds |
| `REALTIME := true` | paced by the real clock (solo sessions): runs under `--max-fps 60`, not `--fixed-fps 60`, so it doesn't spin a core |
| `SERIAL := true` | measures wall time (`test_perf`): runs last, with nothing else going |
| `VISUAL := true` | needs real pixels: skipped by `-TestAll`, run by `-Visual`. Linux uses `--rendering-driver opengl3` (Vulkan is missing under xvfb); `MPT_VISUAL_DRIVER` overrides it |
| `PEERS := N` | a net test: N processes over ENet on localhost (one host, then clients), once per entry of `LINKS` (default `["off", "coast"]`) |

## What covers what

| Area | Tests |
|---|---|
| Project, build, names | `test_smoke`, `test_build_version`, `test_template_names`, `test_replace_placeholder` |
| Netcode rules (lint) | `test_net_contract` (rules 1-4 in `AGENTS.md`, `net_fields()` everywhere) |
| Net core | `test_net_link` (wire under coast), `test_net_link_sim` (the resend spike), `test_net_clock` |
| Session | `test_net_units` (seats, stream codec, puppet buffer), `test_net_handshake` (5 processes, refusals), `test_net_lobby`, `test_net_barrier`, `test_net_host_left`, `test_net_leaver`, `test_net_drop_in`, `test_steam_fake` (Steam lobby, browse, invite, avatars against a fake) |
| Game seam | `test_game_mode_contract`: every registered mode, plus the skeleton that `new_project.ps1` writes |
| Placeholder (deleted with it) | `test_rally_rules`, `test_net_ball` (off / coast / rough), `test_net_goal` |
| UI | `test_settings`, `test_ui_models`, `test_layout` (16:9, 16:10, 4:3, 21:9), `test_focus` (gamepad only), `test_pause_solo`, `test_visual` |
| The whole loop | `test_flow_solo`, `test_flow_loop` (3 processes through the real screens: lobby, countdown, loading, match, results, rematch, early back to lobby, host leaves) |
| Budget | `test_perf` (mean frame time below 2 ms and p99 below 8 ms with four bots, headless) |

The template's own tests use the stub mode (`scripts/test_support/stub_mode.gd`), never Rally, so a broken or deleted
placeholder can't break them.

## Writing a test

- `extends TestCase` (or `NetTest` for `PEERS`). Do the work in `setup()` (or in `run_host()` / `run_client()`) and
  end with `finish()`. Use `check` / `eq` / `near`.
- Wait on a condition (`await wait_until(...)`, `until(...)`, `wait_wall(...)`), never on N frames or a sleep.
- Take randomness out (a fixed seed: `Session.match_net.fixed_seed`) instead of widening a tolerance. A threshold in a
  net test cites the run that measured it.
- Before trusting a new test, run it against broken code and see it fail.
- Never assert a Steam display name.
- A new screen: add it to `UiFixture.CASES`, and the layout, focus and visual tests pick it up.

## Hands-off runs (CrewAuto)

The game itself accepts flags that drive the menus without clicks (`Boot` prints them all with `-- --help`):

```powershell
pwsh ./run.ps1 -Crew 4 -AutoLaunch -AutoPlay -- --opts points=3 --auto-quit
pwsh ./run.ps1 -Headless -- --solo --auto-launch 1 --auto-play --auto-quit
```

`--auto-play` drives your own seat with the bot behaviour (for a mode with an `autopilot` var, as Rally has).
`--mode` must name a registered mode: an unknown one prints a warning and the lobby keeps the default.

## Not built yet

`mutation_check.ps1` (replaying known bugs to prove the tests catch them) and the lab (`lab.ps1`, a scene browser for
tuning) from `docs/SPEC.md` section 9 are not in the template yet. Until they are, check each new test against broken
code by hand.
