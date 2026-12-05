extends NetTest
## Goal arbitration with a grace window (docs/SPEC.md 3.4, docs/networking.md 3), under a lagged link. The host serves
## straight at the client's goal (seat 1, along y = 0: no other paddle in the way) three times:
##   A. the client saves, but its claim leaves 0.12 s late: inside GOAL_GRACE, so the save stands (no goal);
##   B. the client's paddle is parked out of reach: the host rules a goal against seat 1;
##   C. the client saves, but its claim leaves 0.6 s late: past the grace, the goal stands and the client is corrected.

const PEERS := 2
const LINKS := ["coast"]
const TEST_TIMEOUT := 60


func run_host() -> void:
	Session.set_opts({"mode": "rally", "points": 21, "ball_speed": "slow"})
	if not check(await wait_members(2), "the client joined"):
		return
	Session.match_net.start_countdown(true)
	if not check(await until(func() -> bool: return Flow.started, 15.0), "the match starts"):
		return
	var m := Flow.mode as RallyMode
	var client := Session.seats.owner(1)
	m.ruled_epoch = 1 << 30   # hold the host's own serves while the test sets the scene
	await sleep(0.5)
	for case_: Array in [["A", "save", 0.12, false], ["B", "park", 0.0, true], ["C", "save", 0.6, true]]:
		reports.erase(client)
		command(client, str(case_[1]), {"delay": case_[2]})
		check(await wait_reports("set", 1, 10.0), "%s: the client is set" % case_[0])
		var conceded: int = m.rules.conceded[1]
		var hits: int = m.rules.hits[1]
		var serve := RallyBall.make(Vector2.ZERO, Vector2(-m.base_speed(), 0.0), Session.host_time() + 0.6, m.ball.epoch + 1, -1)
		m.rules.serve()
		m.ruled_epoch = -1
		Net.broadcast("rally.serve", {"ball": serve.to_array()})
		var cross := serve.goal_crossing(serve.t0)
		await until(func() -> bool: return Session.host_time() > float(cross[0]) + 0.6, 10.0)
		m.ruled_epoch = 1 << 30
		if bool(case_[3]):
			eq(m.rules.conceded[1], conceded + 1, "%s: the host ruled a goal against seat 1" % case_[0])
		else:
			eq(m.rules.conceded[1], conceded, "%s: the late (but in-grace) save stands" % case_[0])
			eq(m.rules.hits[1], hits + 1, "%s: and counts as a hit" % case_[0])
	command(client, "check_view")
	check(await wait_reports("view", 1, 10.0), "the client reports its view")
	eq(int(reported(client, "view")), m.rules.conceded[1], "the corrected client agrees with the host's score")
	await wait_done(1)


func run_client() -> void:
	if not check(await connect_client() == "", "joined"):
		return
	await until(func() -> bool: return Flow.started, 20.0)
	while Session.online():
		var c := await wait_command(30.0)
		var m := Flow.mode as RallyMode
		match str(c.get("cmd", "")):
			"save":
				m.autopilot = true
				m.claim_delay = float(c["delay"])
				report("set", true)
			"park":
				m.autopilot = false
				m.claim_delay = 0.0
				m.paddle_u[1] = RallyMode.U_MAX
				report("set", true)
			"check_view":
				await sleep(0.5)
				report("view", m.rules.conceded[1])
			"":
				return
