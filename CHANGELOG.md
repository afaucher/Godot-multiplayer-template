# Changelog

All notable changes to this project are written here, newest first ([Keep a Changelog](https://keepachangelog.com/en/1.1.0/)).
Every change adds a line under **Unreleased** (Added / Changed / Fixed / Removed). `release.ps1 -Bump` moves them under
the new version and the section becomes the GitHub release notes.

## [Unreleased]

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
- Test runner: `const REALTIME := true` runs a test under `--max-fps 60` (wall-clock paced tests no longer spin a core),
  and each test reports its own run time.
