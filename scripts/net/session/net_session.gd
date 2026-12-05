class_name NetSession
extends Node
## The `Session` autoload: transports (offline solo, ENet, Steam), the handshake, the member list and the four seats,
## lobby options and ready flags, refusals and kicks, leave / bye / linger, silence watchdogs, the shared clock, the
## link simulator and telemetry (docs/SPEC.md 5.4; docs/networking.md). Written for the template against babamech
## 0d27844 `net_session.gd` (behaviour reference: timeouts, linger on quit, ENet tuning, ghost lobbies), with every
## game-specific branch left out. The match lifecycle is the child "Match" (NetMatch); owned-actor streams are the
## child "Stream" (NetStream). Nothing outside scripts/net/ touches the transport: ask Session or the Net facade.
##
## SOLO is a session too: no transport, this machine hosts as peer 1, and every message to "everyone" or "the host"
## is delivered locally. So the lobby, barrier and results run the same code offline and online.
##
## Message routing (`_dispatch`): "sys.*" and "lobby.*" are handled here, "match.*" by NetMatch, anything else is a game
## or test event and goes out on `event_received`. `broadcast()` (host) and `send_to_host()` deliver to this machine
## too when it is the receiver, so game code never special-cases the host.

signal session_started(as_host: bool)
signal session_ended(reason: String)
signal roster_changed()
signal opts_changed()
signal status_changed(text: String)
## A member joined or left: a line for the HUD toast and telemetry ("Ava joined", "Ava left: a bot took over").
signal note(text: String)
signal event_received(from: int, kind: String, data: Dictionary, stamp: float)
signal packet_received(from: int, type: int, seq: int, stamp_ms: int, payload: PackedByteArray)
signal invite_received(lobby_id: int, inviter: String)
signal lobbies_listed(lobbies: Array)
signal link_changed(preset: String)

enum Transport { NONE, SOLO, ENET, STEAM }
enum Phase { OFFLINE, OPENING, CONNECTING, HELLO, ONLINE }

## Bump whenever any message changes (lobbies and the handshake pair on it).
const PROTOCOL := 1
const MAX_SEATS := NetSeats.MAX_SEATS
const DEFAULT_PORT := 24600
const OPEN_TIMEOUT := 12.0
const CONNECT_TIMEOUT := 10.0
const HELLO_TIMEOUT := 10.0
const HOST_SILENCE := 6.0
const CLIENT_SILENCE := 10.0
const REFUSE_GRACE := 1.0
const BYE_LINGER := 1.5
const STALL_GRACE := 0.5
const RTT_REPORT := 2.0
const ENET_TIMEOUT_LIMIT := 32
const ENET_TIMEOUT_MIN_MS := 30000
const ENET_TIMEOUT_MAX_MS := 60000

const FULL := SteamLobby.FULL
const DIFFERENT_BUILD := "Different build"
const DIFFERENT_PROTOCOL := "Different protocol"
const KICKED := "Kicked by host: "
const HOST_ENDED := "The host ended the session"
const HOST_LEFT := "Lost the host (connection closed)"
const HOST_SILENT := "Lost the host (no answer)"
const YOU_LEFT := "You left the game"
const CONNECT_FAILED := "Couldn't reach the lobby"
const NO_ANSWER := "The lobby never answered"
const NO_LOBBIES := "No lobbies open right now"
const STEAM_OFF := "Steam not running"

var wire: NetWire
var lobby: SteamLobby
var match_net: NetMatch
var stream: NetStream
var clock := NetClock.new()
var seats := NetSeats.new()
var telemetry: NetTelemetry = null
var telemetry_enabled := true
var telemetry_dir := NetTelemetry.DIR

var transport := Transport.NONE
var phase := Phase.OFFLINE
var hosting := false
## peer -> {peer, name, color, steam_id, ready, in_lobby, rtt}
var members: Dictionary = {}
## Host-chosen match options (GameMode.options_schema values plus "mode"), replicated in lobby.opts and the welcome.
var opts: Dictionary = {}
var link_preset := "off"
var last_reason := ""
## The latest progress line while opening or joining ("Creating a lobby...") for the Busy screen.
var status_text := ""
## The last session ended because this player left (leave()), not because of the host or the network: the menu shows
## no reason for it.
var left_by_choice := false
## This machine's profile (Settings > Profile; --net-name overrides the name).
var player_name := ""
var player_color := 0
## The build stamp sent in the handshake and lobby data (BuildVersion.text(); the app sets it at boot).
var build := ""
## "friends" / "public" / "invite" for host_steam().
var lobby_type := "friends"
## An overlay invite waiting for the menu to answer: {lobby, inviter}.
var pending_invite: Dictionary = {}
## Host: joiners refused or sent out this session (tests and telemetry).
var refusals := 0

