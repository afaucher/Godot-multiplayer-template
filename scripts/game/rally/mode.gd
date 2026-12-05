class_name RallyMode
extends GameMode
## RALLY, the template's PLACEHOLDER GAME (docs/SPEC.md 3): four paddles, one ball, first to the points target. It exists
## to be replaced (tools/new_project.ps1 removes it) and is the worked example of every network shape:
##
##   paddle (human or bot)  OWNED ACTOR: its machine streams {x, v} at 30 Hz (Net.stream(), actor = seat)
##   ball flight            SCHEDULED EFFECT: a trajectory (p0, v0, t0, epoch), computed everywhere from the shared clock
##   ball <-> paddle        THE DEFENDER DECIDES: each machine tests the ball against the paddles IT resolves; on a hit it
##                          applies it at once and sends rally.hit; the host accepts the first claim of the current epoch
##                          and broadcasts rally.traj (a stale claim gets the current trajectory back)
##   goal                   HOST-ARBITRATED with a grace window: the host waits GOAL_GRACE past the crossing for a save
##   scores, serve, end     host-owned: rally.goal, rally.serve
##   seat hand-over         the paddle stays where it is; streams carry the seat's ownership epoch
##   late joiner            late_join_state(): trajectory, rules, paddle positions
##   sparks, shake          COSMETIC (RallyArena, its own RNG)

const SPEEDS := {"slow": 3.0, "normal": 4.0, "fast": 5.5}
const SPEEDUP := 1.05
const MAX_SPEED_FACTOR := 2.2
const SERVE_DELAY := 2.0
const PADDLE_HALF := 0.6
const PADDLE_INSET := 0.25
const PADDLE_SPEED := 5.0
const MAX_ANGLE := deg_to_rad(60.0)
const U_MAX := RallyBall.HALF - RallyBall.POST_R - PADDLE_HALF
## A rebase pop is hidden by an offset that decays over about this long.
const SMOOTH := 0.12

var seed_ := 0
var opts := {}
var rules := RallyRules.new()
var ball := RallyBall.new()
var start_at := 0.0
var over := false
## seat -> paddle position along its side (metres) and velocity, as this machine shows it.
var paddle_u: Array[float] = [0.0, 0.0, 0.0, 0.0]
var paddle_v: Array[float] = [0.0, 0.0, 0.0, 0.0]
## Host: seat -> the bot node driving it (bots register themselves).
var bots := {}
var serve_rng := RandomNumberGenerator.new()
var bot_rng := RandomNumberGenerator.new()
var arena: RallyArena = null
## Display offset of the ball after a rebase (decays to zero).
var ball_offset := Vector2.ZERO
## Host: the trajectory epoch a goal was already ruled for.
var ruled_epoch := -1
var last_t := -1.0
## Tests: an extra delay before this machine's hit claims are sent (a slow defender).
var claim_delay := 0.0
## Tests and the attract loop: this machine's own paddle is driven by the bot behaviour.
var autopilot := false
var _pending_claims: Array = []
## Diagnostics (tests, telemetry): claims this machine sent; on the host, claims it received and refused.
var claims_sent := 0
var claims_received := 0
var claims_refused := 0
var _auto: RallyBot = null


func net_fields() -> Dictionary:
	return {"seed_": Net.SPAWN, "opts": Net.SPAWN, "rules": Net.OWNER, "ball": Net.OWNER, "start_at": Net.SPAWN,
		"over": Net.OWNER, "paddle_u": Net.OWNER, "paddle_v": Net.OWNER, "bots": Net.LOCAL, "serve_rng": Net.SPAWN,
		"bot_rng": Net.LOCAL, "arena": Net.LOCAL, "ball_offset": Net.LOCAL, "ruled_epoch": Net.LOCAL, "last_t": Net.LOCAL,
		"claim_delay": Net.LOCAL, "autopilot": Net.LOCAL, "_pending_claims": Net.LOCAL, "_auto": Net.LOCAL,
		"claims_sent": Net.LOCAL, "claims_received": Net.LOCAL, "claims_refused": Net.LOCAL}


func id() -> String:
	return "rally"


func display_name() -> String:
	return "Rally"


func options_schema() -> Array[Dictionary]:
	return [
		{"key": "points", "label": "Points to win", "type": "int", "default": 7, "min": 3, "max": 21},
		{"key": "ball_speed", "label": "Ball speed", "type": "enum", "default": "normal", "choices": ["slow", "normal", "fast"]},
	]


