class_name NetMatch
extends Node
## The match lifecycle: the child "Match" of the Session autoload (docs/SPEC.md 2.4a, 2.5, 2.7). Written for the
## template against babamech 0d27844 `net_mission.gd` (launch, checksum barrier, desync and slow-load kicks) and cast
## `net_join.gd` / `seat_handover.gd` (drop-in in every state, ownership epochs).
##
##   LOBBY -> COUNTDOWN -> LOADING -> PLAYING -> OUTCOME -> RESULTS -> LOBBY   (a rematch goes RESULTS -> LOADING)
##
## The HOST changes state; every machine's screens follow the replicated state (it rides in every sys.roster), so no
## screen decides on its own where the group goes next. This file knows nothing about any game: the match is built and
## checksummed by whoever listens to `launched` (MatchFlow), which answers with report_ready(sum).
##
## Drop-in: a member who joins during LOADING / PLAYING / OUTCOME is admitted without a seat, gets the launch params in
## its welcome, builds the match and reports its checksum like everyone else. On a match the host takes the lowest bot
## seat for it (the epoch goes up), broadcasts match.seat and sends it match.join {seat, epoch, late_state}, where
## late_state comes from `late_state_provider` (GameMode.late_join_state()). In LOBBY / COUNTDOWN / RESULTS the joiner is
## seated at once. A leaver's seat goes back to a bot the same way (match.seat with owner 0).

signal state_changed(state: String)
## Every machine: build the match. params {seed, mode, opts, seats, start_t, late}. `late` is true for a drop-in.
signal launched(params: Dictionary)
## Every machine: the barrier passed; the match starts at `start_at` on the shared clock.
signal went(start_at: float)
## Every machine: a seat changed hands (drop-in or drop-out).
signal seat_changed(seat: int, owner: int, epoch: int)
## The drop-in joiner: you play `seat` from now on; apply `late_state` to show the match as it is.
signal joined_match(seat: int, epoch: int, late_state: Dictionary)
## Every machine: the host ended the match (OUTCOME starts). `results` is GameMode.results() plus "seats" history.
signal ended(reason: String, results: Dictionary)
signal countdown_changed(at: float)
## Host: barrier progress (peers whose checksum matched), for the loading screen ticks.
signal barrier_changed(ready: Array)

const LOBBY := "lobby"
const COUNTDOWN := "countdown"
const LOADING := "loading"
const PLAYING := "playing"
const OUTCOME := "outcome"
const RESULTS := "results"

const COUNTDOWN_SEC := 3.0
const LAUNCH_LEAD := 2.5
const GO_LEAD := 0.5
const OUTCOME_HOLD := 3.0
const RESULTS_HOLD := 20.0
const DESYNC := "Desync: different arena"
const LOAD_SLOW := "Didn't load the match in time"

## Seconds after start_t a member may take to report its checksum before it is kicked (tests shorten it).
var load_timeout := 45.0
## Host: how long the outcome shows before the results board (tests shorten it).
var outcome_hold := OUTCOME_HOLD
## Host: how long the results board stays before everyone returns to the lobby (a host option).
var results_hold := RESULTS_HOLD
## Host: GameMode.late_join_state() for a drop-in (MatchFlow sets it).
var late_state_provider := Callable()
## Host: a fixed seed for the next launch (--seed); 0 = rolled from the clock.
var fixed_seed := 0

var state := LOBBY
var countdown_at := -1.0
## The current match's launch params (every machine).
var launch: Dictionary = {}
var started := false
var start_at := 0.0
## The last finished match's results (every machine; also sent to joiners).
var last_results: Dictionary = {}
## Host: peer -> checksum reported for this launch.
var sums: Dictionary = {}
## Host: the checksum every member must match (the host's own).
var host_sum := ""

var _phase_until := 0.0
var _launch_rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_launch_rng.seed = Time.get_ticks_usec()


func _session() -> NetSession:
	return get_parent() as NetSession


func reset() -> void:
	state = LOBBY
	countdown_at = -1.0
	launch = {}
	started = false
	start_at = 0.0
	last_results = {}
	sums.clear()
	host_sum = ""
	_phase_until = 0.0


## How long the results board stays up: the host's lobby option "results_hold" when set, else results_hold.
func hold() -> float:
	var s := _session()
	return float(s.opts.get("results_hold", results_hold)) if s != null else results_hold


func lobby_state() -> String:
	return {LOBBY: "lobby", COUNTDOWN: "lobby", LOADING: "loading", RESULTS: "results"}.get(state, "match")


func in_match() -> bool:
	return state == LOADING or state == PLAYING or state == OUTCOME


## Replicated in every sys.roster.
func snapshot() -> Dictionary:
	return {"state": state, "countdown_at": countdown_at}


