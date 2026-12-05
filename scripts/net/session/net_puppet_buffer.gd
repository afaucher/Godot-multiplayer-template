class_name NetPuppetBuffer
extends RefCounted
## The interpolation buffer behind one puppet (an actor another machine owns): the owner's samples, shown about DELAY
## behind the shared clock, so the puppet is always BETWEEN two samples and glides on through a lost or late packet.
##
## ADAPTED from babamech 0d27844 `net_puppet_buffer.gd` (docs/net-provenance.md). The timing logic is kept line for line
## (adaptive delay, Hermite position, linear across a stall, the extrapolation cap, teleports). babamech's sample was a
## typed NetMechState with mech fields; here a sample is a Dictionary {"t": shared-clock seconds, <field>: value, ...}
## and NetStream's field list says how each field interpolates:
##   "hermite"  cubic Hermite from the samples' values AND their velocity field (`vel`); linear across a stall
##   "linear"   lerp
##   "angle"    the short way round (radians)
##   "step"     the earlier sample's value (flags, counters)
## A field named "tp" is a teleport counter: when it changes the buffer empties, so the puppet jumps instead of sliding.
##
## Past the newest sample (a packet late or lost) the puppet extrapolates hermite fields along their velocity for up to
## EXTRAP_MAX, then holds. The delay adapts: the 90th percentile of how late samples arrive (arrival minus sample time)
## plus MARGIN, never below DELAY, capped at DELAY_MAX, slewed at SLEW s/s.

const DELAY := 0.10
const DELAY_MAX := 0.40
const MARGIN := 0.03
const EXTRAP_MAX := 0.15
const KEEP := 24
const LAG_WINDOW := 60
const WARMUP := 8
const SLEW := 0.10
const LINEAR_GAP := 0.25

## [{name, interp, vel?}] (NetStream's field list).
var fields: Array = []
var delay := DELAY
var samples: Array[Dictionary] = []
var teleports := 0
var accepted := 0
var refused := 0
## Times sample() ran past the newest sample (extrapolating or holding).
var starved := 0

var _lags: Array[float] = []
var _tp := -1
var _teleported := false
var _target := DELAY


func _init(field_list: Array = []) -> void:
	fields = field_list


## Add a sample that arrived at `arrival` (host_time seconds). False when it is not newer than what we have.
func push(s: Dictionary, arrival: float) -> bool:
	var t := float(s["t"])
	if not samples.is_empty() and t <= float(samples[samples.size() - 1]["t"]) + 0.0001:
		refused += 1
		return false
	var tp := int(s.get("tp", -1))
	if _tp != -1 and tp != _tp:
		samples.clear()
		teleports += 1
		_teleported = true
	_tp = tp
	samples.append(s)
	if samples.size() > KEEP:
		samples.remove_at(0)
	accepted += 1
	_lags.append(maxf(arrival - t, 0.0))
	if _lags.size() > LAG_WINDOW:
		_lags.remove_at(0)
	_target = _compute_target()
	if accepted <= WARMUP:
		delay = _target
	return true


## True once after a teleport sample was pushed.
func take_teleport() -> bool:
	var t := _teleported
	_teleported = false
	return t


func newest() -> Dictionary:
	return samples[samples.size() - 1] if not samples.is_empty() else {}


func clear() -> void:
	samples.clear()
	_lags.clear()
	_tp = -1
	_teleported = false
	_target = DELAY
	delay = DELAY
	accepted = 0


## Move the delay toward its target by `dt` seconds' worth of slewing.
func step_delay(dt: float) -> void:
	var step := SLEW * dt
	delay += clampf(_target - delay, -step, step)


func _compute_target() -> float:
	if _lags.is_empty():
		return DELAY
	var sorted := _lags.duplicate()
	sorted.sort()
	var p90: float = sorted[mini(int(float(sorted.size()) * 0.9), sorted.size() - 1)]
	return clampf(p90 + MARGIN, DELAY, DELAY_MAX)


## The state to show at shared-clock time `t`, or {} with no samples. A new Dictionary every call.
func sample(t: float) -> Dictionary:
	if samples.is_empty():
		return {}
	var first := samples[0]
	if t <= float(first["t"]):
		var s0 := first.duplicate()
		s0["t"] = t
		return s0
	var last := samples[samples.size() - 1]
	if t >= float(last["t"]):
		starved += 1
		var s := last.duplicate()
		var ahead := minf(t - float(last["t"]), EXTRAP_MAX)
		for f: Dictionary in fields:
			if str(f.get("interp", "")) == "hermite" and f.has("vel"):
				s[f["name"]] = float(last[f["name"]]) + float(last[f["vel"]]) * ahead
		s["t"] = t
		return s
	var i := samples.size() - 2
	while i > 0 and float(samples[i]["t"]) > t:
		i -= 1
	var a := samples[i]
	var b := samples[i + 1]
	var h := float(b["t"]) - float(a["t"])
	var u := clampf((t - float(a["t"])) / maxf(h, 0.0001), 0.0, 1.0)
	var out := a.duplicate()
	out["t"] = t
	for f: Dictionary in fields:
		var n: String = f["name"]
		match str(f.get("interp", "linear")):
			"hermite":
				if h > LINEAR_GAP or not f.has("vel"):
					out[n] = lerpf(float(a[n]), float(b[n]), u)
				else:
					var vn: String = f["vel"]
					out[n] = hermite(float(a[n]), float(a[vn]), float(b[n]), float(b[vn]), h, u)
			"angle":
				out[n] = lerp_angle(float(a[n]), float(b[n]), u)
			"step":
				out[n] = a[n]
			_:
				out[n] = lerpf(float(a[n]), float(b[n]), u)
	return out


## Cubic Hermite: positions p0 / p1, velocities v0 / v1 (per second), samples h seconds apart, u in 0..1.
static func hermite(p0: float, v0: float, p1: float, v1: float, h: float, u: float) -> float:
	var u2 := u * u
	var u3 := u2 * u
	return (2.0 * u3 - 3.0 * u2 + 1.0) * p0 + (u3 - 2.0 * u2 + u) * v0 * h \
			+ (-2.0 * u3 + 3.0 * u2) * p1 + (u3 - u2) * v1 * h
