# Releasing

There is no CI and no Steam upload (decided 2026-12-05). A release is cut on a dev machine with `release.ps1`, and
playtesters download the archives from the GitHub release page. Lobbies only pair players whose build stamps match
exactly, so everyone in a session needs the same release.

## One-time setup

- Install the GitHub CLI and run `gh auth login` (HTTPS, with a token that can push to the repo and create releases).
- `pwsh ./build.ps1` must work on this machine. The first run fetches the pinned engine and export templates into
  `build/deps/` and checks their hashes against `godot.manifest`.
- To ship with Steam, fill in `godotsteam.url` and pin it with `pwsh ./tools/pin_deps.ps1 -Repin`. Without it, builds
  run solo and ENet only.

## Writing CHANGELOG entries

Every change adds a line under `## [Unreleased]` in `CHANGELOG.md`, in `### Added`, `### Changed`, `### Fixed` or
`### Removed` ([Keep a Changelog](https://keepachangelog.com/en/1.1.0/)). Write it for a playtester: what they will
notice, not which file changed. That section becomes the release notes.

## Cutting a release

```powershell
pwsh ./release.ps1 -Bump patch -DryRun   # rehearse: scratch worktree, full build, prints the notes, pushes nothing
pwsh ./release.ps1 -Bump patch           # 0.1.0 -> 0.1.1 (minor: 0.2.0, major: 1.0.0)
pwsh ./release.ps1 -Bump minor -Prerelease   # marked as a pre-release on GitHub (playtest builds)
```

What it does:
1. It refuses a dirty tree, a branch other than `main` / `master`, a branch behind `origin`, an existing tag, and an
   empty Unreleased section.
2. It bumps `VERSION`, moves the Unreleased entries under `## [x.y.z] - <date>`, commits "Release vx.y.z" and creates
   the annotated tag `vx.y.z`.
3. It runs `build.ps1`: the full test gate, then the Windows `.zip` and the Linux `.tar.gz`. If the build fails, the
   release commit and tag are removed again and nothing is pushed.
4. It writes `build/SHA256SUMS.txt`, pushes the commit and the tag, and runs `gh release create` with both archives,
   the sums, and that version's CHANGELOG section as the notes.

`-DryRun` makes its commit in a detached worktree under `tmp/release_dryrun`, which shares `build/deps` through a link.
It copies the archives, sums and notes to `tmp/release_dryrun_out/`, then removes the worktree. Your checkout and the
remote are untouched.

If `gh release create` fails after the push (network, auth), the script prints the exact `gh` command to finish by
hand. The commit and tag stay, because they are already on the remote.

## The build stamp

`build.ps1` writes `<VERSION>+<yyyyMMdd>.<HHmmss UTC>.g<hash>` into `version.txt`, packs it into the `.pck` and deletes
it from the project root afterwards. `.dirty` is added for uncommitted changes and `.untested` for `-SkipTests` /
`-Force`. A release refuses either. The menu, pause menu, results board and the lobby match key all read
`BuildVersion.text()`.

## Bug reports from playtesters

- In game: Settings > About > "Pack logs for a bug report" writes a zip to `user://bug_reports/` and opens the folder.
- Windows: double-click `Pack_logs.bat` next to the exe. It zips the logs onto the Desktop.
- The zip holds the Godot logs, the net telemetry (one CSV row per second per machine, with the clients' rows filed on
  the host), results, `settings.cfg` and `version.txt`. Ask both machines for theirs when the problem is lag. See
  `docs/networking.md` section 7.