func apply_snapshot(d: Dictionary) -> void:
	if d.is_empty():
		return
	var s := str(d.get("state", state))
	var at := float(d.get("countdown_at", -1.0))
	if at != countdown_at:
		countdown_at = at
		countdown_changed.emit(at)
	_set_state(s)


# --- Host API ---------------------------------------------------------------------------------------------------

## Every human is ready (the host's own flag included; solo: always).
func all_ready() -> bool:
	var s := _session()
	if s.is_solo():
		return true
	for p: int in s.members:
		if not bool(s.members[p].get("ready", false)):
			return false
	return true


## Host: start the 3 s countdown. `force` skips the ready check (the long press).
func start_countdown(force: bool = false) -> bool:
	var s := _session()
	if not s.is_host() or state != LOBBY or (not force and not all_ready()):
		return false
	countdown_at = s.host_time() + COUNTDOWN_SEC
	_set_state(COUNTDOWN)
	countdown_changed.emit(countdown_at)
	s.broadcast_roster()
	return true


func cancel_countdown() -> void:
	var s := _session()
	if not s.is_host() or state != COUNTDOWN:
		return
	countdown_at = -1.0
	_set_state(LOBBY)
	countdown_changed.emit(countdown_at)
	s.broadcast_roster()


## Host: launch now (the countdown reached zero, or a rematch from the results board).
func launch_match() -> void:
	var s := _session()
	if not s.is_host():
		return
	var seed_ := fixed_seed if fixed_seed != 0 else (_launch_rng.randi() & 0x7FFFFFFF) | 1
	countdown_at = -1.0
	s.broadcast("match.launch", {"seed": seed_, "mode": str(s.opts.get("mode", "")), "opts": s.opts,
		"seats": s.seats.to_array(), "start_t": s.host_time() + LAUNCH_LEAD})
	s.broadcast_roster()


func rematch() -> bool:
	if not _session().is_host() or state != RESULTS:
		return false
	launch_match()
	return true


## Host: the game says the match is over. `results` is GameMode.results().
func end_match(reason: String, results: Dictionary) -> void:
	var s := _session()
	if not s.is_host() or state != PLAYING:
		return
	var r := results.duplicate(true)
	r["seats"] = s.seats.to_array()
	r["names"] = {}
	for e: Dictionary in s.roster():
		(r["names"] as Dictionary)[e["seat"]] = e["name"]
	s.broadcast("match.end", {"reason": reason, "results": r})
	s.broadcast_roster()


# --- Every machine ----------------------------------------------------------------------------------------------

## This machine built the match: tell the host its checksum (the host's own goes straight in).
func report_ready(sum: String, ms: int) -> void:
	_session().send_to_host("match.ready", {"sum": sum, "ms": ms})


## A client leaves the results board early (its lobby row shows "in lobby"); the host's board stays until the hold ends.
func go_back() -> void:
	_session().send_to_host("match.back", {})


func on_event(from: int, kind: String, data: Dictionary, _stamp: float) -> void:
	var s := _session()
	if s.hosting and from != 1:
		match kind:
			"match.ready": _host_ready(from, data)
			"match.back": _host_back(from)
		return
	match kind:
		"match.ready":
			if s.hosting:
				_host_ready(from, data)
		"match.back":
			if s.hosting:
				_host_back(from)
		"match.launch":
			launch = data.duplicate(true)
			started = false
			sums.clear()
			host_sum = ""
			_set_state(LOADING)
			var p := launch.duplicate(true)
			p["late"] = false
			launched.emit(p)
		"match.wait":
			barrier_changed.emit(data.get("ready", []))
		"match.go":
			started = true
			start_at = float(data.get("start_at", s.host_time()))
			_set_state(PLAYING)
			went.emit(start_at)
		"match.seat":
			if not s.hosting:
				var seat := int(data["seat"])
				s.seats.seats[seat]["owner"] = int(data["owner"])
				s.seats.seats[seat]["epoch"] = int(data["epoch"])
			seat_changed.emit(int(data["seat"]), int(data["owner"]), int(data["epoch"]))
		"match.join":
			if int(data.get("started", 0)) == 1 and not started:
				started = true
				start_at = float(data.get("start_at", s.host_time()))
			joined_match.emit(int(data["seat"]), int(data["epoch"]), data.get("late_state", {}))
		"match.end":
			last_results = (data.get("results", {}) as Dictionary).duplicate(true)
			_phase_until = s.host_time() + outcome_hold
			_set_state(OUTCOME)
			ended.emit(str(data.get("reason", "")), last_results)
		"match.note":
			s.note.emit(str(data.get("text", "")))
		"match.results":
			last_results = (data.get("results", {}) as Dictionary).duplicate(true)


# --- Host internals ---------------------------------------------------------------------------------------------

## A new member: seat it now? (Not during a match: it gets its seat after its checksum matches.)
func seat_on_join() -> bool:
	return not in_match()


func welcome_data() -> Dictionary:
	var s := _session()
	return {"state": state, "launch": launch if in_match() else {}, "started": started, "start_at": start_at,
		"last_results": last_results, "now": s.host_time()}


