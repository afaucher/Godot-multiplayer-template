extends TestCase
## Solo runs the same lifecycle as online play (docs/SPEC.md 2.2 "Play solo", 2.4a), in one process with the stub mode:
## LOBBY -> COUNTDOWN -> LOADING -> PLAYING -> OUTCOME -> RESULTS -> LOBBY, three bots seated, the results carrying the
## stub's stat for every seat and the seat history, then a rematch straight from the results board, then leave.

const REALTIME := true
const TEST_TIMEOUT := 40

var states: Array[String] = []


func setup() -> void:
	use_wall_clock(35.0)
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")
	Session.match_net.state_changed.connect(func(s: String) -> void: states.append(s))
	check(Session.start_solo(), "a solo session opens")
	check(Session.is_host() and Session.is_solo(), "solo: this machine hosts")
	eq(Session.seats.free_count(), 3, "three bots")
	Session.set_opts({"mode": "stub", "length": 1})
	Session.match_net.outcome_hold = 0.3
	Session.match_net.results_hold = 0.5
	check(Session.match_net.start_countdown(), "solo can start at once (no ready check)")
	if not await wait_wall(func() -> bool: return Session.match_net.state == NetMatch.PLAYING, 6.0, "the match starts"):
		finish()
		return
	check(Flow.in_match() and Flow.mode.id() == "stub", "the stub mode is running")
	eq(Flow.bots.size(), 3, "the host runs a bot for each empty seat")
	await wait_wall(func() -> bool: return Session.match_net.state == NetMatch.RESULTS, 6.0, "the match ends and the results show")
	var r := Session.match_net.last_results
	eq((r.get("stats", {}) as Dictionary).has("travel"), true, "results carry the mode's stat")
	eq(((r["stats"] as Dictionary)["travel"] as Dictionary).size(), 4, "for every seat")
	eq((r.get("seats", []) as Array).size(), 4, "and the seat history")
	eq(str((r.get("names", {}) as Dictionary).get(1, "")), NetSeats.bot_name(1), "and who held each seat")
	check(not Flow.in_match(), "the match is torn down on the results board")
	check(Session.match_net.rematch(), "the host can rematch from the results board")
	await wait_wall(func() -> bool: return Session.match_net.state == NetMatch.PLAYING, 6.0, "the rematch starts")
	await wait_wall(func() -> bool: return Session.match_net.state == NetMatch.LOBBY, 8.0, "back to the lobby when the board's time runs out")
	var want: Array[String] = [NetMatch.COUNTDOWN, NetMatch.LOADING, NetMatch.PLAYING, NetMatch.OUTCOME, NetMatch.RESULTS,
		NetMatch.LOADING, NetMatch.PLAYING, NetMatch.OUTCOME, NetMatch.RESULTS, NetMatch.LOBBY]
	eq(states, want, "the states in order")
	Session.leave()
	eq(Session.online(), false, "leaving ends the solo session")
	finish()
