# Networking

Status: **decided**, 2026-12-05. This page is the contract for every line of network code in the template and in every
game made from it. `docs/SPEC.md` §5 summarises it; this page wins where they differ.

## 1. What it is optimized for

**Smooth play at high lag, with friends.** Concretely:

| Target | Number |
|---|---|
| Players | 2-4 humans (4 seats; bots fill the rest), one of them hosting, peer-to-peer through Steam's relay (SDR) |
| Design link ("coast") | **90 ms RTT**, ±15 ms jitter, 1.5 % loss: coast-to-coast US through a relay |
| Still playable ("rough") | **160 ms RTT**, ±30 ms jitter, 4 % loss |
| Your own character | **0 ms**. It never waits on the network and is never corrected or rubber-banded |
| What you dodged on your screen | **did not hit you**. Always, at any lag |
| Everyone else's motion | Smooth, about **100 ms in the past** (more on a bad link: adaptive up to 400 ms) |
| Joining | Any moment, including mid-match; playing within about 1 s of the host's answer |

**What it gives up to get there** (on purpose):
- **Perfect agreement.** For about half a round trip, two screens can disagree about a near miss. In co-op and
  friendly versus nobody minds, as long as each player's own experience is fair to them. A ball that grazed your
  paddle on your screen was saved, and everyone else's screen corrects to that.
- **Cheat resistance.** Each machine is trusted with its own character. That is fine with friends, and it is the
  reason the model can be this simple. Never ship this model to strangers.
- **Host migration.** The host leaving ends the session. It is rare between friends, and supporting it would mean
  every piece of host state has to be serialisable at any moment.
- **Frame-perfect determinism.** There is no lockstep and no rollback. Machines agree on *inputs to* things (seeds,
  start times, decisions), not on every frame of every thing.

## 2. Where this comes from

Three games' worth of measured experience, in order:
1. **bridge-to-friendship** used host authority with client prediction (option B below) and played "pretty poorly"
   coast-to-coast, "worse over time". Its post-mortem (`design_ideas/netcode_assessment.md`, `physics_and_authority.md`)
   found:
   - Snapshots sent as `unreliable_ordered` RPCs, which **GodotSteam sends reliably**. One lost packet stalled every
     later snapshot for a round trip, and the backlog grew. The ENet tests never showed it, because on ENet
     `unreliable_ordered` really is unreliable.
   - Snapshots up to 2.5× the MTU. Fragmentation turned 1 % link loss into about 3 % snapshot loss.
   - "Prediction islands": your predicted body against everyone else's out-of-date one. Fast actions at nearby
     bodies always mispredicted.
   - Engine state that can't be rewound (platform carry, `is_on_floor`).
   - State that existed only on the host until someone noticed.
   - The interpolation buffer, ongoing clock sync, telemetry and a two-way link simulator were planned and never
     finished.
   - Three diagnoses made by reading code were wrong. Each real cause was found by measuring the specific scenario.
2. **cast** chose **owner authority** (option A) from that post-mortem, built the infrastructure first (M0), and built
   up to late join (M6) and a two-PC Steam sign-off (M7). Its `docs/design/networking.md` has the full reasoning and
   the precedents: Destiny, Risk of Rain Returns, Vampire Survivors, Fiedler's authority hand-off.
3. **babamech** ported cast's layer and fixed what four-player co-op found. It has the newest versions of the wire,
   clock, link simulator and Steam code.

### The options considered
| | Option | Your character | Contacts | Cost | Verdict |
|---|---|---|---|---|---|
| **A** | **Owner authority**: each machine owns its character, the host owns the rest, cross-owner effects are messages | Instant, never corrected | The victim decides, so disagreements are near misses | Lowest | **Chosen** |
| B | Host authority + client prediction | Instant, corrected on mispredict | Mispredicts at every contact | Re-runnable movement, reconciliation, smoothing | What failed in bridge-to-friendship |
| C | A + extrapolated remotes | Instant | Remotes overshoot on stops | A + dead reckoning | A later upgrade *per game* if remotes feel late |
| D | Predict everything | Instant | Best contacts | Re-simulate everything per correction, in GDScript | Too expensive |
| E | Lockstep / rollback | Input delay or rollbacks | Perfect | Bit-exact determinism | No |

