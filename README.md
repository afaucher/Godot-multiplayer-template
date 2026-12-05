# Godot Multiplayer Template

A reusable starting point for Godot 4.7 multiplayer games with friends: main menu, settings, a Steam lobby (ENet for
dev and LAN), a match, a score summary and back to the lobby, plus a pinned-engine build, semantic versioning and
GitHub Releases. Ships with **Rally**, a throwaway 4-player paddle game, as a placeholder that is built to be replaced;
every empty seat is a bot and players drop in and out mid-match.

**Status: M0 (skeleton, pinned engine, test runner, stamped builds).** The menus, lobby and game come in M1-M5
([`docs/SPEC.md`](docs/SPEC.md) section 11). Netcode design: [`docs/networking.md`](docs/networking.md).

## Use

Needs PowerShell (`pwsh` 7 on Linux; Windows PowerShell 5.1 or pwsh on Windows) and git. The first run downloads the
Godot version pinned in `godot.manifest` into `build/deps/` and checks its sha256.

```
pwsh ./test_runner.ps1 -TestAll     # every test
pwsh ./run.ps1                      # play;  pwsh ./run.ps1 -Editor  to open the editor
pwsh ./build.ps1                    # tests, then build/MPTemplate_windows_v<ver>.zip and _linux_v<ver>.tar.gz
```

Version: edit `VERSION` (semver). Builds are stamped `<VERSION>+<date>.<time>.g<commit>`; lobbies only pair identical
stamps. Steam (GodotSteam, app id 480) is optional: without it the game runs solo and over ENet. Releases (`release.ps1`)
arrive in M6. Rules for contributors and agents: [`AGENTS.md`](AGENTS.md).