var _pending: Dictionary = {}      ## host: peer -> usec connected, no hello yet
var _refused: Dictionary = {}      ## host: peer -> usec told why; disconnected after REFUSE_GRACE
var _last_heard: Dictionary = {}
var _solo_paused_usec := 0
var _enet_port := DEFAULT_PORT
var _enet_address := ""
var _deadline_usec := 0
var _find_first := false
var _browsing := false
var _linger_peer: MultiplayerPeer = null
var _linger_until_usec := 0
var _next_ping_usec := 0
var _pings_sent := 0
var _next_row_usec := 0
var _next_rtt_usec := 0
var _prev_process_usec := 0
var _last_frame_usec := 0
var _silence_ms := 0.0
var _frame_ms := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	wire = NetWire.new()
	wire.name = "Wire"
	wire.clock_source = host_time
	add_child(wire)
	lobby = SteamLobby.new()
	lobby.name = "Lobby"
	add_child(lobby)
	match_net = NetMatch.new()
	match_net.name = "Match"
	add_child(match_net)
	stream = NetStream.new()
	stream.name = "Stream"
	add_child(stream)
	wire.event_received.connect(_on_wire_event)
	wire.packet_received.connect(_on_packet)
	lobby.created.connect(_on_lobby_created)
	lobby.joined.connect(_on_lobby_joined)
	lobby.failed.connect(func(reason: String) -> void: if phase == Phase.OPENING: _end(reason))
	lobby.listed.connect(_on_lobby_listed)
	lobby.invite_accepted.connect(_on_invite)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(func() -> void: if phase != Phase.OFFLINE: _end(CONNECT_FAILED))
	multiplayer.server_disconnected.connect(func() -> void: if phase != Phase.OFFLINE: _end(HOST_LEFT if phase >= Phase.HELLO else CONNECT_FAILED))
	SteamLobby.protocol = PROTOCOL
	build = BuildVersion.text()
	SteamLobby.version = build
	if OS.get_environment("MPT_STEAM") == "off":
		SteamIdentity.use_for_tests(null)   # the test seam with no object: Steam counts as absent for this process
	var args := OS.get_cmdline_user_args()
	var link_arg := _arg(args, "--net-link")
	if link_arg != "" and not wire.link.configure(link_arg):
		push_warning("[Net] unknown --net-link %s (off, coast, rough)" % link_arg)
	link_preset = wire.link.preset
	wire.link.seed_with(OS.get_process_id())
	if _arg(args, "--net-name") != "":
		player_name = _arg(args, "--net-name")
	if get_parent() == get_tree().root:
		var watch := QuitWatch.new()
		watch.name = "SessionQuitWatch"
		watch.on_quit = _on_quitting
		get_tree().root.add_child.call_deferred(watch)


## Leaves the tree just before Session when the process quits (a later child of the root), while Wire can still send.
class QuitWatch extends Node:
	var on_quit: Callable

	func _exit_tree() -> void:
		if on_quit.is_valid():
			on_quit.call()


func _on_quitting() -> void:
	leave(HOST_ENDED if hosting else YOU_LEFT)
	if _linger_peer == null:
		return
	while _linger_peer != null and Time.get_ticks_usec() < _linger_until_usec and not multiplayer.get_peers().is_empty():
		multiplayer.poll()
		OS.delay_msec(5)
	_close_linger()


# --- Asking ----------------------------------------------------------------------------------------------------

func online() -> bool:
	return phase == Phase.ONLINE


func is_host() -> bool:
	return hosting and phase == Phase.ONLINE


func is_solo() -> bool:
	return transport == Transport.SOLO and phase == Phase.ONLINE


## True while opening, connecting or saying hello.
func busy() -> bool:
	return phase != Phase.OFFLINE and phase != Phase.ONLINE


## This machine's peer id: 1 hosting (solo too), the transport's id as a client, 0 with no session.
func local_id() -> int:
	if phase == Phase.OFFLINE:
		return 0
	if hosting:
		return 1
	return multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 0


func host_time() -> float:
	return clock.host_time(_solo_paused_usec if _solo_paused_usec > 0 else Time.get_ticks_usec())


func member(peer: int) -> Dictionary:
	return members.get(peer, {})


## A member's Steam avatar (null without Steam or until it loads; `done(texture)` runs when it arrives).
func avatar(steam_id: int, done: Callable = Callable()) -> Texture2D:
	if steam_id == 0 or not steam_available():
		return null
	return SteamAvatar.request(steam_id, done)


## The code a friend needs to join: the Steam lobby id, or this host's LAN address and port on ENet ("" offline).
func lobby_code() -> String:
	if phase != Phase.ONLINE or transport == Transport.SOLO:
		return ""
	if transport == Transport.STEAM:
		return str(lobby.lobby_id)
	if not hosting:
		return _enet_address
	for a: String in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			return "%s:%d" % [a, _enet_port]
	return "127.0.0.1:%d" % _enet_port


func steam_available() -> bool:
	return SteamIdentity.available()


func display_name() -> String:
	return player_name if player_name != "" else SteamIdentity.player_name("Player")


