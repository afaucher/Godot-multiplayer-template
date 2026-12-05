class_name CrewAuto
extends Node
## Hands-off sessions from the command line (babamech CrewAuto; docs/SPEC.md 9.3): `run.ps1 -Crew N` windows and
## tests/test_flow_loop.gd drive the real game with these flags instead of clicks. It only calls what the menus call
## (Session, NetMatch), so a loop that works here works with the UI.
##   --solo, --net-host, --net-join <ip[:port]>, --net-port <n>, --net-name <name>, --net-link <preset>, --mode <id>,
##   --opts <key=value,...>, --seed <n>, --auto-launch <n>, --auto-relaunch, --auto-quit, --auto-play
## --auto-play drives this machine's own seat with the mode's bot behaviour, if the mode has an `autopilot` var (Rally
## does), so a hands-off match also ends when the humans' seats would otherwise stand still.

const FLAGS := ["--solo", "--net-host", "--net-join", "--auto-launch", "--auto-quit", "--auto-relaunch", "--auto-play"]

var solo := false
var host := false
var join := ""
var port := NetSession.DEFAULT_PORT
var player := ""
var link := ""
var mode := ""
## Match options the host sets, e.g. `--opts points=3,ball_speed=fast` (ints and floats are parsed).
var opts: Dictionary = {}
var seed_value := 0
var launch_at := 0
var relaunch := false
var quit_after := false
var auto_play := false
## Matches that reached the results board in this process.
var matches := 0

var _launched := false
var _was_online := false


static func wanted(args: PackedStringArray) -> bool:
	for f: String in FLAGS:
		if args.has(f):
			return true
	return false


func configure(args: PackedStringArray) -> void:
	solo = args.has("--solo")
	host = args.has("--net-host")
	join = Boot.arg_value(args, "--net-join")
	var p := Boot.arg_value(args, "--net-port")
	if p.is_valid_int():
		port = int(p)
	player = Boot.arg_value(args, "--net-name")
	link = Boot.arg_value(args, "--net-link")
	mode = Boot.arg_value(args, "--mode")
	opts = parse_opts(Boot.arg_value(args, "--opts"))
	var sd := Boot.arg_value(args, "--seed")
	seed_value = int(sd) if sd.is_valid_int() else 0
	var n := Boot.arg_value(args, "--auto-launch")
	launch_at = int(n) if n.is_valid_int() else 0
	relaunch = args.has("--auto-relaunch")
	quit_after = args.has("--auto-quit")
	auto_play = args.has("--auto-play")


static func parse_opts(text: String) -> Dictionary:
	var out := {}
	for pair in text.split(",", false):
		var kv := pair.split("=", true, 1)
		if kv.size() != 2 or kv[0].strip_edges() == "":
			continue
		var v := kv[1].strip_edges()
		out[kv[0].strip_edges()] = int(v) if v.is_valid_int() else (float(v) if v.is_valid_float() else v)
	return out


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if player != "":
		Session.set_profile(player, Session.player_color)
	if link != "":
		Session.link_preset = link
	if seed_value != 0:
		Session.match_net.fixed_seed = seed_value
	if mode != "" and not ModeRegistry.has(mode):
		printerr("[Auto] --mode %s is not a registered mode (%s): the lobby keeps %s" % [mode, ", ".join(ModeRegistry.ids()), ModeRegistry.default_id()])
		mode = ""
	if auto_play:
		Flow.match_built.connect(func(_root: Node) -> void:
			if Flow.mode != null and "autopilot" in Flow.mode:
				Flow.mode.set("autopilot", true))
	Session.match_net.state_changed.connect(_on_state)
	Session.session_ended.connect(_on_ended)
	Session.session_started.connect(func(as_host: bool) -> void:
		_was_online = true
		if as_host and (mode != "" or not opts.is_empty()):
			var o := opts.duplicate()
			o["mode"] = mode if mode != "" else str(Session.opts.get("mode", ModeRegistry.default_id()))
			Session.set_opts(MatchOptionsPanel.complete(o)))
	if solo:
		Session.start_solo.call_deferred()
	elif host:
		Session.host_enet.call_deferred(port)
	elif join != "":
		var a := MainMenu.parse_address(join)
		if not join.contains(":"):
			a[1] = port
		Session.join_enet.call_deferred(str(a[0]), int(a[1]))
	print("[Auto] %s" % ("solo" if solo else ("host :%d" % port if host else "join %s" % join)))


func _process(_delta: float) -> void:
	if not Session.online():
		return
	var m := Session.match_net
	if Session.is_host() and launch_at > 0 and not _launched and m.state == NetMatch.LOBBY:
		if Session.members.size() >= launch_at:
			_launched = true
			print("[Auto] launching with %d players" % Session.members.size())
			m.start_countdown(true)
	elif not Session.is_host() and m.state == NetMatch.LOBBY and not bool(Session.member(Session.local_id()).get("ready", false)) \
			and Session.member(Session.local_id()).size() > 0:
		Session.set_ready(true)


func _on_state(st: String) -> void:
	if st == NetMatch.RESULTS:
		matches += 1
		print("[Auto] results (%d)" % matches)
		if quit_after and Session.is_host():
			_quit.call_deferred()
	elif st == NetMatch.LOBBY and relaunch:
		_launched = false


func _on_ended(reason: String) -> void:
	print("[Auto] session ended: %s" % reason)
	if quit_after and _was_online:
		_quit.call_deferred()


func _quit() -> void:
	if Session.online():
		Session.leave()
	await get_tree().create_timer(0.3).timeout
	get_tree().quit(0)
