# Replacing the placeholder game

The template runs any game that implements `GameMode` (`scripts/flow/game_mode.gd`, `docs/SPEC.md` section 6). The menus,
lobby, load barrier, drop-in, results, rematch, builds and releases don't change when the game does. Rally
(`scripts/game/rally/`) is the worked example. `scripts/test_support/stub_mode.gd` is the contract at its smallest
(about 120 lines): read it first.

## Start a new game

1. On GitHub, click "Use this template", clone the new repo, then run `pwsh ./tools/new_project.ps1 -Name "Your Game"`.
   It renames everything, gives the Steam lobby key a fresh suffix, deletes Rally and its three tests, and writes
   `scripts/game/<your_game>/mode.gd`: four dots on a ring, steered with move left / move right, with a fixed-time
   match. Then it runs the tests. `-KeepPlaceholder` keeps Rally instead of writing the skeleton.
2. Grow the skeleton into your game. Keep `pwsh ./test_runner.ps1 -TestAll` green as you go:
   `test_game_mode_contract` checks your mode on every run.
3. Your input actions go in `InputSetup.ACTIONS` (`scripts/app/input_setup.gd`). Settings > Controls lists them and
   rebinds them, with no other work.

## The contract, method by method

| Method | Where it runs | What to do |
|---|---|---|
| `id()`, `display_name()` | everywhere | The registry key (`ModeRegistry.MODES`) and the lobby's name for it. Event kinds are `"<id>.*"`. |
| `options_schema()` | lobby | `[{key, label, type: bool / int / enum / float, default, min, max, choices}]`. The lobby builds the host's controls from it and replicates the values. |
| `profile_schema()` | lobby | Extra per-player fields (a loadout). `[]` for none. |
| `build(seed, opts, seats)` | every machine | Build the match from these inputs only and return its root node. The same inputs must give the same match: use `RandomNumberGenerator` objects seeded from `seed`, never `randf()`. |
| `checksum()` | every machine | A string summarising what `build` made. The barrier compares it, and a machine whose checksum differs is kicked ("Desync"). |
| `start(at)` | every machine | The match runs from shared-clock time `at` (`Net.host_time()`). |
| `tick(dt)` | every machine | Every frame. Simulate the seats with `Net.resolves(seat)` true, stream them (`Net.stream().set_local`), and show the others from `Net.stream().puppet(seat)`. |
| `host_tick(dt)` | host | Host decisions: scores, the end of the match. |
| `on_event(from, kind, data, stamp)` | every machine | Your `"<id>.*"` events, from `Net.request()` (sent to the host) and `Net.broadcast()` (sent from the host). |
| `on_seat_changed(seat, owner, epoch)` | every machine | Someone dropped in or out: hand the seat's actor over in place. Drop the old local stream and set the new epoch. |
| `late_join_state()` / `apply_late_join(state)` | host / joiner | Everything a fresh machine needs to show the match as it is now. The contract test checks that a round trip gives the same `checksum()` and `public_state()`. |
| `make_bot(seat)` | host | The one bot behaviour (no difficulty levels). Every seat no human holds is always played by it. |
| `is_over()`, `results()` | host | `results()` returns `{outcome, winner_seats, placements, stats: {stat_id: {seat: value}}, length_s}`. |
| `public_state()` | every machine | What the HUD reads. Include `time_left` to get a countdown clock. |
| `stats_schema()` | results board | `[{id, label, better: "high" / "low", format}]`. The board highlights each stat's leader. |
| `hud_scoreline(state)` | HUD | One `{label, value}` per seat for the strip at the top. |

## Networking a new thing

Read `docs/networking.md` sections 3, 5 and 8 first. Every new thing is exactly one of four shapes:

- **Scheduled effect.** Broadcast `{params, start_t}` once; every machine runs the same pure function of the shared
  clock. Rally's ball works this way.
- **Owned actor.** Its owner streams it; everyone else interpolates it. Other machines change it only through verbs
  that its owner applies. Rally's paddles and the skeleton's dots work this way.
- **Host-arbitrated object.** Clients send requests; the host decides once and tells everyone. Rally's goals work this
  way.
- **Cosmetic.** Local only, with its own RNG.

Every class under `scripts/game/` declares `net_fields()`, classifying every script variable as `SPAWN`, `OWNER`,
`PRIVATE` or `LOCAL` (`tests/test_net_contract.gd`). Game code never touches the network directly: it uses `Net`
(`scripts/net/session/net.gd`) and `Session`.

## Tests to add for a game

- A rules test with no networking, in one process (like `tests/test_rally_rules.gd`).
- A `NetTest` for each networked shape. Run it under `off` and `coast` (add `rough` for anything moving), with 2-3
  processes, and check that every machine agrees within a measured tolerance (like `tests/test_net_ball.gd` and
  `tests/test_net_goal.gd`).
- New screens or HUD widgets go in `UiFixture.CASES`, so the layout, focus and visual tests check them.