## Every seat with who plays it, for the lobby, HUD and results: {seat, peer, bot, name, color, ready, host, steam_id,
## rtt, in_lobby, epoch}. A bot's name is NetSeats.bot_name(seat).
func roster() -> Array:
	var out := []
	for s: Dictionary in seats.seats:
		var p := int(s["owner"])
		var m := member(p)
		out.append({"seat": s["seat"], "peer": p, "bot": p == 0, "epoch": s["epoch"],
			"name": str(m.get("name", "")) if p != 0 else NetSeats.bot_name(int(s["seat"])),
			"color": int(m.get("color", -1)) if p != 0 else -1, "ready": bool(m.get("ready", false)) or p == 0,
			"host": p == 1, "steam_id": int(m.get("steam_id", 0)), "rtt": float(m.get("rtt", 0.0)),
			"in_lobby": bool(m.get("in_lobby", false))})
	return out


## Members who don't hold a seat yet (a drop-in still loading the match).
func joining() -> Array[int]:
	var out: Array[int] = []
	for p: int in members:
		if seats.seat_of(p) < 0:
			out.append(p)
	return out


# --- Starting and leaving -------------------------------------------------------------------------------------

## A session with no transport: this machine hosts, bots fill the other seats.
func start_solo() -> bool:
	if not _can_start():
		return false
	_begin_host(OfflineMultiplayerPeer.new(), Transport.SOLO)
	return true


## Solo only: stop the shared clock (the pause menu, focus loss) and start it again where it stopped, so every
## scheduled effect (a ball's flight, the countdown, the results board) waits too. Online, nothing pauses.
func pause_solo(on: bool) -> void:
	if transport != Transport.SOLO or phase != Phase.ONLINE:
		_solo_paused_usec = 0
		return
	var now := Time.get_ticks_usec()
	if on and _solo_paused_usec == 0:
		_solo_paused_usec = now
	elif not on and _solo_paused_usec > 0:
		clock._epoch_usec += now - _solo_paused_usec
		_solo_paused_usec = 0


func solo_paused() -> bool:
	return _solo_paused_usec > 0


func host_enet(port: int = DEFAULT_PORT) -> bool:
	if not _can_start():
		return false
	var enet := ENetMultiplayerPeer.new()
	var err := enet.create_server(port, MAX_SEATS + 2)   # room to tell a 5th "Lobby is full" before dropping it
	if err != OK:
		_end("Couldn't open port %d (error %d)" % [port, err])
		return false
	_enet_port = port
	_begin_host(enet, Transport.ENET)
	return true


func join_enet(address: String, port: int = DEFAULT_PORT) -> bool:
	if not _can_start():
		return false
	var enet := ENetMultiplayerPeer.new()
	var err := enet.create_client(address, port)
	if err != OK:
		_end("%s (%s:%d, error %d)" % [CONNECT_FAILED, address, port, err])
		return false
	_set_peer(enet)
	_enet_address = "%s:%d" % [address, port]
	transport = Transport.ENET
	_set_phase(Phase.CONNECTING, CONNECT_TIMEOUT, "Calling %s:%d..." % [address, port])
	return true


func host_steam() -> bool:
	if not _can_start() or not _steam_or_end():
		return false
	transport = Transport.STEAM
	hosting = true
	_set_phase(Phase.OPENING, OPEN_TIMEOUT, "Opening a lobby...")
	return lobby.create(MAX_SEATS, lobby_type)


## Quick join: the first open lobby of this game and build with a free seat.
func join_first() -> bool:
	if not _can_start() or not _steam_or_end():
		return false
	transport = Transport.STEAM
	_find_first = true
	_set_phase(Phase.OPENING, OPEN_TIMEOUT, "Looking for an open lobby...")
	return lobby.request_list()


func join_lobby(lobby_id: int) -> bool:
	if not _can_start() or not _steam_or_end():
		return false
	transport = Transport.STEAM
	_set_phase(Phase.OPENING, OPEN_TIMEOUT, "Joining the lobby...")
	return lobby.join(lobby_id)


## The lobby browser's list (lobbies_listed). False without Steam.
func browse() -> bool:
	if not SteamIdentity.available():
		return false
	_browsing = true
	return lobby.request_list(true)


func accept_invite() -> bool:
	var lid := int(pending_invite.get("lobby", 0))
	pending_invite = {}
	if lid == 0:
		return false
	if phase != Phase.OFFLINE:
		leave()
	return join_lobby(lid)


func invite_friends() -> bool:
	return lobby.open_invite_dialog()


## Leave the session (or stop joining). The host says bye to everyone and lingers until they have read it.
func leave(reason: String = "") -> void:
	if phase == Phase.OFFLINE:
		return
	left_by_choice = true
	if reason == "":
		reason = HOST_ENDED if hosting else YOU_LEFT
	if phase == Phase.ONLINE and transport != Transport.SOLO:
		var bye := HOST_ENDED if hosting else YOU_LEFT
		if hosting:
			_to_clients("sys.bye", {"reason": bye})
		else:
			wire.send_event(1, "sys.bye", {"reason": bye})
		wire.flush()
		_end(reason, not multiplayer.get_peers().is_empty())
		return
	_end(reason)


