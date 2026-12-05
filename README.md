# Godot Multiplayer Template

A reusable starting point for Godot 4.7 multiplayer games with friends. It includes:
- a main menu and settings;
- a Steam lobby (ENet for dev and LAN);
- a 4-seat match where every empty seat is a bot and players drop in and out mid-match;
- results, rematch and back to the lobby;
- a pinned-engine build, semantic versioning and GitHub Releases.

The netcode is built for smooth play under high lag ([`docs/networking.md`](docs/networking.md)). It ships with
**Rally**, a throwaway 4-player paddle game, as a placeholder built to be replaced.

## Start a game from it

Click "Use this template" on GitHub, clone your new repo, then:

```
pwsh ./tools/new_project.ps1 -Name "Your Game"   # rename everything, swap Rally for a skeleton mode, run the tests
```

Then grow the skeleton (`scripts/game/<your_game>/mode.gd`) into your game:
[`docs/game-mode-contract.md`](docs/game-mode-contract.md).

## Use

You need PowerShell (`pwsh` 7 on Linux; Windows PowerShell 5.1 or pwsh on Windows) and git. The first run downloads
the Godot version pinned in `godot.manifest` into `build/deps/` and checks its sha256.

```
pwsh ./run.ps1                         # play   (-Editor: open the editor)
pwsh ./run.ps1 -Crew 4 -Link coast     # four windows on this PC over a simulated bad network (-AutoLaunch: start alone)
pwsh ./test_runner.ps1 -TestAll        # every test: run before every commit
pwsh ./build.ps1                       # tests, then build/MPTemplate_windows_v<stamp>.zip and _linux_v<stamp>.tar.gz
pwsh ./release.ps1 -Bump patch         # bump, changelog, tag, build, GitHub release (-DryRun to rehearse)
```

- **Versions.** `VERSION` holds the semver, and `release.ps1 -Bump` bumps it. Builds are stamped `<VERSION>+<date>.<time>.g<commit>`, and
  lobbies only pair identical stamps.
- **Steam** (GodotSteam, app id 480) is optional. Without it, the game runs solo and over ENet.
- **Changes.** Every change adds a line to `CHANGELOG.md` under Unreleased.

## Docs

| | |
|---|---|
| [`AGENTS.md`](AGENTS.md) | rules for contributors and agents, each with the test that enforces it |
| [`docs/SPEC.md`](docs/SPEC.md) | what the template is and why |
| [`docs/networking.md`](docs/networking.md), [`docs/net-provenance.md`](docs/net-provenance.md) | the netcode contract, and where each file came from |
| [`docs/game-mode-contract.md`](docs/game-mode-contract.md) | replacing the placeholder with your game |
| [`docs/testing.md`](docs/testing.md) | the test runner, markers, what covers what, hands-off runs |
| [`docs/release.md`](docs/release.md) | releases and playtester bug reports |
| [`docs/steam-playtest-checklist.md`](docs/steam-playtest-checklist.md) | the two-PC Steam check |
| [`docs/decisions.md`](docs/decisions.md) | decisions made, and the ones still open |
