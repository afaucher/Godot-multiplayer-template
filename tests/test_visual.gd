extends TestCase
## Real pixels (docs/SPEC.md 9.1): the menu, the lobby, a match and the results board are not blank and differ from each
## other. VISUAL: skipped by -TestAll; run with `pwsh ./test_runner.ps1 -Visual` (on a display-less Linux box:
## `xvfb-run -a pwsh ./test_runner.ps1 -Visual`). Shots land in test_logs/shots/. The match uses the default mode (the
## placeholder until you replace it).

const VISUAL := true
const REALTIME := true
const TEST_TIMEOUT := 60


func setup() -> void:
	use_wall_clock(55.0)
	var sc := ShotCheck.new(self)
	var fx := UiFixture.new(self)
	var shots := {}
	await fx.mount("menu")
	shots["menu"] = await sc.grab("menu")
	await fx.mount("lobby_solo")
	shots["lobby"] = await sc.grab("lobby")
	# A match on the default mode, three bots and an autopilot-less player.
	Session.set_opts(MatchOptionsPanel.complete({"mode": ModeRegistry.default_id()}))
	Session.match_net.outcome_hold = 0.3
	Session.match_net.start_countdown(true)
	await wait_wall(func() -> bool: return fx.router().current == "match", 10.0, "the match shows")
	await wait_wall(func() -> bool: return Session.host_time() > Session.match_net.start_at + 1.0, 5.0, "a second of play")
	shots["match"] = await sc.grab("match")
	Session.match_net.last_results = UiFixture.sample_results()
	await fx.mount("results")
	shots["results"] = await sc.grab("results")
	for k: String in shots:
		sc.not_blank(shots[k], Rect2(0, 0, 1, 1), k)
	var keys := shots.keys()
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			sc.shots_differ(shots[keys[i]], shots[keys[j]], "%s vs %s" % [keys[i], keys[j]])
	fx.cleanup()
	await frames(2)
	finish()
