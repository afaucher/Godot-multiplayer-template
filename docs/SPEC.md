# Godot Multiplayer Template: Specification

Status: **draft v1**, 2026-12-05. Repository: **`afaucher/Godot-multiplayer-template`**. Placeholder game: **Rally**
(four-sided paddle-and-ball). It exists only to exercise the template and is meant to be deleted.

This spec turns what flap, cast and babamech (and, before them, bridge-to-friendship, inkwood, project_deep_space,
team-dark) built and learned into one reusable starting point. Each feature names the repo it comes from, so the port
starts from working code and not from a blank file. Where the repos disagree, the newest decision wins (babamech, then
cast, then flap). Where none of them has something a shipping game needs (semver, a changelog that feeds GitHub Releases, Linux builds),
this spec adds it and marks it **NEW**.

---

## 1. Goals and non-goals

### Goals
1. **Clone, rename, play.** A new project starts with `tools/new_project.ps1 -Name "Foo"`. That gives a project
   that builds, passes its tests, exports for Windows and Linux, finds friends through a Steam lobby, plays a match
   (a skeleton mode in place of Rally), shows a results screen and goes back to the lobby, with drop-in/drop-out
   throughout. The game itself is the only thing left to write.
2. **One seam for the game.** Everything game-specific sits behind the `GameMode` contract (§6). Menus, settings,
   lobby, loading barrier, results, return to lobby, build and release never change when the game changes.
3. **Co-op/versus netcode that feels good coast-to-coast** (80-120 ms RTT over Steam Datagram Relay, 1-2 % loss),
   using cast's **owner-authority** model. It is decided and proven in cast and babamech (§5).
