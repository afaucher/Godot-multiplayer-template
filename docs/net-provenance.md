# Where the netcode came from

`docs/networking.md` section 6 explains the policy, "extract, don't fork". This file is the ledger: every file under
`scripts/net/core/` names its source commit, and every change the template made to it is listed here. A later fix in
babamech or cast is re-copied and its commit recorded below. A fix made here is offered back the same way.

Rule 4 in `AGENTS.md` (the core-isolation check in `tests/test_net_contract.gd`): `scripts/net/core/` names no class
declared outside `scripts/net/`, so these files can be re-copied byte for byte.

## `scripts/net/core/`: copied from babamech `0d27844`

Checked on 2026-12-05 by diffing each file against babamech `0d27844`. Every file is that file plus one header line on
line 3 that names this ledger, except for the changes listed in the table.

| File | Source | Template changes |
|---|---|---|
| `net_wire.gd` | babamech `0d27844` `scripts/net/net_wire.gd` | header line only |
| `net_clock.gd` | babamech `0d27844` | header line only |
| `net_link.gd` | babamech `0d27844` | **resend spike**: with probability `loss`, a reliable event's first send is "lost" and it arrives one round trip (2 × latency) later, holding back everything behind it. Its own RNG stream (`_resend_rng`), new counter `resent`. Promised in networking.md section 6, tested by `tests/test_net_link_sim.gd`. *Offer back to babamech.* |
| `net_steam_link.gd` | babamech `0d27844` | header line only |
| `net_telemetry.gd` | babamech `0d27844` | header line only |
| `steam_identity.gd` | babamech `0d27844` | header line only |
| `steam_avatar.gd` | babamech `0d27844` | header line only |
| `steam_lobby.gd` | babamech `0d27844` | `LOBBY_GAME_KEY` (`tools/new_project.ps1` gives each new game a fresh suffix); build version and protocol are passed in by `Session` instead of read from babamech's `BuildVersion`; lobby type (public / friends / private) from settings; refusal wording |

To re-check a file: `git -C ../babamech show 0d27844:scripts/net/<file>.gd | diff - scripts/net/core/<file>.gd`. Expect
only the header line, and for the files above, the changes listed.

## Adapted, not verbatim

| File | Source | What changed |
|---|---|---|
| `scripts/net/session/net_puppet_buffer.gd` | babamech `0d27844` `net_puppet_buffer.gd` (successor of cast's `NetInterp`) | The timing logic is kept line for line: adaptive delay, Hermite position, linear across stalls, the 150 ms extrapolation cap, teleports. The sample is now generic: `NetStream`'s field list says how each field is interpolated (hermite / linear / angle / step) instead of babamech's mech fields. |
| `scripts/test_support/net_test.gd`, the net part of `test_runner.ps1` | babamech `0d27844` | Random ports, `LINKS`, the host-as-judge pattern, commands and reports. Adds `PEERS` > 2 and the stub-mode helpers. |
| `tests/test_net_link.gd` | babamech `0d27844` | Ported to the template's `Session` API; the thresholds are unchanged. |

## `scripts/net/session/`: new, written against the template's protocol

These were written fresh against `docs/SPEC.md` section 5.4, with the named file open beside them for behaviour and edge
cases. They hold no game code.

| File | Reference | Notes |
|---|---|---|
| `net_session.gd` (the `Session` autoload) | babamech `net_session.gd` | Transports, handshake, roster, refusals, kick, leave / bye / linger, watchdogs, relayed events, solo, invites. About 1,050 lines against the target of 600: the solo clock pause, lobby codes, avatars and the Steam lobby glue landed here. A split is proposed for when it next grows. |
| `net_seats.gd` | cast `seat_handover.gd` | 4 seats; owner (peer or bot) and ownership epoch per seat; the seat history the results board shows |
| `net_match.gd` | babamech `net_mission.gd` | Lobby, countdown, launch, checksum barrier, go, outcome, results, rematch. **Drop-in lives here too**: the planned `net_join.gd` (cast) was folded in, because joining mid-match is one more branch of the same state machine (snapshot from `GameMode.late_join_state()`). |
| `net_stream.gd` | babamech `net_mech_stream.gd` + `net_mech_codec.gd` | The generic owned-actor stream: field list, quantisation, MTU check, epoch in the header, forwarding through the host |
| `net.gd` (the `Net` facade) | cast `net.gd` | Authority kinds, `resolves`, `owner_of`, `request`, `broadcast`, `guard_write` |