## Host: remove a member with a reason ("Kicked by host: <reason>").
func kick(peer: int, reason: String) -> void:
	if not is_host() or peer == 1 or not members.has(peer):
		return
	_refuse(peer, KICKED + reason)
	_drop(peer, "was kicked (%s)" % reason)


# --- Sending -----------------------------------------------------------------------------------------------------

## Host: a reliable event to every member, this machine included (delivered here at once).
func broadcast(kind: String, data: Dictionary = {}) -> void:
	if not is_host():
		return
	_to_clients(kind, data)
	_dispatch(1, kind, data, host_time())


## A reliable event to the host (delivered here at once when this machine hosts).
func send_to_host(kind: String, data: Dictionary = {}) -> void:
	if phase != Phase.ONLINE:
		return
	if hosting:
		_dispatch(1, kind, data, host_time())
	else:
		wire.send_event(1, kind, data)


## A reliable event to one peer (this machine: delivered at once).
func send_event(to: int, kind: String, data: Dictionary = {}) -> void:
	if phase != Phase.ONLINE:
		return
	if to == local_id():
		_dispatch(to, kind, data, host_time())
	else:
		wire.send_event(to, kind, data)


## An unreliable, sequenced packet (NetWire.T_SNAP and up). Host: to = 0 sends to every client.
func send_packet(to: int, type: int, payload: PackedByteArray) -> int:
	if phase != Phase.ONLINE or transport == Transport.SOLO:
		return -1
	if to != 0 or not hosting:
		return wire.send_packet(to if to != 0 else 1, type, payload)
	var seq := -1
	for p: int in members:
		if p != 1:
			seq = wire.send_packet(p, type, payload)
	return seq


## Profile change (name / colour), from the lobby or settings: everyone's roster updates.
func set_profile(name_: String, color: int) -> void:
	player_name = name_
	player_color = color
	if phase == Phase.ONLINE:
		send_to_host("sys.profile", {"name": display_name(), "color": color})


func set_ready(ready: bool) -> void:
	send_to_host("lobby.ready", {"ready": ready})


## Host: change the match options (only between matches).
func set_opts(values: Dictionary) -> void:
	if not is_host():
		return
	opts = values.duplicate(true)
	broadcast("lobby.opts", {"opts": opts})
	_publish_lobby()


## Host: the simulated link for every machine (Settings > Network > Diagnostics).
func set_link(preset: String) -> bool:
	if not NetLink.PRESETS.has(preset):
		return false
	_apply_link(preset)
	if is_host():
		_to_clients("sys.link", {"preset": preset})
	return true


## Host: tell everyone the roster (members, seats, match state) after any change.
func broadcast_roster() -> void:
	if not is_host():
		return
	_to_clients("sys.roster", _roster_data())
	_publish_lobby()
	roster_changed.emit()


# --- Internals ------------------------------------------------------------------------------------------------

func _can_start() -> bool:
	if phase != Phase.OFFLINE:
		push_warning("[Net] already in a session")
		return false
	_close_linger()
	last_reason = ""
	left_by_choice = false
	return true


func _steam_or_end() -> bool:
	if SteamIdentity.available():
		return true
	_end(STEAM_OFF)
	return false


func _begin_host(peer: MultiplayerPeer, via: Transport) -> void:
	_set_peer(peer)
	transport = via
	hosting = true
	members.clear()
	seats.reset()
	refusals = 0
	clock.start_host(Time.get_ticks_usec())
	wire.reset()
	stream.clear()
	_set_phase(Phase.ONLINE, 0.0, "")
	members[1] = {"peer": 1, "name": display_name(), "color": player_color, "steam_id": SteamIdentity.steam_id(),
		"ready": false, "in_lobby": false, "rtt": 0.0}
	seats.take(1)
	match_net.reset()
	_apply_link(link_preset)
	if via != Transport.SOLO:
		_open_telemetry()
	_publish_lobby()
	_log("hosting (%s)" % Transport.keys()[via].to_lower())
	session_started.emit(true)
	roster_changed.emit()


func _set_peer(peer: MultiplayerPeer) -> void:
	var sm := multiplayer as SceneMultiplayer
	if sm != null:
		sm.server_relay = false   # clients only ever talk to the host
	multiplayer.multiplayer_peer = peer


func _set_phase(p: Phase, timeout: float, status: String) -> void:
	phase = p
	_deadline_usec = Time.get_ticks_usec() + int(timeout * 1e6) if timeout > 0.0 else 0
	if status != "":
		status_text = status
		status_changed.emit(status)