## 3. How each kind of lag is hidden

| What you see | Delay you feel | Technique |
|---|---|---|
| Your own character | **0** | You own it. Local simulation, streamed out, never corrected |
| Others' characters | ~100 ms behind, smooth | **Interpolation buffer** (`NetPuppetBuffer`). Shown `DELAY` = 100 ms behind the shared clock, so a puppet is always *between* two samples and glides through a lost or late packet. Hermite on position and velocity. Adaptive: the 90th percentile of arrival lateness + 30 ms, slewed at 0.1 s/s, capped at 400 ms. Past the newest sample it extrapolates for at most 150 ms, then holds. Teleports empty the buffer instead of sliding |
| An effect someone triggers (a cast, a serve, a door) | **0 desync**, starts ~200 ms after the trigger | **Scheduled effect.** One reliable broadcast `{params, start_t}` with `start_t = now + LEAD` (cast: 200 ms). Every machine, the triggering one included, runs the same pure function of `(params, host_time() - start_t)`. Nothing streams, and the lead covers the one-way trip so it starts in sync everywhere |
| Something hitting *you* | **0** | **The victim decides.** Hits on your character are tested on your machine against where you are. What you dodged did not hit you. |
| You hitting something the host owns | 0 locally; the host agrees ~½ RTT later | **The attacker decides**: your machine tests against what you see and sends `hit(id, …)`. The host applies it |
| A shove or effect on another player | ~½ RTT late on your screen | **Request to the owner.** The owner applies it. A 0.2-0.35 s ease-out hides the delay |
| Host decisions (scores, goals, match end, seat changes) | ~½ RTT | Reliable events. They are decisions, not motion, so a short delay reads as natural |
| Something everyone could disagree about (a goal at the post) | Host waits `GOAL_GRACE` | **Host arbitration with a grace window.** The host waits ≤ 0.4 s for the defender's claim before ruling. In Rally that is a ball at the goal line |
| Enemy attacks (games with AI) | — | **Telegraphs ≥ 0.3 s**, so a dodge works on every machine |

## 4. Infrastructure (day one, before any gameplay is synced)

| Piece | What it does | Numbers |
|---|---|---|
| `NetWire` | **Two channels.** EVENTS: one reliable RPC `_ev(kind, data, stamp)` on channel 1 (ordered, never lost) for decisions. PACKETS: `send_bytes` UNRELIABLE on channel 2 with a 7-byte header `u8 type, u16 seq, u32 stamp_ms`; the receiver keeps the newest seq per (sender, type) and **drops stale or duplicate packets** (u16 wrap handled) | Never `unreliable_ordered` |
| `NetClock` | **Shared clock** `host_time()` on every machine. NTP-style pings intersect the bounds of the last 24 samples (the tightest legs, even from different round trips) and are **slewed** at ≤ 50 ms/s, so time never jumps or runs backwards. Wall-clock µs, never game time | 2-8 ms error with no lag; ≤ 1 frame under coast |
| `NetLink` | **Lag/loss simulator on every process's inbound side**, so both directions are simulated (bridge-to-friendship only delayed inbound snapshots). Unreliable packets: latency ± jitter (can reorder) and dropped at `loss`. Reliable events: delayed, never dropped, never reordered | Presets off / coast / rough |
| `NetSteamLink` | The same presets on real Steam via `FakePacket*` config. It widens Steam's connected timeout to 60 s, so the session's own watchdogs decide who is gone | |
| `NetTelemetry` | **One CSV row per second per machine**: RTT, clock offset, loss, packets and bytes per type, longest silence, longest frame, buffer depth. Clients' rows are filed on the host. Notes for one-off events (desync, kick, seat change). F4 writes a "mark" row | Rates, not totals; a missing row is a gap, never a zero |
| Watchdogs | Silence-based, not transport-based: host silent 6 s → client leaves; client silent 10 s → dropped | Steam/ENet timeouts widened to 60 s |
| `NetTest` + runner | **Multi-process tests**: N headless processes over ENet localhost, each test run once per link preset (`const LINKS := ["off", "coast"]`). The host is the judge | Random free port per run |