func build(seed_value: int, o: Dictionary, _seats: Array) -> Node:
	seed_ = seed_value
	opts = merged_opts(o)
	rules = RallyRules.new(int(opts["points"]))
	serve_rng.seed = seed_
	bot_rng.seed = seed_ ^ 0xB07
	ball = RallyBall.make(Vector2.ZERO, Vector2.ZERO, 0.0, 0)
	Session.stream.configure([{"name": "x", "kind": "mm", "interp": "hermite", "vel": "v"},
		{"name": "v", "kind": "mm", "interp": "linear"}])
	arena = RallyArena.new()
	arena.mode = self
	return arena


func checksum() -> String:
	return ("rally|%d|%s|%s|%s" % [seed_, JSON.stringify(opts), RallyBall.HALF, RallyBall.POST_R]).md5_text()


func base_speed() -> float:
	return float(SPEEDS.get(str(opts.get("ball_speed", "normal")), 4.0))


func start(at: float) -> void:
	start_at = at
	if Net.is_host() and ball.epoch == 0:
		_host_serve(at + SERVE_DELAY - 1.0)


func on_seat_changed(seat: int, _owner: int, epoch: int) -> void:
	# The paddle stays where this machine shows it; the new owner continues from there.
	if not Net.resolves(seat):
		Session.stream.drop_local(seat)
	Session.stream.set_epoch(seat, epoch)


func late_join_state() -> Dictionary:
	return {"ball": ball.to_array(), "rules": rules.to_dict(), "paddles": paddle_u.duplicate(), "start_at": start_at,
		"over": over, "ruled": ruled_epoch}


func apply_late_join(state: Dictionary) -> void:
	ball = RallyBall.from_array(state["ball"])
	rules.from_dict(state["rules"])
	var p: Array = state.get("paddles", [])
	for i in mini(p.size(), 4):
		paddle_u[i] = float(p[i])
	start_at = float(state.get("start_at", start_at))
	over = bool(state.get("over", false))
	ruled_epoch = int(state.get("ruled", -1))


func make_bot(seat: int) -> Node:
	var b := RallyBot.new()
	b.seat = seat
	b.mode = self
	return b


# --- Every frame --------------------------------------------------------------------------------------------------

func tick(dt: float) -> void:
	var now := Net.host_time()
	for seat in 4:
		if Net.resolves(seat):
			var axis := 0.0
			if bots.has(seat) and Session.seats.is_bot(seat):
				axis = (bots[seat] as RallyBot).axis(now)
			elif seat == Net.my_seat():
				axis = _autopilot_axis(seat, now) if autopilot else local_axis()
			move_paddle(seat, axis, dt)
			Session.stream.set_local(seat, Net.epoch_of(seat), {"x": paddle_u[seat], "v": paddle_v[seat]})
		else:
			var s := Session.stream.puppet(seat)
			if not s.is_empty():
				paddle_u[seat] = float(s["x"])
				paddle_v[seat] = float(s["v"])
	if last_t >= 0.0 and not over:
		_check_hits(last_t, now)
	last_t = now
	ball_offset = ball_offset.lerp(Vector2.ZERO, clampf(dt / SMOOTH, 0.0, 1.0))
	_flush_claims(now)


## The local player's paddle input, -1..1 (keyboard / gamepad actions from InputSetup; "right" on their own screen).
func local_axis() -> float:
	if not InputMap.has_action("move_left") or not InputMap.has_action("move_right"):
		return 0.0
	return Input.get_axis("move_left", "move_right")


func _autopilot_axis(seat: int, now: float) -> float:
	if _auto == null or _auto.seat != seat:
		if _auto != null:
			_auto.queue_free()
		_auto = RallyBot.new()
		_auto.seat = seat
		_auto.registers = false
		_auto.mode = self
		arena.add_child(_auto)   # freed with the match
	return _auto.axis(now)


func move_paddle(seat: int, axis: float, dt: float) -> void:
	var before := paddle_u[seat]
	paddle_u[seat] = clampf(before + clampf(axis, -1.0, 1.0) * PADDLE_SPEED * dt, -U_MAX, U_MAX)
	paddle_v[seat] = (paddle_u[seat] - before) / dt if dt > 0.0 else 0.0