## `linger`: keep the transport open (polled, deliveries ignored) until the others close their ends or BYE_LINGER.
func _end(reason: String, linger: bool = false) -> void:
	var was := phase
	_solo_paused_usec = 0
	_log("session ended: %s (was %s)" % [reason, Phase.keys()[was]])
	var peer := multiplayer.multiplayer_peer
	if peer != null and not (peer is OfflineMultiplayerPeer):
		if linger:
			_close_linger()
			_linger_peer = peer
			_linger_until_usec = Time.get_ticks_usec() + int(BYE_LINGER * 1e6)
		else:
			_close_peer.call_deferred(peer)   # often inside the peer's own poll: freeing it there crashes
	elif peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer = null
	if transport == Transport.STEAM and SteamIdentity.steam() != null:
		NetSteamLink.apply(SteamIdentity.steam(), "off")
	lobby.leave()
	wire.reset()
	stream.clear()
	if telemetry != null:
		telemetry.close()
	telemetry = null
	phase = Phase.OFFLINE
	transport = Transport.NONE
	hosting = false
	members.clear()
	seats.reset()
	opts = {}
	_pending.clear()
	_refused.clear()
	_last_heard.clear()
	_find_first = false
	_deadline_usec = 0
	match_net.reset()
	last_reason = reason
	session_ended.emit(reason)
	roster_changed.emit()
	status_changed.emit(reason)


func _close_peer(peer: MultiplayerPeer) -> void:
	if multiplayer.multiplayer_peer == peer:
		multiplayer.multiplayer_peer = null
	peer.close()


func _close_linger() -> void:
	if _linger_peer == null:
		return
	var peer := _linger_peer
	_linger_peer = null
	_linger_until_usec = 0
	_close_peer(peer)


func _to_clients(kind: String, data: Dictionary) -> void:
	for p: int in members:
		if p != 1:
			wire.send_event(p, kind, data)


func _roster_data() -> Dictionary:
	return {"members": members.values(), "seats": seats.to_array(), "match": match_net.snapshot()}


func _apply_roster(data: Dictionary) -> void:
	members.clear()
	for m: Variant in data.get("members", []):
		members[int((m as Dictionary)["peer"])] = (m as Dictionary).duplicate()
	seats.from_array(data.get("seats", []))
	match_net.apply_snapshot(data.get("match", {}))
	roster_changed.emit()


func _apply_link(preset: String) -> void:
	link_preset = preset
	if transport == Transport.STEAM:
		NetSteamLink.apply(SteamIdentity.steam(), preset)
		wire.link.configure("off")
	else:
		wire.link.configure(preset)
	link_changed.emit(preset)


# --- Transport callbacks ----------------------------------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
	if not hosting or phase != Phase.ONLINE:
		return
	_tune_enet(id)
	_pending[id] = Time.get_ticks_usec()
	_last_heard[id] = Time.get_ticks_usec()
	wire.send_event(id, "sys.ask", {"protocol": PROTOCOL, "build": build})


func _on_peer_disconnected(id: int) -> void:
	if hosting:
		_pending.erase(id)
		_refused.erase(id)
		_last_heard.erase(id)
		if members.has(id):
			_drop(id, "left")
	elif id == 1 and phase != Phase.OFFLINE:
		_end(HOST_LEFT)


func _on_connected_to_server() -> void:
	if phase != Phase.CONNECTING:
		return
	_tune_enet(1)
	_last_heard[1] = Time.get_ticks_usec()
	_set_phase(Phase.HELLO, HELLO_TIMEOUT, "Connected. Saying hello...")


## ENet's peer timeout is widened (the session's watchdogs decide who is gone) and its throttle may not fall, so
## unreliable loss on ENet is the link simulator's alone (cast / babamech).
func _tune_enet(peer_id: int) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null:
		return
	var pp := enet.get_peer(peer_id)
	if pp != null:
		pp.throttle_configure(5000, 2, 0)
		pp.set_timeout(ENET_TIMEOUT_LIMIT, ENET_TIMEOUT_MIN_MS, ENET_TIMEOUT_MAX_MS)


func _on_lobby_created(lobby_id: int) -> void:
	if phase != Phase.OPENING or not hosting:
		return
	var peer: Object = ClassDB.instantiate("SteamMultiplayerPeer") if ClassDB.class_exists("SteamMultiplayerPeer") else null
	if peer == null:
		_end("This build has no Steam transport")
		return
	peer.set("no_nagle", true)
	NetSteamLink.apply_timeouts(SteamIdentity.steam())
	var err := int(peer.call("create_host", 0))
	if err != OK:
		_end("Steam couldn't host (error %d)" % err)
		return
	_log("Steam lobby %d open" % lobby_id)
	_begin_host(peer as MultiplayerPeer, Transport.STEAM)


