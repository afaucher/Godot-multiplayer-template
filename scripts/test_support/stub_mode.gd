class_name StubMode
extends GameMode
## The smallest GameMode (docs/SPEC.md 6.1): one dot per seat circling the centre, a fixed-time match and one stat. The
## template's own tests (lobby, barrier, drop-in, results, flow loop) run against this, never against the placeholder
## game, so a broken or deleted Rally can't break them. It is also the contract at its smallest: read it first.
##
## Networking shapes (docs/networking.md 5): each dot is an OWNED ACTOR (its seat's owner streams its angle; a bot's on
## the host); the match clock is derived from the shared clock (start_at + length), so nothing else replicates.
## Tests register it: ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd").

## Tests: change this process's checksum (a desync).
static var salt := ""

const SPEED := 1.5   ## radians per second

var seed_ := 0
var opts := {}
var start_at := 0.0
## seat -> angle (radians), this machine's view.
var angles := {}
## Host: seat -> radians travelled, as the host saw it (the one stat).
var travelled := {}
var dots: Array[Node2D] = []


func net_fields() -> Dictionary:
	return {"seed_": Net.SPAWN, "opts": Net.SPAWN, "start_at": Net.SPAWN, "angles": Net.OWNER, "travelled": Net.LOCAL,
		"dots": Net.LOCAL}


func id() -> String:
	return "stub"


func options_schema() -> Array[Dictionary]:
	return [{"key": "length", "label": "Match length (s)", "type": "int", "default": 3, "min": 1, "max": 60}]


func build(seed_value: int, o: Dictionary, _seats: Array) -> Node:
	seed_ = seed_value
	opts = o
	var root := Node2D.new()
	for seat in Session.MAX_SEATS:
		angles[seat] = seat * PI * 0.5
		travelled[seat] = 0.0
		var d := Node2D.new()
		d.name = "Dot%d" % seat
		root.add_child(d)
		dots.append(d)
	Session.stream.configure([{"name": "a", "kind": "angle", "interp": "angle"}])
	return root


func checksum() -> String:
	return ("stub|%d|%s|%s" % [seed_, JSON.stringify(opts), salt]).md5_text()


func start(at: float) -> void:
	start_at = at


func on_seat_changed(seat: int, _owner: int, epoch: int) -> void:
	Session.stream.drop_local(seat)
	Session.stream.set_epoch(seat, epoch)


func late_join_state() -> Dictionary:
	return {"angles": angles.duplicate(), "start_at": start_at}


func apply_late_join(state: Dictionary) -> void:
	for k: Variant in state.get("angles", {}):
		angles[int(k)] = float(state["angles"][k])
	start_at = float(state.get("start_at", start_at))


func tick(dt: float) -> void:
	for seat in Session.MAX_SEATS:
		var before := float(angles[seat])
		if Net.resolves(seat):
			angles[seat] = wrapf(before + SPEED * dt, -PI, PI)
			Session.stream.set_local(seat, Net.epoch_of(seat), {"a": angles[seat]})
		else:
			var s := Session.stream.puppet(seat)
			if not s.is_empty():
				angles[seat] = float(s["a"])
		if Net.is_host():
			travelled[seat] = float(travelled[seat]) + absf(angle_difference(before, float(angles[seat])))
		dots[seat].position = Vector2(cos(angles[seat]), sin(angles[seat])) * 200.0


func time_left() -> float:
	return maxf(float(opts.get("length", 3)) - (Net.host_time() - start_at), 0.0)


func is_over() -> bool:
	return start_at > 0.0 and time_left() <= 0.0


func results() -> Dictionary:
	var order := [0, 1, 2, 3]
	order.sort_custom(func(a: int, b: int) -> bool: return float(travelled[a]) > float(travelled[b]))
	return {"outcome": "Time", "winner_seats": [order[0]], "placements": order,
		"stats": {"travel": travelled.duplicate()}, "length_s": float(opts.get("length", 3))}


func public_state() -> Dictionary:
	return {"time_left": snappedf(time_left(), 0.1)}


func stats_schema() -> Array[Dictionary]:
	return [{"id": "travel", "label": "Distance", "better": "high", "format": "%.1f"}]


func hud_scoreline(_state: Dictionary) -> Array:
	var out := []
	for seat in Session.MAX_SEATS:
		out.append({"label": "Seat %d" % (seat + 1), "value": "%.0f" % float(travelled.get(seat, 0.0))})
	return out