## Where the ball is drawn: the trajectory at the shared clock plus the decaying rebase offset.
func ball_display(now: float) -> Vector2:
	return ball.position_at(now) + ball_offset


## World position of a seat's paddle centre.
static func paddle_pos(seat: int, u: float) -> Vector2:
	return RallyBall.normal(seat) * (RallyBall.HALF - PADDLE_INSET) + RallyBall.tangent(seat) * u


## The paddle face the ball's centre touches: n . p = FACE.
static func face() -> float:
	return RallyBall.HALF - PADDLE_INSET - RallyBall.BALL_R


## Test every paddle this machine resolves against the ball's flight between t_a and t_b.
func _check_hits(t_a: float, t_b: float) -> void:
	if t_b <= ball.t0:
		return
	t_a = maxf(t_a, ball.t0)
	for seat in 4:
		if not Net.resolves(seat):
			continue
		var n := RallyBall.normal(seat)
		var pa := ball.position_at(t_a)
		var pb := ball.position_at(t_b)
		if not (pa.dot(n) < face() and pb.dot(n) >= face()):
			continue
		var tc := _bisect_face(seat, t_a, t_b)
		var st: Array = ball.state_at(tc)
		var p: Vector2 = st[0]
		var v: Vector2 = st[1]
		if v.dot(n) <= 0.0:
			continue
		var off := p.dot(RallyBall.tangent(seat)) - paddle_u[seat]
		if absf(off) > PADDLE_HALF + RallyBall.BALL_R:
			continue
		var nv := deflect(seat, v, off)
		_claim(seat, tc, p, nv)
		return


func _bisect_face(seat: int, a: float, b: float) -> float:
	var n := RallyBall.normal(seat)
	for _i in 16:
		var m := (a + b) * 0.5
		if ball.position_at(m).dot(n) < face():
			a = m
		else:
			b = m
	return b


## The ball's new velocity after `seat`'s paddle hits it `off` metres from the paddle's centre.
func deflect(seat: int, v: Vector2, off: float) -> Vector2:
	var n := RallyBall.normal(seat)
	var tgt := RallyBall.tangent(seat)
	var speed := minf(v.length() * SPEEDUP, base_speed() * MAX_SPEED_FACTOR)
	var ang := clampf(off / PADDLE_HALF, -1.0, 1.0) * MAX_ANGLE
	return (-n * cos(ang) + tgt * sin(ang)) * speed


## This machine decided its paddle hit the ball: apply it now, tell the host.
func _claim(seat: int, t: float, p: Vector2, v: Vector2) -> void:
	var claim := {"seat": seat, "epoch": ball.epoch, "t": t, "p": [p.x, p.y], "v": [v.x, v.y]}
	if Net.is_host():
		_host_accept(claim, 1)
		return
	_rebase(RallyBall.make(p, v, t, ball.epoch + 1, seat))
	claims_sent += 1
	if claim_delay > 0.0:
		_pending_claims.append([Net.host_time() + claim_delay, claim])
	else:
		Net.request("rally.hit", claim)


func _flush_claims(now: float) -> void:
	while not _pending_claims.is_empty() and float(_pending_claims[0][0]) <= now:
		Net.request("rally.hit", _pending_claims.pop_front()[1])


func _rebase(b: RallyBall) -> void:
	var now := Net.host_time()
	var shown := ball_display(now)
	ball = b
	ball_offset = shown - ball.position_at(now)
	if ball_offset.length() > 1.5:
		ball_offset = Vector2.ZERO   # a serve or a big correction: jump
	if arena != null:
		arena.on_rebase(b)


# --- Events ------------------------------------------------------------------------------------------------------

func on_event(from: int, kind: String, data: Dictionary, _stamp: float) -> void:
	match kind:
		"rally.hit":
			if Net.is_host():
				_host_accept(data, from)
		"rally.traj":
			var b := RallyBall.from_array(data["ball"])
			if b.epoch >= ball.epoch or bool(data.get("force", false)):
				if b.toucher >= 0 and int(data.get("hit", 0)) == 1 and not Net.is_host():
					rules.hit(b.toucher)
				_rebase(b)
		"rally.goal":
			if not Net.is_host():
				rules.from_dict(data["rules"])
			over = bool(data.get("over", false))
			if arena != null:
				arena.on_goal(int(data["seat"]), int(data["scorer"]))
		"rally.serve":
			if not Net.is_host():
				rules.serve()
			_rebase(RallyBall.from_array(data["ball"]))