func _on_lobby_joined(_lobby_id: int) -> void:
	if phase != Phase.OPENING or hosting:
		return
	var host_id := lobby.owner_id()
	var peer: Object = ClassDB.instantiate("SteamMultiplayerPeer") if ClassDB.class_exists("SteamMultiplayerPeer") else null
	if host_id == 0 or peer == null:
		_end(CONNECT_FAILED)
		return
	peer.set("no_nagle", true)
	NetSteamLink.apply_timeouts(SteamIdentity.steam())
	var err := int(peer.call("create_client", host_id, 0))
	if err != OK:
		_end("%s (Steam error %d)" % [CONNECT_FAILED, err])
		return
	_set_peer(peer as MultiplayerPeer)
	_set_phase(Phase.CONNECTING, CONNECT_TIMEOUT, "Calling the host...")


func _on_lobby_listed(ids: Array) -> void:
	var data := func(lid: int, key: String) -> String: return lobby.get_data(lid, key)
	if _browsing:
		_browsing = false
		lobbies_listed.emit(describe_lobbies(ids, data, SteamLobby.build_version()))
	if not _find_first or phase != Phase.OPENING:
		return
	_find_first = false
	var pick := pick_lobby(ids, data, SteamLobby.build_version())
	if pick == 0:
		_end(NO_LOBBIES)
		return
	lobby.join(pick)


## The lobby browser's rows: {id, name, host_name, seats_free, state, mode, joinable}. `data` is (id, key) -> value.
static func describe_lobbies(ids: Array, data: Callable, version: String) -> Array:
	var out := []
	for id: Variant in ids:
		var lid := int(id)
		if str(data.call(lid, "version")) != version or str(data.call(lid, "protocol")) != str(PROTOCOL):
			continue
		var free := int(str(data.call(lid, "seats_free")))
		out.append({"id": lid, "name": str(data.call(lid, "name")), "host_name": str(data.call(lid, "host_name")),
			"seats_free": free, "state": str(data.call(lid, "state")), "mode": str(data.call(lid, "mode")),
			"joinable": free > 0})
	return out


## Quick join's choice: the first lobby of this build and protocol with a free seat (any state: drop-in), or 0.
static func pick_lobby(ids: Array, data: Callable, version: String) -> int:
	for row: Dictionary in describe_lobbies(ids, data, version):
		if bool(row["joinable"]):
			return int(row["id"])
	return 0


func _on_invite(lobby_id: int, friend_id: int = 0) -> void:
	if lobby_id != 0 and lobby_id == lobby.lobby_id and phase != Phase.OFFLINE:
		return
	var inviter := lobby.friend_name(friend_id)
	pending_invite = {"lobby": lobby_id, "inviter": inviter}
	invite_received.emit(lobby_id, inviter)


# --- Events -------------------------------------------------------------------------------------------------------

func _on_wire_event(from: int, kind: String, data: Dictionary, stamp: float) -> void:
	if phase == Phase.OFFLINE:
		return
	_heard(from)
	if hosting and not members.has(from) and kind != "sys.hello":
		return   # only a hello from someone not yet admitted
	_dispatch(from, kind, data, stamp)


func _dispatch(from: int, kind: String, data: Dictionary, stamp: float) -> void:
	if kind.begins_with("sys.") or kind.begins_with("lobby."):
		if hosting:
			_host_sys(from, kind, data)
		else:
			_client_sys(from, kind, data)
	elif kind.begins_with("match."):
		match_net.on_event(from, kind, data, stamp)
	else:
		event_received.emit(from, kind, data, stamp)


func _host_sys(from: int, kind: String, data: Dictionary) -> void:
	match kind:
		"sys.hello":
			if not members.has(from) and _pending.has(from):
				_pending.erase(from)
				_admit(from, data)
		"sys.profile":
			if members.has(from):
				members[from]["name"] = _clean_name(str(data.get("name", "")), from)
				members[from]["color"] = int(data.get("color", 0))
				broadcast_roster()
		"sys.bye":
			if from != 1:
				_drop(from, "left")
		"sys.rtt":
			if members.has(from):
				members[from]["rtt"] = float(data.get("ms", 0.0))
				broadcast_roster()
		"lobby.ready":
			if members.has(from):
				members[from]["ready"] = bool(data.get("ready", false))
				broadcast_roster()
		"lobby.opts":
			opts_changed.emit()   # the host's own broadcast echo


func _admit(from: int, data: Dictionary) -> void:
	var name_ := _clean_name(str(data.get("name", "")), from)
	if int(data.get("protocol", -1)) != PROTOCOL:
		_refuse(from, DIFFERENT_PROTOCOL)
		return
	if str(data.get("build", "")) != build:
		_refuse(from, DIFFERENT_BUILD)
		return
	if seats.free_count() - joining().size() <= 0:
		_refuse(from, FULL)
		return
	members[from] = {"peer": from, "name": name_, "color": int(data.get("color", 0)),
		"steam_id": int(data.get("steam_id", 0)), "ready": false, "in_lobby": false, "rtt": 0.0}
	if match_net.seat_on_join():
		seats.take(from)
	_log("%s joined (peer %d, seat %d)" % [name_, from, seats.seat_of(from)])
	wire.send_event(from, "sys.welcome", {"peer": from, "roster": _roster_data(), "opts": opts, "link": link_preset,
		"match": match_net.welcome_data()})
	match_net.on_member_joined(from)
	broadcast_roster()
	_say("%s joined" % name_)


