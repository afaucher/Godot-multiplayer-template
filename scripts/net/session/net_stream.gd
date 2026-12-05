class_name NetStream
extends Node
## The generic OWNED-ACTOR stream: the child "Stream" of the Session autoload (docs/networking.md 4). Written for the
## template against babamech 0d27844 `net_mech_stream.gd` + `net_mech_codec.gd`, with the mech fields replaced by a
## field list the game registers:
##
##   Session.stream.configure([
##       {"name": "x",  "kind": "mm", "interp": "hermite", "vel": "vx"},   # metres, sent as 24-bit millimetres
##       {"name": "vx", "kind": "mm", "interp": "linear"},
##       {"name": "yaw", "kind": "angle", "interp": "angle"},              # radians, 16 bits
##       {"name": "flags", "kind": "u8", "interp": "step"},
##   ])
##
## The OWNER calls set_local(actor, epoch, values) every frame; at SEND_RATE (30 Hz) the stream sends one unreliable
## packet (NetWire.T_SNAP) holding every actor this machine owns. STAR TOPOLOGY: a client sends to the host; the host
## sends its own actors (bots) plus every client's newest sample, with the time it was taken, to every client. Every other
## machine feeds a NetPuppetBuffer per actor and asks puppet(actor) for the interpolated state ~100 ms in the past.
##
## Every entry carries the actor's OWNERSHIP EPOCH (NetSeats). set_epoch() tells the stream the current one; entries with
## any other epoch are dropped (counted in `stale_epoch`), so the previous owner's packets still in flight after a seat
## changes hands never move the actor. The host also drops entries from a peer that doesn't own the actor
## (`owner_check`). A packet stays under MTU bytes (MAX_ACTORS entries of a few fields each).

const SEND_RATE := 30.0
const MTU := 1200
const MAX_ACTORS := 32

## [{name, kind: "mm" | "angle" | "u8", interp: "hermite" | "linear" | "angle" | "step", vel?}]
var fields: Array = []
## (actor, from_peer) -> bool: may this peer stream this actor? Default: it owns the seat of that number.
var owner_check := Callable()

## Entries dropped because their epoch was not the actor's current one.
var stale_epoch := 0
## Entries dropped by the host because the sender doesn't own the actor.
var refused := 0
var packets_sent := 0
var largest_packet := 0

var _local: Dictionary = {}     ## actor -> {epoch, values}
var _epochs: Dictionary = {}    ## actor -> current epoch
var _buffers: Dictionary = {}   ## actor -> NetPuppetBuffer
var _forward: Dictionary = {}   ## host: actor -> [epoch, t, values] newest from its client, not yet forwarded
var _next_send_usec := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _session() -> NetSession:
	return get_parent() as NetSession


func configure(field_list: Array) -> void:
	clear()
	fields = field_list.duplicate(true)


func clear() -> void:
	_local.clear()
	_epochs.clear()
	_buffers.clear()
	_forward.clear()
	stale_epoch = 0
	refused = 0


## This machine owns `actor`: its current values (sent at SEND_RATE). Never interpolated here.
func set_local(actor: int, epoch: int, values: Dictionary) -> void:
	_local[actor] = {"epoch": epoch, "values": values}
	_epochs[actor] = epoch
	_buffers.erase(actor)


## This machine stops owning `actor` (a seat handed over): it becomes a puppet here.
func drop_local(actor: int) -> void:
	_local.erase(actor)


func is_local(actor: int) -> bool:
	return _local.has(actor)


## The actor's current ownership epoch. A change empties its buffer (the new owner's stream starts fresh).
func set_epoch(actor: int, epoch: int) -> void:
	if int(_epochs.get(actor, -1)) == epoch:
		return
	_epochs[actor] = epoch
	if _buffers.has(actor):
		(_buffers[actor] as NetPuppetBuffer).clear()
	_forward.erase(actor)


## The puppet's interpolated values at shared-clock time `t` (default: now minus its buffer's delay); {} with no samples.
func puppet(actor: int, t: float = -1.0) -> Dictionary:
	var b: NetPuppetBuffer = _buffers.get(actor)
	if b == null or b.samples.is_empty():
		return {}
	if t < 0.0:
		t = _session().host_time() - b.delay
	return b.sample(t)