func on_member_joined(_peer: int) -> void:
	if state == COUNTDOWN:
		cancel_countdown()   # the joiner isn't ready yet


func on_member_left(peer: int, seat: int) -> void:
	var s := _session()
	sums.erase(peer)
	if state == COUNTDOWN:
		cancel_countdown()
	if seat >= 0:
		s.seats.note_holder(seat, NetSeats.bot_name(seat), true, s.host_time() - start_at)
		s.broadcast("match.seat", {"seat": seat, "owner": 0, "epoch": s.seats.epoch(seat)})
	if state == LOADING:
		_check_barrier()


## The joiner's side of the welcome: in a match, build it too (drop-in); otherwise just follow the state.
func on_welcome(d: Dictionary) -> void:
	last_results = (d.get("last_results", {}) as Dictionary).duplicate(true)
	var l: Dictionary = d.get("launch", {})
	if l.is_empty():
		return
	launch = l.duplicate(true)
	started = bool(d.get("started", false))
	start_at = float(d.get("start_at", 0.0))
	var p := launch.duplicate(true)
	p["late"] = true
	launched.emit(p)


func _host_ready(from: int, data: Dictionary) -> void:
	var s := _session()
	if not in_match() or not s.members.has(from):
		return
	var sum := str(data.get("sum", ""))
	if from == 1:
		host_sum = sum
	elif host_sum != "" and sum != host_sum:
		s.telemetry_note("desync: peer %d sum %s, host %s" % [from, sum, host_sum])
		_kick_raw(from, DESYNC)
		return
	sums[from] = sum
	if s.seats.seat_of(from) < 0:
		_seat_joiner(from)
	if state == LOADING:
		_check_barrier()


## A drop-in's checksum matched: it takes the lowest bot seat in place.
func _seat_joiner(peer: int) -> void:
	var s := _session()
	var seat := s.seats.take(peer)
	if seat < 0:
		_kick_raw(peer, NetSession.FULL)
		return
	var name_ := str(s.member(peer).get("name", "?"))
	s.seats.note_holder(seat, name_, false, s.host_time() - start_at)
	s.broadcast("match.seat", {"seat": seat, "owner": peer, "epoch": s.seats.epoch(seat)})
	var late: Dictionary = late_state_provider.call() if late_state_provider.is_valid() and started else {}
	s.send_event(peer, "match.join", {"seat": seat, "epoch": s.seats.epoch(seat), "late_state": late,
		"started": 1 if started else 0, "start_at": start_at})
	if state == OUTCOME and not last_results.is_empty():
		s.send_event(peer, "match.results", {"results": last_results})
	s.broadcast_roster()
	s.note.emit("%s took over from %s" % [name_, NetSeats.bot_name(seat)])


func _kick_raw(peer: int, reason: String) -> void:
	var s := _session()
	s.telemetry_note("kicked peer %d: %s" % [peer, reason])
	s._refuse(peer, reason)
	s._drop(peer, "was sent out (%s)" % reason)


func _host_back(from: int) -> void:
	var s := _session()
	if s.members.has(from):
		s.members[from]["in_lobby"] = true
		s.broadcast_roster()


func _check_barrier() -> void:
	var s := _session()
	if host_sum == "":
		return
	var ready := []
	for p: int in s.members:
		if sums.has(p):
			ready.append(p)
	s.broadcast("match.wait", {"ready": ready})
	if ready.size() < s.members.size():
		return
	s.seats.clear_history()
	for e: Dictionary in s.roster():
		s.seats.note_holder(int(e["seat"]), str(e["name"]), bool(e["bot"]), 0.0)
	s.broadcast("match.go", {"start_at": s.host_time() + GO_LEAD})
	s.broadcast_roster()


func _process(_delta: float) -> void:
	var s := _session()
	if s == null or not s.is_host():
		return
	var now := s.host_time()
	match state:
		COUNTDOWN:
			if now >= countdown_at:
				launch_match()
		LOADING:
			var limit := float(launch.get("start_t", now)) + load_timeout
			if now > limit:
				for p: int in s.members.keys():
					if not sums.has(p) and p != 1:
						_kick_raw(p, LOAD_SLOW)
				_check_barrier()
		OUTCOME:
			if now >= _phase_until:
				_phase_until = now + hold()
				_set_state(RESULTS)
				s.broadcast_roster()
		RESULTS:
			if now >= _phase_until:
				for p: int in s.members:
					s.members[p]["ready"] = false
					s.members[p]["in_lobby"] = false
				launch = {}
				started = false
				_set_state(LOBBY)
				s.broadcast_roster()


func _set_state(st: String) -> void:
	if st == state:
		return
	state = st
	if st == LOBBY:
		launch = {}
		started = false
	print("[Flow] state %s" % st)
	state_changed.emit(st)
