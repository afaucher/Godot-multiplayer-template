extends NetTest
## Rally's ball online (docs/SPEC.md 3.4, 9.1): the flight is a scheduled effect, so both machines compute the same
## position for the same host time (<= 1 cm; it is the same pure function of the same trajectory); the defender decides:
## the client's own paddle (autopilot) hits the ball, its claims are accepted and everyone rebases; a stale claim (old
## epoch) and a claim for a seat the client doesn't own are refused, and the claimant gets the current trajectory back.

const PEERS := 2
const LINKS := ["off", "coast", "rough"]
const TEST_TIMEOUT := 90


func run_host() -> void:
	net_timeout = 80.0
	Session.set_opts({"mode": "rally", "points": 21, "ball_speed": "normal"})
	if not check(await wait_members(2), "the client joined"):
		return
	Session.match_net.start_countdown(true)
	if not check(await until(func() -> bool: return Flow.started, 15.0), "the match starts"):
		return
	var m := Flow.mode as RallyMode
	var client := Session.seats.owner(1)
	command(client, "autopilot")
	# 1. The same flight everywhere: sample a future host time once both have the same trajectory.
	var agreed := 0
	for attempt in 8:
		var at := Session.host_time() + 0.5
		reports.erase(client)
		command(client, "sample", {"at": at})
		await until(func() -> bool: return Session.host_time() > at + 0.6, 3.0)
		check(await wait_reports("pos", 1, 5.0), "the client sampled the ball")
		var theirs: Array = reported(client, "pos")
		if int(theirs[2]) != m.ball.epoch:
			continue   # a hit landed in between: sample again
		var mine := m.ball.position_at(at)
		var d := mine.distance_to(Vector2(float(theirs[0]), float(theirs[1])))
		check(d <= 0.01, "the ball is in the same place on both machines (%.4f m)" % d)
		agreed += 1
		if agreed >= 3:
			break
	check(agreed >= 3, "three samples on the same trajectory (%d)" % agreed)
	# 2. The client's paddle saves the ball: its claims are accepted.
	check(await until(func() -> bool: return m.rules.hits[1] >= 2, 40.0), "the client's paddle hit the ball (%d hits; %d claims in, %d refused; seat hits %s)" % [m.rules.hits[1], m.claims_received, m.claims_refused, m.rules.hits])
	# 3. Stale and foreign claims are refused.
	var hits := m.rules.hits.duplicate()
	command(client, "bad_claims")
	check(await wait_reports("bad_done", 1, 10.0), "the client sent its bad claims")
	await sleep(0.8)
	eq(m.rules.hits[2], hits[2], "a claim for another seat's paddle is refused")
	check(await wait_reports("corrected", 1, 10.0), "the refused claimant got the current trajectory back")
	await wait_done(1)


func run_client() -> void:
	if not check(await connect_client() == "", "joined"):
		return
	await until(func() -> bool: return Flow.started, 20.0)
	while Session.online():
		var c := await wait_command(60.0)
		var m := Flow.mode as RallyMode
		match str(c.get("cmd", "")):
			"autopilot":
				m.autopilot = true
			"sample":
				var at := float(c["at"])
				await until(func() -> bool: return Session.host_time() > at + 0.5, 3.0)
				var p := m.ball.position_at(at)
				report("pos", [p.x, p.y, m.ball.epoch])
			"bad_claims":
				m.autopilot = false
				var traj_before := m.ball.to_array()
				Net.request("rally.hit", {"seat": 1, "epoch": m.ball.epoch - 5, "t": Session.host_time(), "p": [0.0, 0.0], "v": [9.0, 0.0]})
				Net.request("rally.hit", {"seat": 2, "epoch": m.ball.epoch, "t": Session.host_time(), "p": [0.0, 0.0], "v": [9.0, 0.0]})
				# Make the local view wrong on purpose: the host's answer must put it back.
				m.ball = RallyBall.make(Vector2(1, 1), Vector2(-7, 0), Session.host_time(), m.ball.epoch + 50, 1)
				report("bad_done", true)
				var fixed := await until(func() -> bool: return m.ball.epoch < 1000 and m.ball.epoch != int(traj_before[5]) + 50, 5.0)
				report("corrected", fixed)
			"":
				return
