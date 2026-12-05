# Two-PC Steam playtest checklist

The only proof of real Steam behaviour (relay, invites, avatars) is two real machines. Headless tests use ENet and a fake
Steam (`test_steam_fake`). Run this before a release that changed anything under `scripts/net/`, and once for every
new game made from the template (`docs/SPEC.md` M7).

**Needs:** two PCs (Windows, or Linux for the Linux section), two Steam accounts that are friends, both logged in to
Steam, and the same release archive on both (lobbies pair on the exact build stamp). Builds must have GodotSteam:
`godotsteam.url` pinned (`docs/release.md`). Write the date, build stamp and results at the bottom.

## Setup
- [ ] Both: the main menu shows the Steam chip with the account name, and the build label matches.
- [ ] Both: Settings > Network > Link simulation is "off".

## Lobbies
- [ ] A: Host. The lobby shows A in seat 1 and three bots. The lobby code is a Steam lobby id.
- [ ] B: Quick join finds A's lobby, and B takes a bot's seat. Both rosters agree, with avatars, names and a ping.
- [ ] B: Leave, then Browse: A's lobby is listed with its player count, and joining from the list works.
- [ ] A: set the lobby to Friends only (Settings > Network). B, not friends with A, can't see it. Set it back.
- [ ] A: Kick B. B lands on the menu with the reason; A's roster shows a bot again.

## Invites
- [ ] A: Invite friends opens the Steam overlay; invite B. B accepts from the Steam friends list and joins A's lobby.
- [ ] B: host. A, already in a different solo session, accepts B's invite: the prompt asks to leave first, then joins.
- [ ] **Cold start:** quit the game on B. A invites B; B accepts from Steam. The game launches (`+connect_lobby`) and
      joins A's lobby without B touching the menu.

## Match
- [ ] Both ready, A starts. The countdown and loading screen show both, and the match starts on both together.
- [ ] Play to the end. Results agree on both: placements, stats, seat history.
- [ ] Rematch, then Back to lobby early on B: B sees the lobby while A still sees the board; both end in the lobby.
- [ ] Mid-match, B quits the game (Alt+F4). A sees B's seat turn into a bot within 10 s, and the match goes on.
- [ ] B starts again and joins A's match in progress (drop-in): B takes a bot's seat at once, with no waiting.
- [ ] Mid-match, A quits. B lands on the main menu with "The host ended the session" (or "host silent").

## Lag (the reason this template exists: smooth high-lag play)
- [ ] The F3 overlay on B shows the RTT through Steam's relay (SDR). Write it down.
- [ ] Both: set Link simulation to "coast" and play a match. Paddles glide; nothing teleports; goals feel fair.
- [ ] **20-minute soak under coast:** use `--auto-relaunch` on A (or play). Afterwards, pack logs on both (Settings >
      About) and read the telemetry: no gaps (missing seconds), the clock offset stays within a frame, the puppet
      buffer depth is steady, and there are no desync kicks.

## Linux
- [ ] The Linux archive extracts with the executable bit kept and launches from a terminal.
- [ ] Steam starts up (Steam chip), and a Linux host and a Windows client play a match both ways round.

## Record
| Date | Build stamp | A (OS) | B (OS) | RTT via SDR | Result / issues |
|---|---|---|---|---|---|
| | | | | | |
