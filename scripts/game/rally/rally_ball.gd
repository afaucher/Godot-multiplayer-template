class_name RallyBall
extends RefCounted
## The ball's flight, as a PURE FUNCTION of its trajectory and the shared clock (docs/SPEC.md 3.4): a SCHEDULED EFFECT.
## A trajectory is (p0, v0, t0, epoch, toucher); every machine computes the position at any host_time() itself, round-post
## bounces included, so nothing streams. Before t0 (a serve's countdown) the ball waits at p0. Contacts with paddles change
## the trajectory (the defender decides, RallyMode); posts are part of the function.
##
## Arena (metres, Godot 2D: y down): a square of half-size HALF; seat 0 defends the bottom side (y = +HALF), 1 the left,
## 2 the top, 3 the right. Round posts of radius POST_R stand on the corners. Crossing a side between the posts is a goal.

const HALF := 4.0
const POST_R := 0.6
const BALL_R := 0.12
const MAX_BOUNCES := 24
## Outward normal of each seat's goal.
const NORMALS := [Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0)]

var p0 := Vector2.ZERO
var v0 := Vector2.ZERO
var t0 := 0.0
var epoch := 0
var toucher := -1


func net_fields() -> Dictionary:
	return {"p0": Net.OWNER, "v0": Net.OWNER, "t0": Net.OWNER, "epoch": Net.OWNER, "toucher": Net.OWNER}


static func make(p: Vector2, v: Vector2, t: float, e: int, who: int = -1) -> RallyBall:
	var b := RallyBall.new()
	b.p0 = p
	b.v0 = v
	b.t0 = t
	b.epoch = e
	b.toucher = who
	return b


static func normal(seat: int) -> Vector2:
	return NORMALS[seat]


## Along a seat's side: +1 is "right" on that player's screen (its goal at the bottom).
static func tangent(seat: int) -> Vector2:
	var n: Vector2 = NORMALS[seat]
	return Vector2(n.y, -n.x)


static func posts() -> Array[Vector2]:
	return [Vector2(HALF, HALF), Vector2(-HALF, HALF), Vector2(-HALF, -HALF), Vector2(HALF, -HALF)]


func position_at(t: float) -> Vector2:
	return state_at(t)[0]


func velocity_at(t: float) -> Vector2:
	return state_at(t)[1]


## [position, velocity] at time t.
func state_at(t: float) -> Array:
	if t <= t0:
		return [p0, v0]
	var p := p0
	var v := v0
	var tt := t0
	for _i in MAX_BOUNCES:
		var hit := next_post(p, v)
		if hit[0] == INF or tt + float(hit[0]) >= t:
			break
		p += v * float(hit[0])
		v = v.bounce((p - (hit[1] as Vector2)).normalized())
		tt += float(hit[0])
	return [p + v * (t - tt), v]


## [seconds until the ball touches a post, its centre] or [INF, ZERO].
static func next_post(p: Vector2, v: Vector2) -> Array:
	var best := INF
	var at := Vector2.ZERO
	var r := POST_R + BALL_R
	for c in posts():
		var d := p - c
		var a := v.dot(v)
		var b := 2.0 * d.dot(v)
		var cc := d.dot(d) - r * r
		if a <= 0.0 or b >= 0.0:
			continue   # standing still, or moving away from this post
		var disc := b * b - 4.0 * a * cc
		if disc < 0.0:
			continue
		var s := (-b - sqrt(disc)) / (2.0 * a)
		if s > 1e-6 and s < best:
			best = s
			at = c
	return [best, at]


## The next goal crossing after `from_t`: [time, seat] (or [INF, -1]). The ball crosses a side when its centre passes it.
func goal_crossing(from_t: float) -> Array:
	var start := maxf(from_t, t0)
	var p := p0
	var v := v0
	var tt := t0
	for _i in MAX_BOUNCES + 1:
		var hit := next_post(p, v)
		var seg_end := float(hit[0])
		var cross := _side_crossing(p, v)
		if float(cross[0]) < seg_end:
			var tc := tt + float(cross[0])
			if tc >= start - 1e-6:
				return [tc, int(cross[1])]
			return [INF, -1]
		if seg_end == INF:
			break
		p += v * seg_end
		v = v.bounce((p - (hit[1] as Vector2)).normalized())
		tt += seg_end
	return [INF, -1]


## [seconds until the centre crosses a side line from inside, seat] for a straight flight.
static func _side_crossing(p: Vector2, v: Vector2) -> Array:
	var best := INF
	var seat := -1
	for s in 4:
		var n: Vector2 = NORMALS[s]
		var vn := v.dot(n)
		if vn <= 0.0:
			continue
		var d := (HALF - p.dot(n)) / vn
		if d >= 0.0 and d < best:
			best = d
			seat = s
	return [best, seat]


func to_array() -> Array:
	return [p0.x, p0.y, v0.x, v0.y, t0, epoch, toucher]


static func from_array(a: Array) -> RallyBall:
	return make(Vector2(float(a[0]), float(a[1])), Vector2(float(a[2]), float(a[3])), float(a[4]), int(a[5]), int(a[6]))
