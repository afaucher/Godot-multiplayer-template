extends NetTest
## The load barrier (docs/SPEC.md 2.5): launch -> every machine builds and reports its checksum -> go at one moment on the
## shared clock. Then a second launch where c2's arena differs ("Desync: different arena") and c1 never finishes loading
## ("Didn't load the match in time"): both are sent out with the reason and the host plays on with bots.

const PEERS := 3
const LINKS := ["off", "coast"]


func before_session() -> void:
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")
	if index == 1:
		expect_end = NetMatch.LOAD_SLOW
	elif index == 2:
		expect_end = NetMatch.DESYNC


func run_host() -> void:
	Session.set_opts({"mode": "stub", "length": 1})
	Session.match_net.outcome_hold = 0.3
	Session.match_net.results_hold = 0.3
	Session.match_net.load_timeout = 2.0
	if not check(await wait_members(3), "both clients joined"):
		return
	check(Session.match_net.start_countdown(true), "force start")
	command_all("round1")
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.PLAYING, 12.0), "the barrier passes")
	check(await wait_reports("go", 2), "both clients started")
	for p: int in peers_with("go"):
		near(float(reported(p, "go")), Session.match_net.start_at, 0.0001, "peer %d starts at the host's moment" % p)
		eq(str(reported(p, "sum")), Session.match_net.host_sum, "peer %d built the same arena" % p)
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.LOBBY, 12.0), "round 1 ends back in the lobby")
	command_all("round2")
	check(await wait_reports("armed", 2), "the clients are set up to fail round 2")
	check(Session.match_net.start_countdown(true), "force start round 2")
	check(await until(func() -> bool: return Session.members.size() == 1, 15.0), "the desynced and the slow member are sent out")
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.PLAYING, 5.0), "the host plays on")
	eq(Session.seats.free_count(), 3, "bots took both seats")


func run_client() -> void:
	if not check(await connect_client() == "", "joined"):
		return
	while Session.online():
		var c := await wait_command(30.0)
		match str(c.get("cmd", "")):
			"round1":
				await until(func() -> bool: return Session.match_net.state == NetMatch.PLAYING, 15.0)
				report("sum", Flow.mode.checksum() if Flow.mode != null else "")
				report("go", Session.match_net.start_at)
			"round2":
				if index == 1:
					Flow.hold_ready = true
				else:
					StubMode.salt = "different"
				report("armed", true)
			"":
				return