func _clean_name(n: String, peer: int) -> String:
	n = n.strip_edges().left(24)
	return n if n != "" else "Player %d" % peer


func _refuse(peer: int, reason: String) -> void:
	wire.send_event(peer, "sys.refuse", {"reason": reason})
	wire.flush()
	_refused[peer] = Time.get_ticks_usec()
	refusals += 1
	_pending.erase(peer)
	_log("refused peer %d: %s" % [peer, reason])


## Host: a member is gone (left, dropped, kicked). Its seat goes back to a bot where it is.
func _drop(peer: int, why: String) -> void:
	if not members.has(peer):
		return
	var name_ := str(members[peer]["name"])
	members.erase(peer)
	var seat := seats.release(peer)
	match_net.on_member_left(peer, seat)
	broadcast_roster()
	_say("%s %s%s" % [name_, why, ": a bot took over" if seat >= 0 else ""])


func _client_sys(_from: int, kind: String, data: Dictionary) -> void:
	match kind:
		"sys.ask":
			if phase == Phase.HELLO or phase == Phase.CONNECTING:
				wire.send_event(1, "sys.hello", {"protocol": PROTOCOL, "build": build, "name": display_name(),
					"color": player_color, "steam_id": SteamIdentity.steam_id()})
		"sys.welcome":
			if phase != Phase.HELLO:
				return
			clock.start_client(Time.get_ticks_usec())
			_pings_sent = 0
			_next_ping_usec = 0
			opts = (data.get("opts", {}) as Dictionary).duplicate(true)
			_set_phase(Phase.ONLINE, 0.0, "")
			_apply_link(str(data.get("link", "off")))
			_apply_roster(data.get("roster", {}))
			_open_telemetry()
			_log("welcomed as peer %d" % local_id())
			session_started.emit(false)
			match_net.on_welcome(data.get("match", {}))
		"sys.refuse":
			_end(str(data.get("reason", "Refused")))
		"sys.bye":
			_end(str(data.get("reason", HOST_ENDED)))
		"sys.roster":
			_apply_roster(data)
		"sys.link":
			_apply_link(str(data.get("preset", "off")))
		"lobby.opts":
			opts = (data.get("opts", {}) as Dictionary).duplicate(true)
			opts_changed.emit()


func _on_packet(from: int, type: int, seq: int, stamp_ms: int, payload: PackedByteArray) -> void:
	if phase == Phase.OFFLINE:
		return
	_heard(from)
	if phase != Phase.ONLINE:
		return
	match type:
		NetWire.T_PING:
			if hosting and members.has(from) and payload.size() >= 8:
				var out := StreamPeerBuffer.new()
				out.put_u64(payload.decode_u64(0))
				out.put_double(host_time())
				wire.send_packet(from, NetWire.T_PONG, out.data_array)
				wire.flush()
		NetWire.T_PONG:
			if not hosting and from == 1 and payload.size() >= 16:
				clock.add_sample(payload.decode_u64(0), payload.decode_double(8), Time.get_ticks_usec())
		NetWire.T_ROW:
			if hosting and telemetry != null and members.has(from):
				var row: Variant = bytes_to_var(payload)
				if row is Array:
					telemetry.note_peer_row(from, row as Array)
		_:
			if hosting and not members.has(from):
				return
			if type == NetWire.T_SNAP:
				stream.on_packet(from, stamp_ms, payload)
			packet_received.emit(from, type, seq, stamp_ms, payload)


# --- Every frame ----------------------------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if phase == Phase.OFFLINE:
		if _linger_peer != null and (Time.get_ticks_usec() >= _linger_until_usec or multiplayer.get_peers().is_empty()):
			_close_linger()
		_prev_process_usec = 0
		return
	var now := Time.get_ticks_usec()
	if _prev_process_usec > 0 and now - _prev_process_usec > int(STALL_GRACE * 1e6):
		_pause_silence(now - _prev_process_usec)
	_prev_process_usec = now
	clock.advance(now)
	if _last_frame_usec > 0:
		_frame_ms = maxf(_frame_ms, float(now - _last_frame_usec) / 1000.0)
	_last_frame_usec = now
	if _deadline_usec > 0 and now > _deadline_usec and phase != Phase.ONLINE:
		_end("Steam didn't answer" if phase == Phase.OPENING else (CONNECT_FAILED if phase == Phase.CONNECTING else NO_ANSWER))
		return
	if phase != Phase.ONLINE or transport == Transport.SOLO:
		return
	if hosting:
		_host_watch(now)
	else:
		if now - int(_last_heard.get(1, now)) > int(HOST_SILENCE * 1e6):
			_end(HOST_SILENT)
			return
		if now >= _next_ping_usec:
			var buf := StreamPeerBuffer.new()
			buf.put_u64(now)
			wire.send_packet(1, NetWire.T_PING, buf.data_array)
			wire.flush()
			_pings_sent += 1
			_next_ping_usec = now + int(NetClock.ping_interval(_pings_sent) * 1e6)
		if now >= _next_rtt_usec and clock.synced:
			_next_rtt_usec = now + int(RTT_REPORT * 1e6)
			wire.send_event(1, "sys.rtt", {"ms": snappedf(clock.rtt_ms, 1.0)})
	if telemetry != null and now >= _next_row_usec:
		_next_row_usec = now + 1000000
		_telemetry_row()


