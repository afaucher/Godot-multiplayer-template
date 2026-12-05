# Changelog

All notable changes to this project are written here, newest first ([Keep a Changelog](https://keepachangelog.com/en/1.1.0/)).
Every change adds a line under **Unreleased** (Added / Changed / Fixed / Removed). `release.ps1 -Bump` moves them under
the new version and the section becomes the GitHub release notes.

## [Unreleased]

### Changed
- `NetLink` (the lag simulator) now shows the retransmit spike: under `loss`, a reliable event's first send is lost and
  it arrives a round trip later, holding back those behind it (`test_net_link_sim`; `docs/net-provenance.md`).
- `test_rally_rules`' bot match uses a fixed seed and more headroom (it takes about 85 s of wall time).
- `Flow` is pausable (only solo ever pauses the tree). The results board's time is a lobby option (`results_hold`).

### Removed
- The placeholder title screen (`scenes/title.tscn`), replaced by the menu.

### Added
- Specification (`docs/SPEC.md`) and networking contract (`docs/networking.md`).
- M0 skeleton: pinned engine, export templates and GodotSteam in `godot.manifest` with sha256 checks
  (`godot_env.ps1`, `tools/pin_deps.ps1`), the test runner, `build.ps1` (stamped Windows `.zip` and Linux `.tar.gz`),
  `Boot`, `BuildVersion`, `TestCase`, and the first tests (smoke, build version, net contract lint).
- `run.ps1` (game or editor with the pinned engine), committed `export_presets.cfg` (Windows Desktop, Linux),
  verified `.zip` / `.tar.gz` writer (`tools/archive.ps1`), `AGENTS.md` and `CLAUDE.md`.
- Netcode core copied from babamech (`scripts/net/core/`: wire, clock, link simulator, Steam link, telemetry, Steam
  identity / avatar / lobby) and the session layer (`scripts/net/session/`): `Session` autoload (solo, ENet, Steam;
  handshake with build and protocol checks; host watch; leave with linger), seats with epochs and bots, `NetMatch`
  (lobby, countdown, load barrier with checksum, drop-in mid-match, results, rematch), `NetStream` (owned-actor
  sampling at 30 Hz, host forwarding, epoch filter) and the `Net` facade.
- `Flow` autoload (`MatchFlow`) and the `GameMode` contract with `ModeRegistry`; `StubMode` for the template's tests.
- Rally, the placeholder game: four goals, a scheduled-trajectory ball, defender-decides hits with host arbitration,
  bots on empty seats, results and stats.
- Net tests (multi-process over ENet with the link simulator: off / coast / rough): handshake, lobby, barrier,
  drop-in, leaver, host left, clock, link, ball, goal; unit tests for seats, buffers, codecs, Rally rules and the
  GameMode contract; a fake Steam for lobby tests.
- Menus and settings (M1): `Screens` router (`scenes/menu.tscn`) following the session and match state; main menu
  (solo, host, quick join, browse, direct connect, settings, quit; build label, Steam chip, last end reason), Busy
  screen with Cancel, invite prompt, toasts, F1 key hints, F3 dev overlay, F4 telemetry mark. Settings with Profile,
  Video, Audio, Controls (keyboard / mouse / gamepad rebinding), Gameplay & accessibility, Network and About tabs;
  every change saves and applies live (`GameSettings`, `InputSetup`, `UiScale`). `Audio` autoload with generated
  sounds. UI built in code from one theme (`UiKit`).
- Lobby (roster with bots, avatars, ping, ready, kick; schema-driven match options; Ready / Start / long-press force
  start / countdown; invite; lobby code with Copy; last results), loading screen, HUD shell (`HudModel` + view), pause
  menu (solo pauses the tree and the shared clock: `Session.pause_solo`), results board with leaders and seat
  hand-overs, back to lobby / rematch / leave (M5). Results are written to `user://results/`.
- `Boot` flags: `--settings-file`, `--menu-screen`, `--menu-shot`, `--solo`, `--net-host`, `--net-join`, `--net-port`,
  `--net-name`, `--net-link`, `--mode`, `--opts`, `--seed`, `--auto-launch`, `--auto-relaunch`, `--auto-quit`,
  `--auto-play` (`CrewAuto`), and Steam's `+connect_lobby`. `run.ps1 -Crew N -Link L -AutoLaunch -AutoPlay`, `-Seed`,
  `-Screen`, `-Shot`.
- In-game "Pack logs for a bug report" (`LogPack`), and `pack_logs.ps1` + `Pack_logs.bat` shipped beside the Windows
  exe (M6).
- `release.ps1 -Bump patch|minor|major [-DryRun] [-Prerelease]`: bump `VERSION`, cut the CHANGELOG section, commit, tag,
  build (tests first), `SHA256SUMS.txt`, push, `gh release create` (M6).
- Tests: settings, layout at 16:9 / 16:10 / 4:3 / 21:9, gamepad focus, UI models, solo pause, the whole loop through
  the real screens (`test_flow_loop`), visual shots (`-Visual`; Linux uses OpenGL), frame budget (`test_perf`).
- `tools/new_project.ps1 -Name "Foo" [-KeepPlaceholder]`: rename the game everywhere outside `docs/`, give
  `LOBBY_GAME_KEY` a fresh suffix, replace Rally with a skeleton mode, reset `VERSION` and the changelog, run the tests
  (M7). `test_template_names` and `test_replace_placeholder` keep it honest; `test_game_mode_contract` also checks the
  skeleton.
- Docs: `game-mode-contract.md`, `net-provenance.md`, `testing.md`, `release.md`, `steam-playtest-checklist.md`,
  `decisions.md`; README, AGENTS.md and the spec's "as built" notes (section 11.1).
- Test runner: `const REALTIME := true` runs a test under `--max-fps 60` (wall-clock paced tests no longer spin a core),
  and each test reports its own run time.
