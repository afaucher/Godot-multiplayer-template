class_name MatchFlow
extends Node
## The `Flow` autoload: glue between the match lifecycle (Session.match_net, NetMatch: replicated state, barrier,
## drop-in) and the GameMode (docs/SPEC.md 2.4a-2.7). On every machine it builds the mode when a match launches,
## reports the checksum, starts it at match.go, hands seats over in place and routes "<mode>.*" events to it. On the host
## it runs the bots, ticks the mode and ends the match when the mode says it is over. Screens follow Session.match_net.state
## and read `mode` / `root` from here; nothing here draws.

signal match_built(root: Node)
signal match_started()
signal match_torn_down()

## The running match's mode and root (null outside a match).
var mode: GameMode = null
var root: Node = null
## The launch params being played.
var params: Dictionary = {}
var started := false
## Host: seat -> the bot node playing it.
var bots: Dictionary = {}
## How long the last build took (loading screen, match.ready).
var build_ms := 0
## Tests: don't report the checksum (a slow-loading member).
var hold_ready := false
## A drop-in waiting for match.join before it can play.
var awaiting_join := false

var _end_sent := false


func _ready() -> void:
	# Pausable: only solo ever pauses the tree (the pause menu; Session.pause_solo stops the clock with it), and then the
	# match and its bots stop too. Online the tree never pauses.
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var m := Session.match_net
	m.launched.connect(_on_launched)
	m.went.connect(_on_went)
	m.seat_changed.connect(_on_seat_changed)
	m.joined_match.connect(_on_joined)
	m.state_changed.connect(_on_state)
	m.ended.connect(func(_reason: String, results: Dictionary) -> void:
		ResultsLog.write(results, str(params.get("mode", "")), params.get("opts", {})))
	m.late_state_provider = func() -> Dictionary: return mode.late_join_state() if mode != null else {}
	Session.event_received.connect(_on_event)
	Session.session_ended.connect(func(_r: String) -> void: teardown())


func in_match() -> bool:
	return mode != null


func _on_launched(p: Dictionary) -> void:
	teardown()
	params = p
	mode = ModeRegistry.create(str(p.get("mode", "")))
	if mode == null:
		mode = ModeRegistry.create(ModeRegistry.default_id())
	if mode == null:
		push_error("[Flow] no game mode to build")
		return
	var t0 := Time.get_ticks_msec()
	root = mode.build(int(p["seed"]), mode.merged_opts(p.get("opts", {})), p.get("seats", []))
	root.name = "Match"
	add_child(root)
	build_ms = Time.get_ticks_msec() - t0
	awaiting_join = bool(p.get("late", false))
	_end_sent = false
	print("[Flow] built %s (seed %d) in %d ms%s" % [mode.id(), int(p["seed"]), build_ms, " (drop-in)" if awaiting_join else ""])
	match_built.emit(root)
	if not hold_ready:
		Session.match_net.report_ready(mode.checksum(), build_ms)


func _on_went(at: float) -> void:
	if mode == null or started:
		return
	started = true
	mode.start(at)
	_sync_bots()
	match_started.emit()


func _on_seat_changed(seat: int, owner: int, epoch: int) -> void:
	if mode == null:
		return
	mode.on_seat_changed(seat, owner, epoch)
	_sync_bots()


func _on_joined(seat: int, epoch: int, late: Dictionary) -> void:
	if mode == null:
		return
	awaiting_join = false
	if not late.is_empty():
		mode.apply_late_join(late)
	mode.on_seat_changed(seat, Session.local_id(), epoch)
	if Session.match_net.started and not started:
		started = true
		mode.start(Session.match_net.start_at)
		match_started.emit()


func _on_state(st: String) -> void:
	if st == NetMatch.LOBBY or st == NetMatch.RESULTS:
		teardown()


func _on_event(from: int, kind: String, data: Dictionary, stamp: float) -> void:
	if mode != null and kind.begins_with(mode.id() + "."):
		mode.on_event(from, kind, data, stamp)


## Host: a bot for every seat no human holds, none for the others.
func _sync_bots() -> void:
	if mode == null or root == null or not Session.is_host():
		return
	for seat in Session.MAX_SEATS:
		var bot_seat := Session.seats.is_bot(seat)
		if bot_seat and not bots.has(seat):
			var b := mode.make_bot(seat)
			b.name = "Bot%d" % seat
			root.add_child(b)
			bots[seat] = b
		elif not bot_seat and bots.has(seat):
			(bots[seat] as Node).queue_free()
			bots.erase(seat)


func _process(delta: float) -> void:
	if mode == null or not started or awaiting_join:
		return
	mode.tick(delta)
	if Session.is_host() and Session.match_net.state == NetMatch.PLAYING:
		mode.host_tick(delta)
		if not _end_sent and mode.is_over():
			_end_sent = true
			Session.match_net.end_match("over", mode.results())


func teardown() -> void:
	if root != null:
		root.queue_free()
	var had := mode != null
	root = null
	mode = null
	params = {}
	started = false
	awaiting_join = false
	bots.clear()
	Session.stream.clear()
	if had:
		match_torn_down.emit()
