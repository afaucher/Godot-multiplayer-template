# Decisions

Append-only: decisions made by the project owner, newest last. Proposals are labelled "proposed" until they are
decided here.

| Date | Decision |
|---|---|
| 2026-12-05 | No CI and no Steam uploads: tests and releases run locally, and builds ship as GitHub Release archives. |
| 2026-12-05 | Steam app id 480 (Spacewar) always; no rich presence. `LOBBY_GAME_KEY` keeps each game's lobbies apart. |
| 2026-12-05 | Windows and Linux builds; no Steam Deck–specific work. |
| 2026-12-05 | The placeholder game must be easy to replace: `GameMode` is the seam, the template's tests use the stub, and `new_project.ps1` removes the placeholder. |
| 2026-12-05 | 4 seats, every one always played: bots fill empty seats; one bot behaviour, no difficulty levels. |
| 2026-12-05 | Drop-in play: a player joining mid-match takes a bot's seat at once, with no waiting for the round. |
| 2026-12-05 | Networking is optimized for smooth play under high lag (owner authority, interpolation, scheduled effects, host arbitration with a grace window; `docs/networking.md`). The code is extracted, not forked: `scripts/net/core/` copied from babamech with its provenance recorded (`docs/net-provenance.md`), and a new, small session layer. |
| 2026-12-05 | Scripts are PowerShell only (no `.sh` twins). |

## Open for the owner (proposed)

- **Visual-test warning tolerance.** Under `-Visual` on Linux (xvfb), the runner ignores the V-Sync `WARNING:` the
  display server prints, and only in that mode. This is a narrow exception to "a warning fails the test". Proposed:
  keep it.
- **Graphics quality settings** (babamech's `GraphicsQuality` and the integrated-GPU relaunch) were left out, because
  the template is 2D. Proposed: add them only if a game made from it needs them.
- **Split `net_session.gd`** (about 1,050 lines against the target of 600) when it next grows. Proposed: move solo and
  pause, and the Steam lobby glue, into their own files.