func _host_watch(now: int) -> void:
	var peer := multiplayer.multiplayer_peer
	for id: int in _pending.keys():
		if now - int(_pending[id]) > int(HELLO_TIMEOUT * 1e6):
			_pending.erase(id)
			peer.disconnect_peer(id)
	for id: int in _refused.keys():
		if now - int(_refused[id]) > int(REFUSE_GRACE * 1e6):
			_refused.erase(id)
			if multiplayer.get_peers().has(id):
				peer.disconnect_peer(id)
	for id: int in members.keys():
		if id != 1 and now - int(_last_heard.get(id, now)) > int(CLIENT_SILENCE * 1e6):
			_drop(id, "went silent")
			peer.disconnect_peer(id)


## This machine was blocked for `gap` usec (a slow load): nobody could be heard meanwhile, so every silence clock moves on.
func _pause_silence(gap: int) -> void:
	var now := Time.get_ticks_usec()
	for k: Variant in _last_heard.keys():
		_last_heard[k] = mini(now, int(_last_heard[k]) + gap)
	for k: Variant in _pending.keys():
		_pending[k] = mini(now, int(_pending[k]) + gap)
	if _deadline_usec > 0:
		_deadline_usec += gap


func _heard(from: int) -> void:
	var now := Time.get_ticks_usec()
	if phase == Phase.ONLINE and _last_heard.has(from) and members.has(from) and from != local_id():
		_silence_ms = maxf(_silence_ms, float(now - int(_last_heard[from])) / 1000.0)
	_last_heard[from] = now


func _open_telemetry() -> void:
	if not telemetry_enabled:
		return
	telemetry = NetTelemetry.new()
	telemetry.dir = telemetry_dir
	if not telemetry.open("host" if hosting else "client"):
		telemetry = null
	_next_row_usec = Time.get_ticks_usec() + 1000000
	_silence_ms = 0.0
	_frame_ms = 0.0


func _telemetry_row() -> void:
	var c := wire.take_counters()
	var arrived := int(c["packets_in"])
	var expected := arrived + maxi(int(c["gaps"]) - int(c["stale"]), 0)
	var row: Array = [
		"%.3f" % host_time(), "host" if hosting else "client", local_id(), seats.seat_of(local_id()), members.size(),
		"" if hosting else "%.1f" % clock.rtt_ms, "" if hosting else "%.1f" % clock.rtt_min_ms,
		"" if hosting else "%.1f" % clock.jitter_ms, "" if hosting else "%.2f" % clock.pending_correction_ms(),
		"%.3f" % (float(arrived) / float(expected) if expected > 0 else 1.0),
		c["bytes_out"], c["bytes_in"], c["packets_out"], c["packets_in"], c["events_out"], c["events_in"], c["gaps"],
		c["stale"], link_preset, wire.link.held(), wire.link.dropped, "%d" % roundi(_silence_ms), "%.1f" % _frame_ms,
	]
	_silence_ms = 0.0
	_frame_ms = 0.0
	telemetry.write_row(row)
	if not hosting:
		wire.send_packet(1, NetWire.T_ROW, var_to_bytes(row))


## A one-off line for the HUD toast and the telemetry notes.
func _say(text: String) -> void:
	if telemetry != null:
		telemetry.note(host_time(), text)
	note.emit(text)
	if hosting and transport != Transport.SOLO:
		_to_clients("match.note", {"text": text})


## Telemetry note only (desyncs, kicks); NetMatch uses it.
func telemetry_note(text: String) -> void:
	if telemetry != null:
		telemetry.note(host_time(), text)


func _publish_lobby() -> void:
	if transport != Transport.STEAM or not hosting:
		return
	lobby.set_data("seats_free", str(seats.free_count() - joining().size()))
	lobby.set_data("state", match_net.lobby_state())
	lobby.set_data("mode", str(opts.get("mode", "")))
	lobby.set_data("host_name", display_name())


func _log(text: String) -> void:
	print("[Net] %s %s" % ["host" if hosting else "client", text])


static func _arg(args: PackedStringArray, key: String) -> String:
	var i := args.find(key)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""