func buffer(actor: int) -> NetPuppetBuffer:
	return _buffers.get(actor)


func _process(delta: float) -> void:
	for b: NetPuppetBuffer in _buffers.values():
		b.step_delay(delta)
	var s := _session()
	if s == null or not s.online() or s.transport == NetSession.Transport.SOLO or fields.is_empty():
		return
	var now := Time.get_ticks_usec()
	if now < _next_send_usec:
		return
	_next_send_usec = now + int(1e6 / SEND_RATE)
	var t := s.host_time()
	var entries: Array = []
	for actor: int in _local:
		entries.append([actor, int(_local[actor]["epoch"]), t, _local[actor]["values"]])
	if s.hosting:
		for actor: int in _forward:
			entries.append([actor] + (_forward[actor] as Array))
		_forward.clear()
	if entries.is_empty():
		return
	var bytes := encode(entries)
	largest_packet = maxi(largest_packet, bytes.size() + NetWire.HEADER)
	packets_sent += 1
	s.send_packet(0 if s.hosting else 1, NetWire.T_SNAP, bytes)


func on_packet(from: int, _stamp_ms: int, payload: PackedByteArray) -> void:
	var s := _session()
	var now := s.host_time()
	for e: Array in decode(payload, now):
		var actor := int(e[0])
		var epoch := int(e[1])
		if _local.has(actor):
			continue
		if s.hosting and not _may_stream(actor, from):
			refused += 1
			continue
		if _epochs.has(actor) and (int(_epochs[actor]) & 0xFF) != epoch:
			stale_epoch += 1
			continue
		var sample: Dictionary = (e[3] as Dictionary).duplicate()
		sample["t"] = float(e[2])
		if not _buffers.has(actor):
			_buffers[actor] = NetPuppetBuffer.new(fields)
		if (_buffers[actor] as NetPuppetBuffer).push(sample, now) and s.hosting:
			_forward[actor] = [int(_epochs.get(actor, epoch)), float(e[2]), e[3]]


func _may_stream(actor: int, from: int) -> bool:
	if owner_check.is_valid():
		return bool(owner_check.call(actor, from))
	return _session().seats.owner(actor) == from


## [[actor, epoch, t, {field: value}]] -> bytes: u8 count, then per entry u8 actor, u8 epoch, u32 t_ms, fields.
func encode(entries: Array) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u8(mini(entries.size(), MAX_ACTORS))
	for i in mini(entries.size(), MAX_ACTORS):
		var e: Array = entries[i]
		b.put_u8(int(e[0]) & 0xFF)
		b.put_u8(int(e[1]) & 0xFF)
		b.put_u32(int(float(e[2]) * 1000.0) & 0xFFFFFFFF)
		var v: Dictionary = e[3]
		for f: Dictionary in fields:
			var x: Variant = v.get(f["name"], 0)
			match str(f.get("kind", "mm")):
				"angle": b.put_u16(int(round(wrapf(float(x), 0.0, TAU) / TAU * 65536.0)) & 0xFFFF)
				"u8": b.put_u8(int(x) & 0xFF)
				_: NetWire.put_i24(b, int(round(float(x) * 1000.0)))
	return b.data_array


func decode(bytes: PackedByteArray, now: float) -> Array:
	var out: Array = []
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	if bytes.is_empty():
		return out
	var n := b.get_u8()
	for _i in n:
		if b.get_position() + 6 > bytes.size():
			break
		var actor := b.get_u8()
		var epoch := b.get_u8()
		var t := NetWire.unwrap_stamp(b.get_u32(), now)
		var v := {}
		for f: Dictionary in fields:
			match str(f.get("kind", "mm")):
				"angle": v[f["name"]] = wrapf(float(b.get_u16()) / 65536.0 * TAU, -PI, PI)
				"u8": v[f["name"]] = b.get_u8()
				_: v[f["name"]] = float(NetWire.get_i24(b)) / 1000.0
		out.append([actor, epoch, t, v])
	return out