# --- Host --------------------------------------------------------------------------------------------------------

func _host_accept(claim: Dictionary, from: int) -> void:
	var seat := int(claim["seat"])
	var owner := Session.seats.owner(seat)
	var allowed := (owner == from) or (owner == 0 and from == 1)
	if from != 1:
		claims_received += 1
	if not allowed or int(claim["epoch"]) != ball.epoch or over:
		claims_refused += 1
		if from != 1:
			Session.send_event(from, "rally.traj", {"ball": ball.to_array(), "force": true})
		return
	var p: Array = claim["p"]
	var v: Array = claim["v"]
	rules.hit(seat)
	var b := RallyBall.make(Vector2(float(p[0]), float(p[1])), Vector2(float(v[0]), float(v[1])), float(claim["t"]), ball.epoch + 1, seat)
	Net.broadcast("rally.traj", {"ball": b.to_array(), "hit": 1})


func host_tick(_dt: float) -> void:
	if over:
		return
	var now := Net.host_time()
	if ball.epoch == ruled_epoch:
		return
	var cross := ball.goal_crossing(ball.t0)
	if float(cross[0]) == INF:
		return
	var seat := int(cross[1])
	if now < float(cross[0]) + goal_grace(seat):
		return
	ruled_epoch = ball.epoch
	var scorer := rules.goal(seat)
	over = rules.winner() >= 0
	Net.broadcast("rally.goal", {"seat": seat, "scorer": scorer, "t": float(cross[0]), "rules": rules.to_dict(), "over": over})
	if not over:
		_host_serve(now + SERVE_DELAY)


## How long the host waits past a goal crossing for the defender's save: covers its claim's trip (docs/networking.md 3).
func goal_grace(seat: int) -> float:
	var owner := Session.seats.owner(seat)
	if owner == 0 or owner == 1:
		return 0.25
	var rtt := float(Session.member(owner).get("rtt", 100.0)) / 1000.0
	return minf(0.25 + rtt * 0.5, 0.4)


## The next serve, rolled from the match RNG (the same sequence for the same seed).
func next_serve(at: float, epoch: int) -> RallyBall:
	var k := serve_rng.randi_range(0, 3)
	var ang := k * PI * 0.5 + serve_rng.randf_range(-0.6, 0.6)
	return RallyBall.make(Vector2.ZERO, Vector2(cos(ang), sin(ang)) * base_speed(), at, epoch, -1)


func _host_serve(at: float) -> void:
	var b := next_serve(at, ball.epoch + 1)
	rules.serve()
	Net.broadcast("rally.serve", {"ball": b.to_array()})


func is_over() -> bool:
	return over


func results() -> Dictionary:
	var w := rules.winner()
	var stats := {"points": {}, "conceded": {}, "hits": {}, "longest": {}}
	for s in 4:
		stats["points"][s] = rules.scores[s]
		stats["conceded"][s] = rules.conceded[s]
		stats["hits"][s] = rules.hits[s]
		stats["longest"][s] = rules.longest[s]
	return {"outcome": "win" if w >= 0 else "draw", "winner_seats": [w] if w >= 0 else [],
		"placements": rules.placements(), "stats": stats, "length_s": snappedf(Net.host_time() - start_at, 0.1)}


func public_state() -> Dictionary:
	return {"scores": rules.scores.duplicate(), "target": rules.target, "serve_at": ball.t0, "rally": rules.rally_hits,
		"over": over}


func stats_schema() -> Array[Dictionary]:
	return [
		{"id": "points", "label": "Points", "better": "high", "format": "%d"},
		{"id": "conceded", "label": "Goals conceded", "better": "low", "format": "%d"},
		{"id": "hits", "label": "Hits", "better": "high", "format": "%d"},
		{"id": "longest", "label": "Longest rally", "better": "high", "format": "%d"},
	]


func hud_scoreline(state: Dictionary) -> Array:
	var out := []
	var sc: Array = state.get("scores", [0, 0, 0, 0])
	for s in 4:
		out.append({"label": "", "value": str(sc[s])})
	return out


func lab_subjects() -> Array:
	return []
