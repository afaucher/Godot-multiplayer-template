class_name RallyBot
extends Node
## Rally's one bot behaviour (docs/SPEC.md 3.1): no difficulty levels. Runs on the host for a seat no human holds and
## drives that seat's paddle (an OWNED ACTOR of the host). It moves toward where the ball will cross its side, re-aiming
## every REACTION seconds with a small aim error from the host's bot RNG (seeded from the match seed).

const REACTION := 0.15
const AIM_ERROR := 0.22

var seat := 0
var mode: RallyMode = null
var target := 0.0
## False for the autopilot (a human seat's paddle driven by this behaviour in tests): it doesn't count as the seat's bot.
var registers := true
var _next := 0.0


func net_fields() -> Dictionary:
	return {"seat": Net.SPAWN, "mode": Net.LOCAL, "target": Net.LOCAL, "registers": Net.LOCAL, "_next": Net.LOCAL}


func _enter_tree() -> void:
	if mode != null and registers:
		mode.bots[seat] = self


func _exit_tree() -> void:
	if mode != null and mode.bots.get(seat) == self:
		mode.bots.erase(seat)


## -1..1: which way to move the paddle now.
func axis(now: float) -> float:
	if now >= _next:
		_next = now + REACTION
		target = _aim(now)
	var d := target - mode.paddle_u[seat]
	return clampf(d / 0.15, -1.0, 1.0)


func _aim(now: float) -> float:
	var b := mode.ball
	var cross := b.goal_crossing(maxf(now, b.t0))
	if float(cross[0]) == INF or int(cross[1]) != seat:
		return 0.0
	var p := b.position_at(float(cross[0]))
	return clampf(p.dot(RallyBall.tangent(seat)) + mode.bot_rng.randf_range(-AIM_ERROR, AIM_ERROR), -RallyMode.U_MAX, RallyMode.U_MAX)