Bandwidth rules:
- Every unreliable packet stays **under ~1200 bytes** (one MTU).
- Positions go as 24-bit millimetres (`NetWire.put_i24`).
- Owned actors stream at 30 Hz (`SEND_RATE`).
- Star topology: clients talk only to the host, which forwards others' samples together with their age.

## 5. The model in rules

Owner authority:
- **Each player's machine owns that player's actor(s)** and streams them. Nobody corrects them.
- **The host owns everything else**: bots, AI, pickups, scores, the match.
- **Cross-owner effects are messages.** The victim decides about its own actor. The attacker decides about host-owned
  targets. A targeted effect carries the target's **id**, not a position.
- **Decisions travel reliably and motion unreliably** (sequenced, newest wins).
- **Layouts are built from the host's seed** on every machine and checksum-verified at the load barrier.

Every new gameplay thing is exactly one of **four shapes** (if it fits none, design its networking before writing it):
1. **Scheduled effect**: one broadcast `{params, start_t}`, then a pure function of the shared clock everywhere.
2. **Owned actor**: streamed by its owner, interpolated elsewhere, changed by others only through **verbs** its owner
   applies (`apply_damage`, `heal`, `shove`, …).
3. **Host-arbitrated object**: clients send requests, and the host decides once and tells everyone.
4. **Cosmetic**: local only, with its own RNG.

Hard rules, each enforced by `tests/test_net_contract.gd`:
1. No network or Steam code outside `scripts/net/`.
2. Never `unreliable_ordered`, `MultiplayerSynchronizer` or `MultiplayerSpawner`.
3. Every gameplay class declares `net_fields()`, classifying every var as `SPAWN`, `OWNER`, `PRIVATE` or `LOCAL`.
4. Gameplay randomness comes only from the match-seeded RNG, never global `randf()`.
5. Other entities change only through verbs. A custom loop over actors asks `Net.resolves(actor)`.
6. Every replicated thing says how a **late joiner** gets it: in `late_join_state()`, derived from seed + clock, or
   cosmetic.
7. `scripts/net/core/` references nothing outside `scripts/net/` (§6).

Plus: values that scale with player count come from the host's replicated scale and are never counted locally.

## 6. Where the code comes from: extract, don't fork (decided)

Neither existing game's `scripts/net/` can be copied whole:
- **babamech** has the newest transport layer, but its `NetSession` (1,521 lines) and `NetMission` (657) are wired to
  mechs, pilots, depots, missions and crew scale, and it has no drop-in.
- **cast** has drop-in (`net_join.gd`, `seat_handover.gd`, ownership epochs), but those files are wired to heroes,
  spells, the Ledger and floors, and its transport files are the older versions.

A clean rewrite would throw away bug fixes that were found by measurement and that nobody remembers. So the template
**extracts**, in two layers, and records exactly where every file came from:

### `scripts/net/core/`: copied verbatim from babamech, game-agnostic
A `grep` for game class names finds nothing in these files today. They are copied byte-for-byte except for:
- comment headers;
- the `LOBBY_GAME_KEY` constant;
- `SteamLobby.build_version()`, which takes the version string from `Session` instead of calling the template's
  `BuildVersion`, so core depends on nothing outside `scripts/net/`.

| File | From | Why this version |
|---|---|---|
| `net_wire.gd` | babamech `0d27844` | cast's + `put_i24` / `get_i24` and `unwrap_stamp` (32-bit ms stamp wrap) |
| `net_clock.gd` | babamech `0d27844` | identical to cast's |
| `net_link.gd` | babamech `0d27844` | cast's + 2 lines |
| `net_steam_link.gd` | babamech `0d27844` | cast's + the 60 s Steam connected-timeout fix |
| `net_telemetry.gd` | babamech `0d27844` | cast's minus its casts/hits sheets |
| `steam_identity.gd`, `steam_avatar.gd` | babamech `0d27844` | one Steam init, test seam `use_for_tests(fake)` |
| `steam_lobby.gd` | babamech `0d27844` | cast's + the ghost-lobby guard (`_join_abandoned`) |
| `test_support/net_test.gd`, net parts of `test_runner.ps1` | babamech `0d27844` | random ports, LINKS, the host-as-judge pattern |

