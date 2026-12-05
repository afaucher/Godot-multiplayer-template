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
