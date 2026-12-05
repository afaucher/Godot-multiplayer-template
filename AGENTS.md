# AGENTS.md

A reusable Godot 4.7 multiplayer template: menus, settings, a Steam lobby (ENet for dev and LAN), a 4-seat match where
bots fill empty seats and players drop in and out, results, back to the lobby, plus a pinned-engine build, semver and
GitHub Releases. The placeholder game (Rally) exists to be replaced. **Read `docs/SPEC.md` (what and why) and
`docs/networking.md` (the netcode contract) before changing behaviour.** Section 11 of the spec lists the milestones;
build only what the current milestone needs.

Scripts are PowerShell only (`pwsh` 7 on Linux, Windows PowerShell 5.1 or pwsh on Windows).

## Commands

| What | Command |
|---|---|
| Every test (run after any change) | `pwsh ./test_runner.ps1 -TestAll` |
| One test | `pwsh ./test_runner.ps1 -TestName test_smoke` |
| Run the game / the editor | `pwsh ./run.ps1` / `pwsh ./run.ps1 -Editor` |
| Stamped Windows + Linux builds | `pwsh ./build.ps1` (runs the tests first) |
| Re-pin engine / templates / GodotSteam | `pwsh ./tools/pin_deps.ps1 -Repin` |

The first run downloads the pinned engine into `build/deps/` and checks it against `godot.manifest`. Set
`MPT_GODOT=<path>` to use an engine you already have (it must be the pinned version). Logs: `test_logs/`.

**Test gate:** `-TestAll` must pass before you commit. A test passes only with exit 0, the PASS marker, and no
`SCRIPT ERROR` / `Parse Error` / `ERROR:` / `WARNING:` line: fix warnings, don't silence them.

## Rules (each names the test that enforces it)

Networking (`docs/networking.md` section 5; `tests/test_net_contract.gd`):
1. No network or Steam code outside `scripts/net/`: no `Engine.get_singleton("Steam")`, `Steam.*`,
   `SteamMultiplayerPeer`, `ENetMultiplayerPeer`, `@rpc`, `rpc(`, `send_bytes` or `multiplayer_peer`. Ask `Net` /
   `Session`. (lint `net_calls`, `steam_api`)
2. Never `unreliable_ordered`: GodotSteam sends it reliably. Never `MultiplayerSynchronizer` / `MultiplayerSpawner`.
   In `scripts/net/`, `send_bytes` names `TRANSFER_MODE_UNRELIABLE` and every `@rpc` is `"reliable"`.
   (lint `unreliable_ordered`, `high_level_sync`, `send_bytes_mode`, `rpc_reliable`)
3. No global randomness (`randf()`, `randi()`, `randomize()`, ...) outside `scripts/net/`: gameplay uses the
   match-seeded RNG, looks their own `RandomNumberGenerator`. (lint `global_random`)
4. `scripts/net/core/` names no class declared outside `scripts/net/`: pass things in instead, so the core can be
   re-copied byte for byte (`docs/net-provenance.md`). (core isolation)
5. Widening a lint allowlist needs a written reason in the entry and is a design decision: ask the user first.

Arriving with their milestones (add the rule here together with its test): complete `net_fields()` on every gameplay
class (M3), verbs-only changes to other entities and `Net.resolves(actor)` (M4), every screen usable by gamepad alone
and fitting 4 aspect ratios (M1), the game name surviving only in `docs/` after `new_project.ps1` (M7).

Build and versioning:
- `VERSION` is the only hand-edited version. The build stamp `<VERSION>+<yyyyMMdd>.<HHmmss UTC>.g<hash>[.dirty]` is
  written by `build.ps1` into `version.txt` and removed again; never commit `version.txt`. (`test_build_version`)
- Every change adds a line to `CHANGELOG.md` under **Unreleased** (Added / Changed / Fixed / Removed).
- A new non-resource file the game reads at runtime must be added to `include_filter` in `export_presets.cfg`, or it is
  missing from the shipped build.
- Engine, templates and GodotSteam are pinned with sha256 in `godot.manifest`. Never set `MPT_ALLOW_UNPINNED` for a
  build that leaves your machine.

## Layout and folder rules

```
scenes/              thin scenes: a root node and a script
scripts/app/         Boot, BuildVersion, settings, screens router
scripts/net/core/    game-free netcode copied from babamech (rule 4)      scripts/net/session/  the template's session layer
scripts/flow/        GameMode contract, MatchFlow                          scripts/ui/  screens, built in code
scripts/game/rally/  THE PLACEHOLDER (replace it: docs/game-mode-contract.md, M3)
scripts/test_support/  TestCase and helpers: never exported, never used by runtime code
tests/               test_*.gd, each `extends TestCase`, run by test_runner.ps1
tools/               pin_deps.ps1, archive.ps1, later release/ and new_project.ps1
```
(Folders appear with their milestone; the spec's section 4 has the full tree.)
- `game/` never imports from `ui/lobby` or `net/` internals; it talks to the `Net` / `Session` facades and `GameMode`.
- Runtime code never depends on `scripts/test_support/` (it is excluded from exports).
- UI is built in code; size Controls with `set_anchors_and_offsets_preset()`, not `set_anchors_preset()` (a Control
  already in the tree keeps a zero size).

## Writing tests

- `extends TestCase`, do the work in `setup()`, end with `finish()`. Use `check` / `eq` / `near`; report failures with
  `printerr` (the runner fails on `ERROR:` lines, so `push_error` is for real errors only).
- Wait on a condition (`await wait_until(...)`), never on N frames or a sleep.
- Take randomness out instead of widening tolerances. Each test starts from the same global seed.
- Check a new test against the broken code (it must fail) before trusting it.
- Never assert a Steam display name.
- Markers the runner reads: `const TEST_TIMEOUT`, `SERIAL`, `VISUAL`, `PEERS`, `LINKS` (see `test_runner.ps1`).

## Working rules

- Never kill Godot by image name; kill only by PID, and only processes you started.
- Don't run `build.ps1` while someone may be playtesting the last build (it refuses if one is running from `build/`).
- Put scratch files in `tmp/` (gitignored).
- Treat a diagnosis from reading code as a hypothesis; reproduce and measure before fixing.
- Label proposals "proposed". Decisions the user makes are appended to `docs/decisions.md` (append-only).