**Adapted, not verbatim:** `net_puppet_buffer.gd` (babamech `0d27844`, successor of cast's `NetInterp`). Its timing
logic is kept line for line: adaptive delay, Hermite position, linear across stalls, 150 ms extrapolation cap,
teleports. Its sample type is typed to `NetMechState` with mech fields (leg yaw, heat, mount aims), so that part
becomes a generic sample that `NetStream`'s field list interpolates (hermite / linear / angle / step per field).

The core layer also gets **one improvement before the port is called done**: `NetLink` delays a reliable event by an
extra round trip with probability `loss`. A lost reliable packet costs a retransmit on a real link, and today's
simulator doesn't show that spike. **Done** (`tests/test_net_link_sim.gd`; recorded in `docs/net-provenance.md`).

### `scripts/net/session/`: new files, small, written against the template's protocol
Each new file is written fresh against `docs/SPEC.md` §5.4, with the named source open beside it as the reference
for behaviour and edge cases (timeouts, refusal reasons, linger on quit, ghost lobbies). Every game-specific branch is
left out:

| New file | Reference | Job |
|---|---|---|
| `net_session.gd` (`Session` autoload) | babamech `net_session.gd` | Transports (ENet/Steam), handshake, roster, refusals, kick, leave/bye/linger, watchdogs, relayed broadcast. **Target < 600 lines** (babamech's is 1,521 with game code) |
| `net_seats.gd` | cast `seat_handover.gd` | 4 seats; owner (peer or bot) and **ownership epoch** per seat; the host's `take` / `release`; `match.seat` |
| `net_match.gd` | babamech `net_mission.gd` (launch/barrier) | `match.launch / ready / wait / go / end / rematch`, checksum barrier, desync and slow-load kicks |
| `net_join.gd` | cast `net_join.gd` | Drop-in in every state; the late-join snapshot from `GameMode.late_join_state()`. **As built: folded into `net_match.gd`**, because joining mid-match is one more branch of the same state machine |
| `net_stream.gd` | babamech `net_mech_stream.gd` + `net_mech_codec.gd` | A **generic owned-actor stream**: the game registers a field list (name, type, quantisation, interpolation: hermite / linear / angle / step). It builds the codec, keeps packets under the MTU, puts the epoch in the header, forwards through the host with age, and feeds a `NetPuppetBuffer` per actor |
| `net.gd` (`Net` facade) | cast `net.gd` | Authority kinds, `is_host`, `online`, `owner_of`, `is_puppet`, `resolves`, `request`, `guard_write`. Actor-agnostic: works on anything with `net_fields()` and an owner id |

### Proving the extraction
Each of these must pass before M2 is done:
- The **ported core tests** pass unchanged: wire stale-drop and wrap, clock accuracy under coast, link reorder and
  loss, Steam fake lobby and ghost lobby.
- **babamech's handshake test cases** pass, re-expressed against the template's `Session`.
- `test_net_contract` passes, including rule 7 (core is game-free).

`docs/net-provenance.md` keeps the table above up to date. A later fix in babamech or cast to a core file is
re-copied and its commit recorded there. A fix made in the template is offered back the same way.

## 7. Testing under lag

- Every net test runs under **off and coast** by default. Gameplay-sync tests also run under **rough**.
- Thresholds are measured, not guessed. Each threshold in a test cites the run that set it, e.g. "ball position
  ≤ 1 cm at the same host time, measured under coast".
- **Measure before diagnosing.** A lag complaint starts with telemetry from both machines (`pack_logs`), not with
  reading code.
- `run.ps1 -Crew 4 -Link rough` shows a "bad evening" on one PC.
- `docs/steam-playtest-checklist.md` (two PCs, two Steam accounts, a 20-minute coast soak) is the only proof of real
  Steam relay behaviour. Run it after any change to `scripts/net/`.

## 8. Adding networked content: checklist

1. Which of the four shapes is it? Write it in the class header.
2. Declare `net_fields()` for every var.
3. If it is an owned actor, register its stream fields (with quantisation) and check the packet stays under the MTU.
4. If something can hit or change another owner's thing, which machine decides? (victim / attacker / host)
5. How does a late joiner get it? (`late_join_state`, seed + clock, or cosmetic)
6. Write a `NetTest` that runs it under coast with 2-3 processes and checks every machine agrees within a measured
   tolerance.
7. If it is an AI attack, is the telegraph ≥ 0.3 s?