4. **The infrastructure comes first** (bridge-to-friendship's post-mortem lesson #5). The clock, telemetry, link
   simulator, multi-process tests and contract lint ship on day one, before any gameplay is synced.
5. **Agent-friendly.** `AGENTS.md` holds the rules, and tests enforce each rule. Several agents can work in the repo
   at once.
6. **Reproducible builds.** The engine, GodotSteam and the export templates are pinned in one file and fetched
   automatically. Every build is stamped, and lobbies only pair identical builds.

### Non-goals (v1)
- Anti-cheat or a dedicated server. Play is friends-only and peer-hosted, as in every existing repo.
- Host migration. The host leaving ends the session for everyone, with the reason shown (cast, babamech).
- Rollback or lockstep netcode. cast's options table explains why (option E).
- macOS, mobile and web exports. The scripts leave room for them; they are not built or tested.
- Godot's `MultiplayerSynchronizer` / `MultiplayerSpawner`. They are banned (§5.7).
- More than 4 seats, bot difficulty levels, and anything that makes the placeholder game bigger than it needs to be.
  *(Decided 2026-12-05: 4 players with bots, no difficulty levels, drop-in play.)*
- CI (GitHub Actions) and Steam uploads (SteamPipe/steamcmd). Tests and releases run locally; builds ship as
  GitHub Release archives (§8.4). *(Decided 2026-12-05.)*
- Steam Deck–specific work (layout target, Steam Input, verification). Plain Linux desktop builds are in scope.

---

## 2. Player-facing flow

```
Boot ─► Main menu ─┬─► Settings ◄──────────────┐ (also from lobby + pause)
                   ├─► Play solo ─┐            │
                   ├─► Host ──────┤            │
                   ├─► Quick join ┼─► Lobby ───┼─► Loading barrier ─► Match ─► Results ─┐
                   ├─► Browse ────┘    ▲       │                                        │
                   ├─► Direct IP (dev/LAN)     │                                        │
                   └─► Quit        └───┴────────────────── Back to lobby / Rematch ◄────┘
```

Any player can leave at any time. A client leaving returns that player to the main menu. The host leaving ends the
session, and every client lands on the main menu with a toast giving the reason ("The host ended the session",
"Lost the host (no answer)").

### 2.1 Boot (`scenes/boot.tscn`, `Boot`)
*From babamech `scripts/app/boot.gd`.*
- Parses command-line user args (after `--`). See §9.3 for the full list.
- Loads settings (`--settings-file` override) and applies video and audio before the first frame draws.
- `--run-test <name>` runs `res://tests/<name>.gd` and quits. In an export it finds no test and exits 2 (tests run
  from the editor binary only).
- On the first launch on an integrated GPU, it relaunches once with the Compatibility renderer
  (babamech `GraphicsQuality.first_launch_relaunch`, guarded by `--no-renderer-relaunch`).
- Steam `+connect_lobby <id>` on the command line (Steam launched us to accept an invite) goes straight to joining
  that lobby.
- Then it opens the menu (or the scene from `--scene`, or the screen from `--menu-screen`).

### 2.2 Main menu (`scenes/menu.tscn`, `FrontEnd`)
*From babamech `ui/menu/front_end.gd`, flap's menu.*

| Item | Behaviour |
|---|---|
| **Play solo** | Opens an offline session (no transport) with the local player plus bots, straight into the lobby. It uses the same code path as online play: the lobby, barrier and results all run. |
| **Host** | Creates a Steam lobby using the lobby type from Settings > Network (Friends only by default). Without Steam it opens an ENet host on `DEFAULT_PORT`. Alone in the lobby, it still works (fill with bots). |
| **Quick join** | Joins the first open Steam lobby with the same game key and build and a free seat. Without Steam it joins ENet on `127.0.0.1:DEFAULT_PORT`. |
| **Browse** | **NEW** (Steam only): a lobby list showing host name, players/max, mode, state (lobby or in match) and ping estimate. Refresh, Join, and filters for friends only and hide in-match. |
| **Direct connect** | IP[:port] over ENet, for dev and LAN. It can be hidden in release builds with `features/direct_connect`. |
| **Settings** | §2.3 |
| **Quit** | |

The menu also shows:
- Build label, bottom left, from `BuildVersion.make_label()`.
- Steam status chip: "Steam: <persona>" or "Steam offline (LAN only)".
- Invite toast: an overlay invite or "Join game" received while in the menu asks "<friend> invited you. Join?".
  During a match it asks "Leave this match and join?" (cast `Session.invite_received`).
- **Busy** sub-screen while a lobby is opening or joining, with a Cancel button. Timeouts and failures come back as a
  plain reason ("No lobbies open right now", "Different build", "Lobby is full", "Couldn't reach the lobby").
- An animated backdrop that plays a bot-vs-bot attract match behind the menu. It is cosmetic and optional
  (babamech `MenuBackdrop`).

### 2.3 Settings (`ui/settings/`, `GameSettings`)
*From babamech `scripts/app/game_settings.gd` (persistence model), flap (control tabs), project_deep_space
`input_bindings.gd` (remapping).*

- **Persistence:** one `ConfigFile` at `user://settings.cfg` (never `res://`: project_deep_space saved bindings to
  `res://input_bindings.cfg`, which is read-only in an export). Writers load, set their keys and save, so independent
  features never overwrite each other's keys (BtF `character_config.gd`). `DEFAULTS` holds key → default and `SECTIONS` holds
  key → section. On load, each value is type-checked against its default and sanitized, and unknown keys are dropped.
  A broken file gives the defaults. `--settings-file` points tests and each `run.ps1 -Crew` window at their own file.
- **Every change saves at once and applies live.** There is no Apply button. Each tab has a "Reset to defaults" button.
- Reachable from the main menu, the lobby and the pause menu. The same screen and code are used in all three places.

| Tab | Settings |
|---|---|
| Profile | `player_name` ("" = Steam persona), `color` (preferred seat colour, resolved against the palette in the lobby) |
| Video | `fullscreen`, `resolution` (windowed size; fullscreen uses the display's), `vsync`, `msaa`, `quality` (low/med/high, -1 = auto-detect: low on an integrated GPU), `renderer` (auto / forward_plus / gl_compatibility, applied at next launch), `max_fps` |
| Audio | `master`, `music`, `sfx`, `ui` (0..1 linear on buses in `default_bus_layout.tres`), `mute_unfocused` |
| Controls | **Keyboard**, **Mouse** and **Gamepad** tabs (flap). Each lists its actions with the current binding and a Rebind button (project_deep_space `InputBindings.REMAPPABLE`). Bindings are saved in the `[input]` section. Includes invert/sensitivity where the game needs it, and "Reset bindings". |
| Gameplay & Accessibility | `ui_scale_floor` (babamech `UiScale`), `screen_shake` (on/off), `colorblind_palette` (seat colours from a CVD-safe set), `show_fps`, `show_net_stats` (ping/loss overlay) |
| Network | `lobby_type` (friends / public / invite-only), `link_sim` (off / coast / rough: the simulated link when this machine hosts, under **Diagnostics**, cast) |
| About | Version (full stamp), licenses (`assets/LICENSES.md`, flap), **Open logs folder**, **Pack logs for a bug report** (§8.6) |

Actions are registered in code (`InputSetup`, flap/cast/Ballista, using `physical_keycode`), not in `project.godot`,
so `project.godot` stays readable. Rebinds are layered over those defaults. `find_conflict` warns on a duplicate
binding. Gamepad buttons are shown with Xbox names (project_deep_space). Loading the bindings is skipped under
`--run-test`.
UI navigation must work with gamepad only. Every screen sets a focus neighbour chain and a default focus; this is
tested (§9.2).

### 2.4 Lobby (`ui/lobby/`, `LobbyScreen`)
*From babamech's hangar and cast's job board, with **NEW** ready/countdown, host match options panel and lobby browser
metadata.*

Layout: on the left, the **roster**; on the right, **match options** (host editable, read-only for clients); at the
bottom, actions and a status/notes line.

**Roster:** always **`MAX_SEATS` = 4 seats**, and a **bot plays every seat no human holds**. A full room is 4 humans.
A solo player gets 3 bots. There is no "add bot" or "fill with bots" option, and **bots have no difficulty levels**:
there is one bot behaviour.
- Seat colour swatch, avatar (Steam avatar via `SteamAvatar`, or a lettered square), name, host crown, **ready** tick,
  **ping** (from `NetClock` RTT). A bot's row shows its name (`BOT_NAMES`) and a bot badge.
- Humans take the lowest free seat when they join and give it back to a bot when they leave (babamech's bot ids;
  cast `Session.seats`).
- Host-only per-row menu: Kick (with reason). Clients see a profile popup.

**Match options** (`GameMode.options_schema()`, §6). The panel is generated from the schema, so a new game gets its
own options UI for free. The host's values travel in `lobby.opts` (generalised from babamech's `sys.crew_opts`) and
in `sys.welcome` for joiners. Rally has only two options, to keep the placeholder small: points target (3-21,
default 7) and ball speed (slow / normal / fast).

**Actions:**
- **Ready / Not ready** (clients and host). Ready flags reset when you return from a match.
- **Start** (host): enabled when every human in the lobby is ready (solo: at once). **Force start** is on a long press. Start begins a **3 s
  countdown** (`lobby.countdown {at}`, on the shared clock) that the host can cancel and that cancels itself when the
  roster changes. At zero the host sends `match.launch`.
- **Invite friends** (Steam overlay, `Session.invite_crew`), plus the lobby code: Steam lobby id or, on ENet, the
  IP:port, with a Copy button.
- **Change profile** (name/colour → `sys.profile`, the roster updates everywhere).
- **Settings**, **Leave**.
- **Last results**: after a match, a button reopens the summary board (§2.6) for the match just played.

**Lobby state published to Steam** (cast/babamech `SteamLobby`, extended): `name`, `game` (`LOBBY_GAME_KEY`, so
projects sharing app 480 never see each other), `version` (full build stamp), `protocol`, `seats_free`, `state`
(lobby / loading / match), `mode`, `host_name`. There is no rich presence (§7.2). A friend in a joinable lobby still
shows "Join game" in the Steam friends list, because Steam offers that for lobby members. Choosing it fires the same
join-requested callback as an overlay invite.

### 2.4a Session state machine (`MatchFlow`, host-owned, replicated)
`LOBBY → COUNTDOWN → LOADING → PLAYING → OUTCOME → RESULTS → LOBBY`. This generalises BtF's
`round_machine.gd` (`LOBBY, RUNNING, CLOSING, SCORING`; "a menu is a state machine you can see"). The host changes
state and every machine's screens follow the replicated state, so no screen decides on its own where the group goes
next. The state is published as lobby data (`state`) for the browser. **Joining is allowed in every state**
(§2.7): a joiner lands on whatever screen the state says, mid-match included.

### 2.5 Loading barrier and match (`scenes/match.tscn`, `MatchScene`)
*From babamech `net_mission.gd` and `ui/menu/loading_screen.gd`, and cast M1.*

1. The host sends `match.launch {seed, mode_id, opts, seats, start_t}`. `start_t` is `host_time() + 2.5 s`. The seed
   comes from a launch-only RNG seeded by the clock, or from `--seed N`.
2. Every machine (the host too) shows the **loading screen**: an opaque layer from the first frame, with a progress
   bar, a phase line, crew rows with ready ticks, and a rotating tip. It builds the match with
   `GameMode.build(seed, opts, seats)` and reports `match.ready {sum: GameMode.checksum(), ms}`.
3. The host gathers the reports and broadcasts `match.wait {ready}` for the ticks. When every remaining member has
   matched the host's checksum, it sends `match.go {start_at = +0.5 s}`. The loading screen fades out at `start_at`.
4. If a member's checksum differs, the host kicks that member with "Desync: different arena" and logs it to
   telemetry notes. A member silent for `LOAD_TIMEOUT` (45 s) after `start_t` is kicked with "Didn't load the match
   in time".
5. **The match** shows the `GameMode`'s scene plus the template **HUD shell**. The HUD uses a model/view split: a
   pure `HudModel` function turns state into a dictionary, so it can be tested headless, and the view only draws
   (BtF `hud_model.gd`, babamech `MissionHudModel`). The shell contains: scoreboard strip (seat colour, name,
   score), match clock, net-stats overlay (optional), toasts ("Ava joined: took over from Rook", "Ava left: a bot took over"),
   and the key-hint overlay (F1, flap).
6. **Pause menu** (Esc / Start): Resume, Settings, Invite friends, Leave match (with a confirm). **Online, nothing
   pauses** and the tree keeps running (cast). **Solo**, it pauses the tree, and so does losing window focus (flap).
7. The host decides when the match ends (`GameMode.is_over()`), then sends `match.end {reason, results}` (the host's
   numbers are everyone's, as in babamech's debrief). The game shows the outcome for `OUTCOME_HOLD` (3 s) with a
   slow-mo or celebration (the GameMode's own), then changes to the results screen.

### 2.6 Results / score summary (`ui/results/`, `ResultsBoard`)
*From babamech `ui/hangar/debrief_board.gd` + `debrief_stats.gd` (modelled on bridge-to-friendship's M19
between-rounds board).*

- **Banner:** outcome ("Ava wins!", "Team Blue wins", "Draw"), mode, and match length.
- **Placement list:** 1st…Nth, with seat colours and avatars.
- **Stat grid:** seats across the top, each headed by who held it at the end (bots by name). A seat that changed
  hands lists everyone who held it ("Rook → Ava 2:31"). Stats count per seat, so a drop-in player takes over the
  seat's numbers along with its paddle. One stat per row, from
  `GameMode.stats_schema()`. Each row's **leaders are highlighted**. Ties all lead, and nothing is marked when
  everyone ties (`DebriefStats.leaders`). Sizes are fitted to the window (`DebriefBoard.fit`).
- **Actions:**
  - **Back to lobby**: everyone returns automatically when `RESULTS_HOLD` (default 20 s, a host option) runs out.
    Any player can go back earlier, and their lobby row shows "in lobby".
  - **Rematch** (host only): same options and seats, a new seed, straight to the barrier. Clients see "Host started
    a rematch" and get the barrier.
  - **Leave**: return to the main menu.
- Results are also written to `user://results/<stamp>.json` and to the telemetry folder (§8.5).

### 2.7 Drop-in / drop-out (v1)
*From cast M6 (`Session.join`, `SeatHandover.take`, ownership epochs, `NetEvents.LATE_JOIN`). babamech refuses a
joiner during a mission; the template does not.*

Any player can join at any moment while a seat is held by a bot, and there is **no waiting for the round**.
- **In the lobby or countdown:** the joiner takes a bot's seat in the roster. A running countdown restarts.
- **During loading:** the joiner is told the launch params, builds the match and joins the barrier like everyone else.
  If the barrier has already released, they drop in as below.
- **During the match:**
  1. The host's `sys.welcome` carries `state = PLAYING` plus the launch params (`seed`, `mode_id`, `opts`). The joiner
     shows the loading screen ("Joining match...") and builds the match from the seed.
  2. It reports `match.ready {sum}`. On a checksum mismatch it is refused with "Desync: different arena".
  3. The host picks the seat (lowest bot seat) and sends `match.join {seat, epoch, late_state}`.
     - `late_state` is `GameMode.late_join_state()`: everything a fresh machine needs to show the match as it is
       now. For Rally that is the ball trajectories, scores, serve state and every paddle's last pose.
     - At the same moment the host broadcasts `match.seat {seat, peer, epoch}`.
  4. The bot stops on the host. The joiner takes over the **same paddle where it is**, so the paddle never jumps.
     - From that point the joiner owns and streams the paddle. Its snapshots carry the new **ownership epoch**, so
       packets still in flight from the bot's stream are dropped.
     - Every machine retargets that paddle's puppet to the new owner.
  5. The loading screen fades out. The joiner is playing within about 1 s of the host's answer, with no pause for
     anyone else.
- **During the outcome hold or results:** the joiner takes a seat in the roster and lands on the results screen, with
  the board showing the match that just ended.
- **Leaving or dropping (drop-out):** the reverse. The host sends `match.seat {seat, bot_id, epoch+1}`, and a bot takes
  over the same paddle where it is, with the seat's score kept. Everyone sees a toast.
  `GameMode.on_seat_changed(seat, who)` is the hook a game uses for anything else.
- **Full:** with 4 humans seated, a 5th is refused with "Lobby is full". The lobby's `seats_free` in Steam is 0, so
  the browser and Quick join skip it.
- **Host leaves:** the session ends for everyone (`session_ended(reason)`), and they return to the main menu (no host
  migration).
- **Refusals with a reason** (babamech `sys.refuse`): "Lobby is full", "Different build", "Different protocol",
  "Desync: different arena", "Kicked by host: <reason>".

**Rule for every game (enforced by `test_game_mode_contract` and `test_net_drop_in`):** every replicated thing must
say how a late joiner gets it (cast's `LATE_JOIN` table): it is in `late_join_state()`, it can be derived from the
seed and the shared clock, or it is cosmetic. A game that can't supply this is not template-compatible.

---

## 3. The placeholder game: Rally

**Rally is placeholder content.** It is the smallest game that exercises every network pattern in §5 (owned actors,
a scheduled effect, defender-decides contacts, host arbitration, drop-in). Nothing outside `scripts/game/rally/`
depends on it. Replacing it is a supported, tested operation (§6, "Replaceability"), so keep it small: features
belong in the template, not in Rally.

### 3.1 Rules
- **Arena:** a square. Each of the 4 seats defends one side (its **goal**) with a **paddle** that slides along that
  side. Corners have round posts, so the ball never gets stuck.
- **Ball:** one. It serves from the centre after a 2 s countdown, in a direction rolled from the match RNG. It speeds
  up 5 % per paddle hit up to a cap. The angle it leaves at depends on where it hit the paddle.
- **Scoring:** a ball through your goal gives a point to the last player who touched it (none if nobody touched it
  since the serve), then the ball serves again. First to the points target wins.
- **Bot:** one behaviour with no difficulty setting. It moves toward the ball's predicted crossing point, with a fixed
  reaction delay and a small aim error. It runs on the host as a host-owned paddle.
- **Stats** (results grid): points, goals conceded, hits, longest rally.

### 3.2 Controls
Keyboard A/D or arrows, mouse X (optional), gamepad left stick / d-pad. Each paddle's "left" and "right" are mapped to
the player's own screen: every client rotates the camera so that **its own goal is at the bottom**.

### 3.3 Look and sound
Flat-colour, generated meshes. There are no imported assets, so the template carries none (babamech's `LowPolyPalette`
approach). Seat colours come from one palette constant with a CVD-safe alternative. SFX: paddle hit, wall hit, goal,
countdown beeps, all generated or CC0 (`assets/LICENSES.md`).

### 3.4 How Rally maps onto the network model
This is the template's worked example of cast's "four shapes" (§5.3):

| Thing | Shape | How it travels |
|---|---|---|
| A human's paddle | **Owned actor** (that player's machine) | 30 Hz unreliable snapshots `{pos, vel}` on `T_SNAP`, interpolated ~100 ms behind on the shared clock |
| A bot's paddle | Owned actor (host) | Same stream, sent from the host |
| Ball flight between contacts | **Scheduled effect** | State `(p0, v0, t0, epoch)`. Every machine computes the position analytically from the shared clock, wall and post bounces included (a pure function, so nothing streams) |
| Ball ↔ paddle contact | **The defender decides** (the "victim decides" rule) | Each machine tests the ball only against its **own** paddle (the host tests the bots). On a hit, the machine applies it locally at once and sends `ball.hit {ball, epoch, t, p, v}`. The host accepts the first claim with the current epoch, bumps the epoch and broadcasts `ball.traj {ball, epoch, t, p, v, toucher}`. Everyone rebases, and a small visual offset decays over 120 ms to hide the pop |
| Goal | **Host-arbitrated** | The ball's crossing time `tc` is computable. The host waits `GOAL_GRACE` (`min(0.25 + rtt_defender/2, 0.4)` s) for a hit claim with `t ≤ tc`. With none, it sends `match.goal {seat, toucher, t}` |
| Scores, serve, match end | Host-owned state | Reliable events `match.state`, `match.goal`, `match.serve`, `match.end` |
| Seat ownership (human ↔ bot) | **Host-arbitrated** | `match.seat {seat, owner, epoch}`; paddle snapshots carry the epoch, and stale ones are dropped |
| Late joiner's view | Late-join snapshot | `late_join_state()`: ball `(p0, v0, t0, epoch)`, scores, serve state, paddle poses |
| Hit sparks, shake, trails | **Cosmetic** | Local only, from their own `fx_rng` |

Tests for this mapping: §9.1, `test_net_ball`, `test_net_goal` and `test_net_drop_in`.

---

## 4. Repository layout

```
Godot-multiplayer-template/
├─ AGENTS.md                # rules for agents (enforced by tests), layout, tests; CLAUDE.md = "@AGENTS.md"
├─ CLAUDE.md
├─ README.md                # run / build / release in 20 lines
├─ CHANGELOG.md             # Keep a Changelog; release notes are cut from it            NEW
├─ VERSION                  # semver, e.g. 0.1.0, the only hand-edited version            NEW
├─ godot.manifest           # engine + export templates + GodotSteam pins (inkwood's format, extended)
├─ project.godot  export_presets.cfg  default_bus_layout.tres  steam_appid.txt (480, always)
├─ build.ps1  run.ps1  lab.ps1  test_runner.ps1  release.ps1  mutation_check.ps1  godot_env.ps1  test_lib.ps1
├─ addons/godotsteam/       # .gdextension committed; binaries fetched by godot_env (§8.2), gitignored
├─ assets/                  # LICENSES.md, generated audio
├─ scenes/                  # boot, menu, match, lab: thin (root node + script)
├─ scripts/
│  ├─ app/                  # Boot, GameSettings, GraphicsQuality, UiScale, BuildVersion, InputSetup,
│  │                        # FlowLog, HitchLog, PerfProbe, CrewAuto, Lab, LabRegistry, Screens (router)
│  ├─ net/                  # ALL network + Steam code (§5.7; docs/networking.md §6)
│  │  ├─ core/              # verbatim from babamech: NetWire, NetClock, NetLink, NetSteamLink, NetTelemetry,
│  │  │                     # SteamIdentity, SteamAvatar, SteamLobby (game-free, lint-enforced)
│  │  └─ session/           # new: Session (autoload), NetSeats, NetMatch, NetJoin, NetStream, NetPuppetBuffer, Net
│  ├─ flow/                 # GameMode contract, ModeRegistry, MatchFlow (host match lifecycle), Results
│  ├─ ui/                   # theme/, menu/, settings/, lobby/, loading/, hud/, pause/, results/, widgets/
│  ├─ audio/                # AudioDirector (Audio autoload), SoundBank
│  ├─ game/rally/           # THE PLACEHOLDER: arena, paddle, ball, bot, rules, stats, mode.gd (implements GameMode)
│  └─ test_support/         # TestCase, NetTest, LayoutCheck, ShotCheck, FakeSteam: never exported
├─ tests/                   # test_*.gd, probe_*.gd, regressions/mutations.json
├─ tools/
│  ├─ new_project.ps1       # stamp a new game from the template (§10)                     NEW
│  └─ release/              # pack_logs.ps1 + Pack_logs.bat, shipped next to the exe (cast)
└─ docs/
   ├─ SPEC.md (this)  ARCHITECTURE.md  networking.md  net-provenance.md  testing.md  release.md
   ├─ steam-playtest-checklist.md      # the two-PC manual sign-off (cast)
   ├─ game-mode-contract.md            # how to replace Rally
   └─ decisions.md                     # append-only, user-approved (babamech)
```

**Autoloads** (kept few, as in babamech): `Session` (`scripts/net/net_session.gd`) and `Audio`. Everything else is
static or owned by a scene. `GameSettings` is static, not an autoload (babamech).

**Folder rules** (babamech `refactor-plan.md`):
- Folders follow features.
- `game/` never imports from `ui/lobby` or `net/` internals. It talks to `Net` / `Session` facades and the `GameMode`
  contract.
- Runtime code never depends on `test_support/`.
- UI is built in code with `set_anchors_and_offsets_preset()` (babamech's empty-screen bug).

---

## 5. Networking

**Optimized for smooth play at high lag** (design link 90 ms RTT ±15 ms, 1.5 % loss; playable at 160 ms ±30 ms,
4 % loss). Your own character never waits and is never corrected, and what you dodged on your screen did not hit you.
The trade-offs: brief near-miss disagreements, no cheat resistance, no host migration. **`docs/networking.md` is the
full contract**: targets, trade-offs, how each kind of lag is hidden, the infrastructure numbers, the rules and the
content checklist.

### 5.1 Model: owner authority (cast option A, decided)
- Each player's machine owns that player's actor(s), streams them, and is never corrected.
- The host owns everything else: bots, AI, pickups, match state, scores.
- Cross-owner effects are **messages**. The **victim decides** about its own actor. The **attacker's machine
  decides** about host-owned targets and sends the hit to the host. Support or targeted effects carry a target **id**,
  not a position.
- One-shot decisions travel as **reliable events**. Continuous motion travels as **unreliable sequenced packets**
  (newest wins).
- Layouts are procedural from the host's seed, built by every machine and checksum-verified at the barrier.
- Friends only, so there is no anti-cheat. That is what makes this model possible.

`docs/networking.md` is ported from cast's `docs/design/networking.md`. It keeps the bridge-to-friendship post-mortem,
the options table and the new-content checklist, rewritten for the template.

### 5.2 Where the code comes from (decided: extract, don't fork)
Full reasoning, file-by-file provenance and the proof steps are in **`docs/networking.md` §6**. In short:
- **`scripts/net/core/`** is copied verbatim from babamech `0d27844`: the game-agnostic transport layer (wire, clock,
  link simulator, Steam link, telemetry, Steam identity, avatar and lobby) plus the multi-process test harness. It
  holds the newest versions of cast's files, with the fixes four-player co-op found.
- **`scripts/net/session/`** is new and small, written against §5.4 with babamech's `net_session.gd` /
  `net_mission.gd` and cast's `net_join.gd` / `seat_handover.gd` / `net.gd` open as behaviour references, and with
  every game-specific branch left out. Files: `net_session`, `net_seats`, `net_match`, `net_join`, `net_stream`
  (a generic field-list owned-actor stream) and `net`.
- `docs/net-provenance.md` records every file's source commit, so later fixes can flow both ways.

Steam init is best-effort (BtF `SteamManager`). It accepts either return shape of `steamInit()` (bool or Dictionary,
which varies by GodotSteam version) and pumps `run_callbacks()` only when Steam is available. `<GAME>_STEAM=off`
skips it, and the test gate sets that. `local_id()` returns 0 with no session, because `OfflineMultiplayerPeer` also
reports id 1 (BtF).

Bandwidth rules from BtF's `netcode_assessment.md`:
- Every unreliable packet stays **under one MTU (~1200 B)**. Fragmentation roughly triples loss.
- Remote bodies are interpolated and never extrapolated.
- Any input queue is bounded.
- RTT is measured and shown.

Timeouts (babamech constants): `OPEN_TIMEOUT 12`, `CONNECT_TIMEOUT 10`, `HELLO_TIMEOUT 10`, `HOST_SILENCE 6`,
`CLIENT_SILENCE 10`, `REFUSE_GRACE 1`, `KICK_WAIT 30`, `BYE_LINGER 1.5`. On quit, the leaver lingers for `BYE_LINGER`
so its `sys.bye` arrives (babamech `_linger_block`).

### 5.3 Four shapes of content (cast)
Every new gameplay thing is exactly one of these. If it fits none, design its networking before writing it.
1. **Scheduled effect.** One broadcast `{params, start_t}`, then every machine computes it from the shared clock.
   Nothing streams.
2. **Owned actor.** The owner streams it, others interpolate it as a puppet, and other machines change it only
   through **verbs** applied by its owner.
3. **Host-arbitrated object.** Clients send requests (`Net.request`), the host decides once and tells everyone.
4. **Cosmetic.** Local only, with its own RNG.

Plus cast's and babamech's lessons:
- **Telegraphs ≥ 0.3 s**, so a dodge works on every machine.
- **Crew-size scaling comes from the host.** One replicated `crew_scale()`, never counted locally.

### 5.4 Protocol (messages the template owns)
```
sys.ask        host→joiner  {protocol, build}
sys.hello      joiner→host  {protocol, build, name, color, steam_id, profile:{…GameMode extras}}
sys.welcome    host→joiner  {seat, peer, entries, host_unix, link, opts, state, last_results?}
sys.refuse     host→joiner  {reason}
sys.roster     host→all     {entries}                         after every join / leave / profile / ready change
sys.profile    joiner→host  {name, color, profile}
sys.link       host→all     {preset}
sys.bye        any          {reason}
lobby.opts     host→all     {opts}                            GameMode.options_schema values
lobby.ready    client→host  {ready}
lobby.countdown host→all    {at | cancel}
match.launch   host→all     {seed, mode_id, opts, seats, start_t}
match.loading  client→host  {}
match.ready    client→host  {sum, ms}
match.wait     host→all     {ready:[peer]}
match.go       host→all     {start_at}
match.state    host→all     {…GameMode public state}          scores, phase
match.join     host→joiner  {seat, epoch, late_state}         drop-in: the late-join snapshot (§2.7)
match.seat     host→all     {seat, owner, epoch}              a seat changed hands (human ↔ bot)
match.end      host→all     {reason, results}
match.back     client→host  {}                                this player is back in the lobby
match.rematch  host→all     {seed, start_t}
<game>.*       GameMode events (rally: ball.hit, ball.traj, match.goal, match.serve)
```
`PROTOCOL` is bumped whenever any message changes. Lobbies filter on `protocol` and the full build stamp.

### 5.5 Authority declarations (cast/babamech `net.gd`)
Every gameplay class defines `net_fields()` and classifies **every** script var as `Net.SPAWN` (set at spawn, the
same everywhere), `Net.OWNER` (the owner writes it and it streams), `Net.PRIVATE` (only the owner's machine has it) or
`Net.LOCAL` (per machine, never synced). A new `OWNER` var needs a carrier in its codec's field list. A new replicated
class states how a late joiner gets its state (keyframe, event replay or seat handover).

In debug builds, a guard raises a script error when anything other than the net layer writes a puppet's
owner-authoritative fields (cast `Net.guard_write`).

### 5.6 Randomness
Gameplay rolls use a generator seeded from the match seed (`Match.rng`). Looks use `fx_rng`. Global `randf()` /
`randi()` are banned. `Match.rng` is banned in `ui/`, `fx/`, `audio/`.

### 5.7 Hard rules (enforced by `tests/test_net_contract.gd`, from cast/babamech)
1. No network or Steam code outside `scripts/net/`: no `Engine.get_singleton("Steam")`, `SteamMultiplayerPeer`,
   `ENetMultiplayerPeer`, `@rpc`, `send_bytes` or `multiplayer_peer`. Ask `Net` / `Session`.
2. Never `unreliable_ordered`, because GodotSteam sends it **reliably** (bridge-to-friendship's #1 lesson). Never
   `MultiplayerSynchronizer` / `MultiplayerSpawner`, not even inside `scripts/net/`.
3. Every gameplay class has a complete `net_fields()`.
4. No global RNG in gameplay.
5. Other entities change only through verbs. A custom loop over actors that calls a verb must ask
   `Net.resolves(actor)`.
6. Widening an allowlist requires a written reason and counts as a design decision for the user to approve.

### 5.8 Dev and test transports
- ENet on localhost is the dev transport and the transport for every automated net test. A fake Steam object
  (`test_support/fake_steam.gd`) exercises lobby, invite, avatar and fake-lag code with no Steam client.
- `run.ps1 -Crew N -Link coast` opens N windows (a host and N-1 joiners) on one PC, each with its own settings file
  and name.
- Real Steam is verified manually with `docs/steam-playtest-checklist.md` (two PCs, two accounts; cast's ~75-minute
  script cut down to ~30 for the template).

---

## 6. The `GameMode` contract (the seam)

`scripts/flow/game_mode.gd`, an abstract `RefCounted`, registered in `ModeRegistry.MODES`. `MatchFlow` and the UI only
ever call this interface.

```gdscript
class_name GameMode extends RefCounted
# Identity & lobby
func id() -> String                                  # "rally"
func display_name() -> String
func options_schema() -> Array[Dictionary]           # [{key, label, type: bool|int|enum|float, default, min, max, choices}]
func profile_schema() -> Array[Dictionary]           # extra per-player lobby fields (e.g. a loadout); [] for none
# Match lifecycle (every machine)
func build(seed: int, opts: Dictionary, seats: Array) -> Node   # returns the match root; deterministic from inputs
func checksum() -> String                            # compared at the barrier
func start(at: float) -> void                        # released at match.go on the shared clock
func on_seat_changed(seat: int, owner: int, epoch: int) -> void  # drop-in / drop-out: hand the seat's actor over in place
func late_join_state() -> Dictionary                 # host: everything a joiner needs to show the match as it is now
func apply_late_join(state: Dictionary) -> void      # joiner: the inverse; checked by test_game_mode_contract
func on_event(from: int, kind: String, data: Dictionary, stamp: float) -> void
# Host only
func host_tick(dt: float) -> void
func make_bot(seat: int) -> Node                     # every seat is always played: a game must supply one bot
func is_over() -> bool
func results() -> Dictionary                         # {outcome, winner_seats, placements, stats: {stat_id: {seat: value}}, length_s}
func public_state() -> Dictionary                    # what match.state carries (for the HUD)
# Presentation
func stats_schema() -> Array[Dictionary]             # [{id, label, better: "high"|"low", format}]
func hud_scoreline(state: Dictionary) -> Array       # per seat {label, value} for the HUD strip
func lab_subjects() -> Array                         # scenes to register in the lab
```

Seat count is the template's (`MAX_SEATS` = 4, every seat always filled by a human or the game's bot), not the
game's.

### 6.1 Replaceability (a tested property, not a promise)
- **The template's own tests never use Rally.** Lobby, barrier, drop-in, results and flow-loop tests run against
  `test_support/stub_mode.gd`: a `GameMode` with one moving dot per seat, a fixed-time match and one stat. A broken or
  deleted Rally cannot break the template's tests, and the stub shows the contract at its smallest.
- **`test_game_mode_contract`** runs against every registered mode (Rally, the stub, your game). It checks:
  - `build` and `checksum` are deterministic for a seed;
  - the schemas are valid;
  - `results()` matches `stats_schema()`;
  - a `late_join_state()` → `apply_late_join()` round trip gives the same `checksum()` and `public_state()`.
- **`tools/new_project.ps1 -Name Foo` removes Rally by default** (`-KeepPlaceholder` keeps it). It writes
  `scripts/game/foo/mode.gd` from a commented skeleton (every contract method, with a no-op or minimal body) and
  registers it, and the project still passes every test.
- **`test_replace_placeholder`**: in a scratch copy, delete `scripts/game/rally/` and unregister it, then run the
  template tests. They must all pass. `grep` for `rally` outside `scripts/game/rally/` and `docs/` must find nothing.
- `docs/game-mode-contract.md` walks through writing a mode, using the stub and Rally as the two examples.

---

## 7. Steam integration

### 7.1 Library
GodotSteam **GDExtension** (4.17.x today; the exact version is pinned in `godot.manifest`). It is reached only by
string name from `scripts/net/`, so the project parses and runs (solo / ENet) when the binaries are missing, Steam is
not running, or the run is headless. Binaries are fetched by `godot_env.ps1` from the pinned release (§8.2), never
committed and never copied from a sibling repo. `godotsteam.gdextension` lists Windows **and Linux** libraries
(**NEW**: every current repo is Windows-only).

### 7.2 App id: always 480 (decided 2026-12-05)
None of these games will be published on Steam. Every game made from the template runs on **app 480 (Spacewar)**
permanently. Steam is used only for the friends list, lobbies, invites, avatars and the relay (SDR) transport.
- `steam_appid.txt` = `480`, committed and shipped beside the executable in every build (zip / tar.gz).
- `LOBBY_GAME_KEY` (`"<game>_<random6>"`, set fresh by `new_project.ps1`) keeps the many other 480 projects out of
  the lobby list, and `version` keeps builds apart. Both are filtered on in every lobby search.
- **Out of scope** because they need the game's own app configured in Steamworks:
  - rich presence (status text needs an uploaded localization file);
  - stats, achievements, leaderboards;
  - Workshop and Steam Cloud;
  - Steam Input configurations;
  - store, depots and branches.
- On 480 everyone shows as playing "Spacewar" in their friends list. That is expected and harmless.

### 7.3 Features
| Feature | v1 | Source |
|---|---|---|
| Init, persona name, Steam id | ✓ | cast/babamech `SteamIdentity` |
| Lobby create (friends / public / invite-only) / join / leave / list with filters | ✓ | `SteamLobby` + **NEW** type and browse |
| Overlay invites both ways, `+connect_lobby` cold start | ✓ | `SteamLobby.invite_accepted`, `connect_lobby_arg` |
| `SteamMultiplayerPeer` transport (P2P via SDR) | ✓ | `NetSession.host_steam` |
| Avatars in roster and results | ✓ | `SteamAvatar` |
| Fake-lag on Steam for the link sim | ✓ | `NetSteamLink` |
| "Join game" from the friends list (lobby membership, no rich presence) | ✓ | same callback as invites |
| Overlay activation pauses solo play | ✓ | **NEW** (flap pauses on focus loss) |
| Rich presence, stats / achievements, leaderboards, Workshop, Cloud, Steam Input | ✗ (need an own app id, §7.2) | n/a |

---

## 8. Build, versioning and release

### 8.1 Scripts
PowerShell 7 (`pwsh`) is the one scripting language. It runs on Windows and Linux from the same files. The
scripts stay compatible with Windows PowerShell 5.1 where cheap (BOM handling as in babamech `BuildVersion`). inkwood
and bridge-to-friendship keep `.sh` twins of every script; the template deliberately does not.

| Script | Does |
|---|---|
| `godot_env.ps1` | Reads `godot.manifest`, installs that exact Godot (console exe on Windows, binary on Linux) plus export templates and GodotSteam under `build/deps/`, verifies SHA-256, and **refuses an engine reporting another version** (inkwood). It points `APPDATA` / `XDG_DATA_HOME` /
`XDG_CONFIG_HOME` into `build/deps`, so nothing machine-wide is read or written, and a Godot on PATH is never used. It
unpacks only the export templates for the needed targets. Hash checking is **NEW**: BtF and inkwood check only
`--version`. `$env:<GAME>_GODOT` overrides it for worktrees and trials. `Update-Import` reimports only when sources are newer than the stamp, then checks `.godot/imported/*.md5`
`source_md5` (flap + BtF `import_check`). Headless runs never reimport on their own, so a new `class_name` is
otherwise unknown. Optional machine hooks: if `~/.claude/gpu-lock/gpu_lock.ps1` exists, anything that draws takes the GPU lock (babamech), otherwise those calls do nothing. |
| `run.ps1` | Game; `-Crew N -Link L` multi-window; `-Scene`, `-Seed`, `-Screen`, `-Shot`. |
| `lab.ps1` | The lab (§9.4). |
| `test_runner.ps1` | §9.1. |
| `editor.ps1` | Opens the pinned editor (BtF/inkwood). Opening the project in a newer editor silently rewrites it. |
| `build.ps1` | Import → `test_runner -TestAll` (abort on failure unless `-Force`; `-SkipTests` marks the build UNVERIFIED) → stamp → export each preset in `-Platforms windows,linux` → copy `steam_appid.txt`, GodotSteam libs, `pack_logs` → archive: Windows as a `.zip`, **verified entry by entry against the source folder** (`Compress-Archive` silently skips
locked files; BtF retries 3 times); Linux as a `.tar.gz` that keeps the binary's 0755 mode (inkwood `tar_pack.ps1`
writes ustar by hand). Godot exits 0 on "completed with warnings", so success means the artifacts exist and the
`savepack:` log shows non-resource files listed in `include_filter`. `--check-only` is never a gate (false parse errors
on autoload names). Refuses to overwrite an exe that is running from `build/` (babamech). |
| `release.ps1` | §8.4: bump, changelog, tag, GitHub Release. |
| `mutation_check.ps1` | flap's regression-mutation gate (§9.1). |

### 8.2 `godot.manifest` (one pin file)
```
# key = value; '#' comments (inkwood format: parseable by pwsh and bash in a few lines)
godot      = 4.7-stable                 # godot-builds release tag
godotsteam = 4.17.1                     # GodotSteam GDExtension release (example; pin what's tested)
godot.sha256.windows = …                # filled by `godot_env.ps1 -Pin`
godot.sha256.linux   = …
templates.sha256     = …
godotsteam.sha256    = …
```
Upgrading means editing this file and running `godot_env.ps1 -Pin` once to record the hashes. A download whose
SHA-256 doesn't match is deleted and the script stops (**NEW**).

### 8.3 Versioning (**NEW**: the repos today stamp only a timestamp)
- `VERSION` holds the **semver** (`0.1.0`) and is the only number edited by hand. It is bumped by
  `release.ps1 -Bump patch|minor|major`, which also moves `CHANGELOG.md`'s `Unreleased` section under the new version
  and creates the tag `v0.1.0`.
- **Build stamp**, written by `build.ps1` into `version.txt` (gitignored, packed into the `.pck` via
  `include_filter`):
  `0.1.0+20261205.153012.g1a2b3c4` (semver build metadata: UTC time and git short hash, plus `.dirty` when the tree
  has uncommitted changes).
- `BuildVersion.text()` is read by the menu label, pause menu, results footer, telemetry, pack_logs and the lobby match
  key. Editor and source runs say `dev (…)` (babamech). The pure `resolve()` is unit-tested (missing, blank, BOM).
- Exports also set `application/file_version` and `product_version` on Windows from `VERSION`, if the pinned Godot
  can edit PE resources without rcedit. BtF sets `application/modify_resources=false` because rcedit was not
  available; verify this in M0.
- `Net.PROTOCOL` is separate from the version and is bumped whenever the wire changes.
- **Lobby pairing:** an exact build-stamp match plus protocol, as today. Every player in a session runs the same
  release archive.

### 8.4 Release (**NEW**): local script, GitHub Releases
There is no CI and no Steam upload. `release.ps1` runs on the dev machine and does everything:

1. `release.ps1 -Bump patch|minor|major` refuses a dirty tree and anything not on `master`, then:
   - bumps `VERSION`;
   - moves `CHANGELOG.md`'s `## [Unreleased]` entries under `## [0.2.0] - 2026-12-05` and opens a fresh empty
     `Unreleased` section (Keep a Changelog format; the script refuses an empty `Unreleased`);
   - commits "Release v0.2.0" and creates the annotated tag `v0.2.0`.
2. It runs `build.ps1 -Platforms windows,linux` on that commit: the full test gate, then the exports. The stamp has no
   `.dirty`, so a release can't be cut from uncommitted work.
3. It pushes the commit and tag, then runs `gh release create v0.2.0` with:
   - the Windows `.zip` and Linux `.tar.gz`;
   - a `SHA256SUMS.txt` for the two archives;
   - that version's CHANGELOG section as the release notes (`--notes-file`).
4. `-DryRun` does steps 1-2 in a scratch worktree and prints the notes without pushing. `-Prerelease` marks the GitHub
   release as a pre-release (playtest builds).

Playtesters download the archive from the GitHub release page. Every player in a session needs the same release,
because lobbies pair on the exact build stamp.

`docs/release.md` covers the one-time setup (`gh auth login`) and how to write CHANGELOG entries. Every PR or merge
adds a line under `Unreleased` (Added / Changed / Fixed / Removed); `AGENTS.md` makes this a rule.

### 8.5 Platforms
- **Windows x86_64** and **Linux x86_64** export presets, both built by `build.ps1` from a Windows dev machine. The
  Linux templates come from the same pinned template archive.
- GodotSteam's `.gdextension` lists the Linux `.so` and `libsteam_api.so` beside the Windows DLLs, and both are fetched
  by `godot_env.ps1`.
- Linux is checked by running the exported build on a Linux box or VM (WSL2 with WSLg works for a smoke run) through
  the "Linux" section of `docs/steam-playtest-checklist.md`: launch, Steam init, host/join against a Windows peer.
  Headless tests can also run on Linux with `pwsh` (`test_runner.ps1 -TestAll`).
- There is no Steam Deck–specific work: no Deck layout target, no Steam Input, no Deck verification.

### 8.6 Shipped tooling and logs
- `pack_logs.ps1` + `Pack_logs.bat` sit beside the Windows exe (cast `tools/release/`). On Linux the in-game button
  below is the way (it is implemented in GDScript, so it works on both). They zip `user://logs`, telemetry,
  results, `settings.cfg` and `version.txt` into `<Game>_logs_v<version>_<time>.zip` for a playtest report. The
  in-game Settings > About has the same button (**NEW**).
- Godot file logging on, with a rotation count. Imports and tests use their own `--log-file`, so they never rotate
  the player's log (babamech W1.4).

---

## 9. Quality: tests, diagnostics, lab

### 9.1 Test harness (cast/babamech/flap, ported)
- **`TestCase`**: override `setup()`, assert with `check` / `eq` / `near`, `await frames(n)`, then `finish()`.
  `timeout_sec` runs on game time. A test passes only with exit 0, the `>>> [TEST PASSED] <name> <<<` marker, and **no
  `SCRIPT ERROR`, `Parse Error`, or engine `ERROR:` / `WARNING:` line** (flap's stricter rule).
- **`NetTest`**: `const PEERS := N` runs N headless processes over ENet, once per entry in `const LINKS`
  (default off and coast). **The host is the judge.** Clients `report(key, value)` and the host asserts. Real time
  (`--max-fps 60`). Every run gets a free random port, and a failed bind is retried (`Get-FreePort`).
- **Markers in the source:** `const VISUAL := true` (real pixels, only under `-Visual`), `const SERIAL := true`
  (wall-clock budgets, run last and alone), `const SHARDS := N` (flap: split a long test into N processes),
  `const TEST_TIMEOUT := N`.
- **The gate:** `test_smoke` runs first and stops the run on failure (inkwood `gate.ps1`). Parallelism is capped at
  `max(2, min(12, cores-8))` (BtF). A machine-wide mutex allows one gate per machine. Tests are seeded
  (`seed(20260808)` before each test) and fail loudly when a script loads as null instead of hanging (BtF).
- **`mutation_check.ps1`** (flap): `tests/regressions/mutations.json` reintroduces each fixed bug in a scratch
  worktree. A named test must fail (KILLED). SURVIVED means a test gap, STALE means the entry needs updating. **Every
  bug fix adds an entry.**
- **Required tests at v1:**

| Test | Covers |
|---|---|
| `test_net_contract` | §5.7 lint over every script |
| `test_build_version` | `BuildVersion.resolve` edge cases |
| `test_settings` | load / sanitize / save round-trip, unknown keys dropped, bad types → defaults, bindings round-trip |
| `test_layout` | main, settings (each tab), lobby (solo + 3 bots, 4 humans), loading, HUD, results (4 seats, incl. a seat that changed hands), pause: `fills_screen`, `on_screen`, `buttons_on_screen` at **16:9, 16:10, 4:3, 21:9** |
| `test_focus` | **NEW**: every screen has a default focus, and every button is reachable by `ui_up/down/left/right` |
| `test_net_handshake` (2-3) | ask/hello/welcome, roster, refusals (full, build, protocol), kick, bye |
| `test_net_lobby` (3) | opts replicate, ready, countdown + cancel on roster change, every empty seat a bot, a joiner takes the lowest bot seat |
| `test_net_barrier` (3) | launch → ready → go; a desync kick; a slow-load kick |
| `test_net_ball` (2, off/coast/rough) | ball trajectories identical (≤ 1 cm at the same host time); hit claims; epoch rejects stale claims |
| `test_net_goal` (2) | goal grace: a late valid save wins and a missed save scores, under coast |
| `test_net_drop_in` (3, off/coast) | a client joins mid-match: same checksum, takes a bot's seat with the paddle where it was, stale bot snapshots dropped by epoch, scores intact; it drops again and the bot takes back over; joins during countdown, loading and results land on the right screen |
| `test_net_leaver` (3) | mid-match drop: a bot takes the seat, stats keep counting, the match ends normally |
| `test_replace_placeholder` | §6.1: the template's tests pass with Rally deleted; no `rally` references outside its folder |
| `test_net_host_left` (3) | clients return to the menu with `HOST_ENDED` / `HOST_SILENT` |
| `test_flow_loop` (2-4) | **the whole loop, hands-off** (babamech `CrewAuto` flags): lobby → launch → match with bots → results → back to lobby → rematch → quit, and every process exits clean |
| `test_steam_fake` | lobby create/list/join/invite/ghost-lobby paths against `FakeSteam` |
| `test_game_mode_contract` | every registered mode: deterministic `build` + `checksum` for the same seed, schemas valid, results match `stats_schema` |
| `test_rally_rules` | points to last toucher, none after an untouched serve, win at target, serve RNG from seed |
| `test_lab` | sweeps every param of every lab subject (babamech) |
| `test_visual` (VISUAL) | menu, lobby, match and results are not blank and differ from each other (`ShotCheck`) |
| `test_perf` (SERIAL) | a 4-bot match within frame budget headless |

### 9.2 Diagnostics
- **FlowLog** (one-line `[Flow]` milestones: menu → lobby → launch → go → end → results → lobby), **HitchLog**
  (`--hitch-ms`) and **PerfProbe** (babamech).
- **Telemetry** (`NetTelemetry`): one CSV row per second per machine with RTT, clock offset, loss, packets/bytes in
  and out per type, and puppet buffer depth. Clients' rows are filed on the host under
  `user://net/<session stamp>/`. `.notes.txt` records desyncs and kicks.
- **Net stats overlay** (setting): ping, loss and the interpolation delay for each peer.
- **DebugSettings registry** (BtF/inkwood `debug_settings.gd`). A `const OPTIONS` dictionary holds every dev knob:
  section, kind (choice/bool/float/int), label, default, min/max/step, help. Adding one entry adds the knob to the
  console. Every knob has an env override `<GAME>_<KEY>` (a name or an index); invalid values are reported, not
  ignored. `test_debug_settings` checks defaults against the constants they shadow. The link-sim presets and
  `steam=off` live here.
- Hotkeys: **F1** key hints (flap), **F2** debug console built from DebugSettings (BtF's F1), **F3** dev overlay
  (FPS, frame time, net stats; flap's instruments generalised), **F4** writes a "mark" row in telemetry (BtF), so a
  playtester can flag a bad moment.
- Logging: prefixed lines (`[Net]`, `[Steam]`, `[Flow]`, `[Match]`), and an entity's `debug_label()` in every line
  about it (project_deep_space).

### 9.3 Command-line flags (after `--`)
`--run-test`, `--scene`, `--settings-file`, `--quality`, `--seed`, `--menu-screen main|settings|lobby|results`,
`--menu-shot <png>`, `--crew-shot <png>`, `--net-host`, `--net-join <ip[:port]>`, `--net-port`, `--net-link`,
`--net-name`, `--auto-launch N`, `--auto-relaunch`, `--auto-quit` (CrewAuto), `--hitch-ms`, `--no-renderer-relaunch`,
`--subject` (lab). They are documented in `Boot`'s header and listed by `--help`.

### 9.4 The lab (flap → babamech)
`scenes/lab.tscn` plus `LabRegistry.SUBJECTS`. A subject implements `lab_params` / `set_lab_param`, `lab_options` /
`set_lab_option`, `lab_focus`, `lab_radius` and `time_scale`. Rally registers the arena (size), a paddle
(speed, size) and the bot (watch four bots rally). `test_lab` sweeps every subject automatically.

---

## 10. Template mechanics

- **GitHub template repository**, so "Use this template" creates a new repo.
- **`tools/new_project.ps1 -Name "Foo" [-KeepPlaceholder]`** rewrites the game name everywhere it is
  written (`project.godot` `config/name`, export preset product name and exe name, the `<GAME>_GODOT` env var prefix,
  the user-data folder name, `LOBBY_GAME_KEY` with a fresh random suffix,
  README title). It removes Rally and writes a skeleton mode unless `-KeepPlaceholder` (§6.1). It resets `VERSION` to `0.1.0` and `CHANGELOG.md`, and runs the tests. A test (`test_template_names`)
  fails if the template's name survives anywhere outside `docs/`.
- **AGENTS.md** contents: a one-paragraph summary, the networking rules (§5.7, each naming its enforcing test), the
  folder rules, the test commands and gates ("run `-TestAll` after any change; before merge, `-TestAll` then
  `mutation_check`"), UI rules (build in code, anchors+offsets, add layout/focus checks for every new screen), the
  lab rule, and "append decisions through the user to `docs/decisions.md`". CLAUDE.md is the one line `@AGENTS.md`
  (babamech). An optional `docs/coordination/` note file helps when several agents share a checkout (babamech).
- Working rules carried over from the repos' agent docs:
  - Never kill Godot by image name; kill only by PID, and only your own.
  - Don't run `build.ps1` while someone may be playtesting the last build.
  - Put scratch files in `tmp/` (with `.gdignore`).
  - Never assert a Steam display name in a test.
  - Wait on a condition, never on N frames or a sleep.
  - Treat a diagnosis from reading code as a hypothesis and measure the scenario (BtF's lesson #6).
  - A/B a new test against the broken build (mutation check).
  - Take randomness out instead of widening tolerances.
  - Label proposals "proposed".

---

## 11. Milestones and acceptance

| # | Milestone | Done when |
|---|---|---|
| **M0** | Skeleton and pins | `godot_env.ps1` fetches the pinned engine, templates and GodotSteam on Windows and Linux; `test_runner -TestAll` runs (smoke, contract, build version); `build.ps1` exports a stamped Windows `.zip` and Linux `.tar.gz`; a tampered download fails the hash check |
| **M1** | Menus and settings | Boot, main menu, settings (all tabs, rebind, live apply, persisted), pause shell; layout and focus tests at 4 aspect ratios; visual test shots |
| **M2** | Session and lobby | ENet and Steam transports, handshake, roster, refusals, kick, bots, ready, countdown, opts, invites, browse; `run.ps1 -Crew 4` works on one PC; net tests pass under off/coast |
| **M3** | Barrier and placeholder game, local | `GameMode` contract plus Rally and the stub mode playable solo against bots; loading screen; checksum barrier; `test_game_mode_contract`, rules tests |
| **M4** | Rally online + drop-in | Paddle streams, ball scheduled effect, defender-decides hits, host goal arbitration, leaver → bot, drop-in seat handover; `test_net_ball`, `test_net_goal`, `test_net_leaver`, `test_net_drop_in` pass under coast and rough |
| **M5** | Results and loop | Results board, back to lobby (auto + manual), rematch; `test_flow_loop` (2 and 4 processes) |
| **M6** | Release | semver + stamp, CHANGELOG, `release.ps1 -Bump` → tag → tested build → `gh release create` with both archives, `SHA256SUMS.txt` and the CHANGELOG section as notes; `-DryRun`; pack_logs |
| **M7** | Sign-off and polish | Two-PC Steam checklist passed (lobbies, invites both ways, cold-start invite, avatars, SDR RTT, 20-min coast soak with telemetry reviewed); `new_project.ps1` produces a renamed project that passes all tests |
| v2 | Later | Spectator mode, text chat, macOS export, host migration (only if a game needs it) |

### 11.1 As built: where the code differs from this spec
Recorded at M7 (2026-12-05). Where the code and this spec disagree, the code and these notes are current.
- **Autoloads.** `Session`, `Flow` (MatchFlow, pausable) and `Audio` (AudioDirector, generated sounds). `GameSettings`
  and `InputSetup` stay static.
- **No `net_join.gd`.** Drop-in is a branch of `net_match.gd`'s state machine. The countdown cancels itself when the
  roster changes.
- **GameMode** has `tick(dt)` (every machine, every frame) alongside `host_tick`. Event kinds are `"<id>.*"` (Rally
  sends `rally.*`).
- **Test runner.** A `REALTIME` marker runs wall-clock-paced tests under `--max-fps 60`. `test_flow_loop` runs with 3
  processes under off and coast. Under `-Visual` on Linux, the runner uses OpenGL and ignores xvfb's V-Sync warning
  (open for the owner in `docs/decisions.md`).
- **CrewAuto** flags also include `--opts`, `--auto-play` and `--mode`. Template tests register the stub at run time
  (`ModeRegistry.register`), so a build ships only the real modes.
- **Not built yet:** `mutation_check.ps1`, the lab (`lab.ps1`, `test_lab`) and `GraphicsQuality` (2D template). The
  two-PC Steam checklist (M7) needs two real machines: `docs/steam-playtest-checklist.md`.

---

## 12. Open questions for you
None open. Answered:
1. **Scripts.** PowerShell only, no `.sh` twins (decided 2026-12-05).

---

## Appendix A: What each repo contributes

| Repo | Engine | Takeaways for the template |
|---|---|---|
| **babamech** | 4.7 | The most complete, newest stack: `scripts/net/` (Session, wire, clock, link sim, telemetry, Steam lobby/identity/avatar), the hello handshake and refusals, bots in seats, a host-owned crew scale, the barrier with checksum, the loading screen, the debrief board, `GameSettings`, `GraphicsQuality` with the integrated-GPU relaunch, `UiScale`, `BuildVersion`, `CrewAuto` hands-off loops, `run.ps1 -Crew N -Link L`, layout/visual/serial/net tests, the contract lint, the lab |
| **cast** | 4.7 | The networking design doc (owner authority, options table, BtF post-mortem, four content shapes), the M0-M7 build plan, seat handover / drop-in (taken into v1), invites while in a job, no pause online, `Net.guard_write`, the two-PC Steam checklist, `pack_logs` shipped beside the exe |
| **flap** | 4.7 | Lab origin, `mutation_check` (bug replay gate), runner fails on engine `ERROR:`/`WARNING:`, `SHARDS`, perf / probe scripts, controls settings tabs, pause on focus loss, F1 hints / F3 instruments |
| **bridge-to-friendship** | 4.7 | `godot.manifest` engine pin + `godot_env` (deps in repo, version refusal, APPDATA/XDG redirect), `editor.ps1`, `import_check`, verified zip, `DebugSettings` registry + env overrides + console, round state machine, results screen, HUD model/view split; netcode post-mortem (reliable-by-accident snapshots, MTU, interpolation, measure don't guess) |
| **inkwood** | 4.7 | BtF infra twin + `tar_pack` (0755 on Linux), `gate.ps1` (smoke-first, mutex), versioned `PROTOCOL` handshake with refuse, agent operating model (lead + builders, claims in `docs/status.md`) |
| **project_deep_space** | 4.4 | `InputBindings` remapping (fix: save to `user://`), `PerfProbe` tags, UI font ramp, agent skills folder |
| **team-dark** | 4.4 | Lobby browser UI; theme presets incl. high contrast; anti-patterns: scattered engine versions, gitignored export presets, `MultiplayerSynchronizer`, killing every Godot process |
| **Ballista-Tanks** | 4.7 | Minimal runner shape, input actions in code with `physical_keycode`, `play_session.ps1` (SendInput into a real window) |

**Gaps that no repo fills, which this spec adds:** semver with a bump step; CHANGELOG-driven GitHub Releases;
engine download checksums; a lobby with ready/countdown/host options; a lobby browser in the current stack; Linux
builds; the gamepad focus test; a rename script for new projects. (CI, Steam uploads and
rich presence were considered and dropped, 2026-12-05.)
