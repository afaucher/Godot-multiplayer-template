extends TestCase
## Rally's rules and ball (docs/SPEC.md 3.1, 3.4), headless, plus one bot-only match played to the end:
## points go to the last toucher, none after an untouched serve or an own goal; the first to the target wins; serves come
## from the match RNG (same seed, same serves); the ball's flight is a pure function (continuous, post bounces mirror,
## the goal crossing is where the flight says); a deflection depends on where the paddle was hit.

const REALTIME := true
const TEST_TIMEOUT := 200


func setup() -> void:
	use_wall_clock(110.0)
	_rules()
	_ball()
	_serve_and_deflect()
	await _bot_match()
	finish()


func _rules() -> void:
	var r := RallyRules.new(3)
	r.serve()
	eq(r.goal(0), -1, "an untouched serve scores for nobody")
	r.hit(1)
	r.hit(2)
	eq(r.goal(0), 2, "the point goes to the last toucher")
	r.hit(0)
	eq(r.goal(0), -1, "an own goal scores for nobody")
	eq(r.conceded[0], 3, "every goal counts as conceded")
	eq(r.toucher, -1, "a goal resets the toucher for the next serve")
	for i in 2:
		r.hit(3)
		r.hit(1)
		r.hit(3)
		r.goal(2)
	eq(r.scores[3], 2, "seat 3 has two points")
	eq(r.longest[1], 3, "the longest rally a seat took part in")
	eq(r.winner(), -1, "no winner below the target")
	r.hit(2)
	r.goal(1)
	r.hit(3)
	r.goal(0)
	eq(r.winner(), 3, "first to the target wins")
	eq(r.placements()[0], 3, "the winner is placed first")
	var copy := RallyRules.new()
	copy.from_dict(r.to_dict())
	eq(copy.to_dict(), r.to_dict(), "rules survive the wire")


func _ball() -> void:
	var b := RallyBall.make(Vector2.ZERO, Vector2(0, 4), 10.0, 1)
	eq(b.position_at(9.0), Vector2.ZERO, "before t0 the ball waits")
	near(b.position_at(10.5).y, 2.0, 0.0001, "straight flight")
	var c := b.goal_crossing(10.0)
	near(float(c[0]), 10.0 + RallyBall.HALF / 4.0, 0.0001, "straight down: crosses the bottom side")
	eq(int(c[1]), 0, "into seat 0's goal")
	# Into the bottom-right post at 45 degrees: it comes straight back.
	var d := RallyBall.make(Vector2.ZERO, Vector2(3, 3), 0.0, 1)
	var hit := RallyBall.next_post(d.p0, d.v0)
	check(float(hit[0]) < INF, "a diagonal reaches a post")
	var after := d.velocity_at(float(hit[0]) + 0.1)
	check(after.dot(Vector2(1, 1)) < 0.0, "and bounces back (%s)" % after)
	near(after.length(), d.v0.length(), 0.0001, "bounces keep the speed")
	var prev := d.position_at(0.0)
	var jumps := 0
	for i in 600:
		var p := d.position_at(i * 0.01)
		if p.distance_to(prev) > 0.1:
			jumps += 1
		prev = p
	eq(jumps, 0, "the flight is continuous through bounces")
	var copy := RallyBall.from_array(d.to_array())
	eq(copy.position_at(3.3), d.position_at(3.3), "a trajectory survives the wire")


func _serve_and_deflect() -> void:
	var a := RallyMode.new()
	var b := RallyMode.new()
	var ra := a.build(77, {}, [])
	var rb := b.build(77, {}, [])
	var same := true
	for i in 5:
		if a.next_serve(i, i).v0 != b.next_serve(i, i).v0:
			same = false
	check(same, "the same seed serves the same way")
	var c := RallyMode.new()
	var rc := c.build(78, {}, [])
	var mid := a.deflect(0, Vector2(0, 4), 0.0)
	check(mid.y < 0.0 and absf(mid.x) < 0.0001, "a centre hit goes straight back (%s)" % mid)
	near(mid.length(), 4.0 * RallyMode.SPEEDUP, 0.0001, "and speeds up")
	var edge := a.deflect(0, Vector2(0, 4), RallyMode.PADDLE_HALF)
	check(edge.x > 0.0, "an edge hit angles toward that side (%s)" % edge)
	var fast := a.deflect(0, Vector2(0, 100), 0.0)
	near(fast.length(), a.base_speed() * RallyMode.MAX_SPEED_FACTOR, 0.0001, "speed is capped")
	for r: Node in [ra, rb, rc]:
		r.free()


func _bot_match() -> void:
	Session.start_solo()
	Session.set_opts({"mode": "rally", "points": 3, "ball_speed": "fast"})
	Session.match_net.outcome_hold = 0.2
	Session.match_net.fixed_seed = 7   # the same serves every run (a 3-point bot match takes about 85 s of wall time)
	Session.match_net.start_countdown()
	if not await wait_wall(func() -> bool: return Flow.started, 8.0, "the match starts"):
		return
	# The local player's seat is driven by the bot behaviour too, so the match plays itself.
	(Flow.mode as RallyMode).autopilot = true
	var t0 := Time.get_ticks_msec()
	if not await wait_wall(func() -> bool: return Session.match_net.state != NetMatch.PLAYING, 170.0, "a bot match reaches 3 points"):
		return
	var r := Session.match_net.last_results
	var pts: Dictionary = (r["stats"] as Dictionary)["points"]
	var best := 0
	for s: Variant in pts:
		best = maxi(best, int(pts[s]))
	eq(best, 3, "the winner has the target")
	eq(str(r["outcome"]), "win", "the outcome is a win")
	var hits := 0
	for s: Variant in (r["stats"] as Dictionary)["hits"]:
		hits += int((r["stats"] as Dictionary)["hits"][s])
	check(hits > 0, "the bots hit the ball (%d hits)" % hits)
	print("[Rally] bot match to 3: %.1f s, %d hits" % [(Time.get_ticks_msec() - t0) / 1000.0, hits])
	Session.leave()
