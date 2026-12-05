class_name NetTest
extends TestCase
## Base for MULTI-PROCESS net tests (ported from babamech 0d27844 `net_test.gd`; docs/networking.md 7). A
## tests/test_net_*.gd that extends this and declares `const PEERS := N` is run by test_runner.ps1 as N headless Godot
## processes over ENet on localhost: one host and N-1 clients (Session is an autoload, so two machines can't share a
## process). `const LINKS := ["off", "coast"]` (the default) runs the whole test once per link preset.
##
## The runner passes (after `--`): --run-test X --net-role host|client --net-index i --net-port P --net-peers N --net-link L
##
## THE HOST IS THE JUDGE. Clients send what they saw with report(key, value); the host waits for them (wait_reports) and
## asserts. A client's failed checks are forwarded to the host. Override run_host() and run_client(); when run_host()
## returns the host prints the PASS marker and quits (saying bye). A client, after run_client(), says done and waits for
## the session to end, checks the reason (expect_end, default HOST_ENDED) and exits. The runner fails the test unless
## EVERY process exits 0, the host printed the marker and no log has a bad line.
##
## Real time, not lockstep: the runner starts net processes with --max-fps 60, and every wait here is on the wall clock.

const ROLE_HOST := "host"

var role := ROLE_HOST
var index := 0
var port := 0
var peers := 1
var link := "off"
var net_timeout := 60.0
var expect_end := NetSession.HOST_ENDED

var reports: Dictionary = {}
var done_peers: Array[int] = []
var ended := false
var ended_reason := ""
var commands: Array = []

var _t0_usec := 0


func setup() -> void:
	_t0_usec = Time.get_ticks_usec()
	var args := OS.get_cmdline_user_args()
	role = Boot.arg_value(args, "--net-role") if Boot.arg_value(args, "--net-role") != "" else ROLE_HOST
	index = int(Boot.arg_value(args, "--net-index")) if role != ROLE_HOST else 0
	port = int(Boot.arg_value(args, "--net-port")) if Boot.arg_value(args, "--net-port").is_valid_int() else 28400
	peers = int(Boot.arg_value(args, "--net-peers")) if Boot.arg_value(args, "--net-peers").is_valid_int() else 2
	link = Boot.arg_value(args, "--net-link") if Boot.arg_value(args, "--net-link") != "" else "off"
	Engine.max_fps = 60
	_timer.stop()   # the TestCase timer runs on game time; a net test watches the wall clock (_process)
	print("[NetTest] %s %s index %d, port %d, %d processes, link %s" % [name, role, index, port, peers, link])
	Session.telemetry_dir = "user://test_net/%s_%s_%s%d" % [name, link, role, index]
	Session.player_name = "host" if is_host() else "c%d" % index
	Session.player_color = index
	Session.event_received.connect(_on_event)
	Session.session_ended.connect(func(reason: String) -> void:
		ended = true
		ended_reason = reason)
	before_session()
	if is_host():
		if not check(Session.host_enet(port), "the host opens port %d" % port):
			finish()
			return
		Session.set_link(link)
		await run_host()
		finish()
		return
	await run_client()
	if not Session.online():
		finish()
		return
	Session.send_to_host("probe.done", {})
	check(await until(func() -> bool: return ended, 20.0), "the session ends after the test (the host leaves)")
	eq(ended_reason, expect_end, "the session ended for the expected reason")
	await after_end()
	finish()


func _process(_delta: float) -> void:
	if _t0_usec > 0 and wall() > net_timeout:
		_t0_usec = 0
		_fail("timed out after %.0f s (wall clock)" % net_timeout)
		finish()


## Override: set things up before the session opens (register a mode, shorten timeouts).
func before_session() -> void:
	pass


func run_host() -> void:
	pass


func run_client() -> void:
	pass


func after_end() -> void:
	pass


func is_host() -> bool:
	return role == ROLE_HOST


func wall() -> float:
	return float(Time.get_ticks_usec() - _t0_usec) / 1e6


## Wait (frame by frame) until cond() is true; false after timeout_s seconds of wall time.
func until(cond: Callable, timeout_s: float) -> bool:
	var end := Time.get_ticks_usec() + int(timeout_s * 1e6)
	while not bool(cond.call()):
		if Time.get_ticks_usec() > end:
			return false
		await get_tree().process_frame
	return true


func sleep(seconds: float) -> void:
	await until(func() -> bool: return false, seconds)


# --- Client side ------------------------------------------------------------------------------------------------

## Join the host (retrying while it is still starting). "" when welcomed, else the reason it ended.
func connect_client(attempts: int = 6) -> String:
	await sleep(0.15 * index)
	for i in attempts:
		ended = false
		ended_reason = ""
		if not Session.join_enet("127.0.0.1", port):
			return Session.last_reason
		await until(func() -> bool: return Session.online() or ended, 15.0)
		if Session.online():
			return ""
		if ended_reason != NetSession.CONNECT_FAILED:
			return ended_reason
		await sleep(0.5)
	return ended_reason


func report(key: String, value: Variant) -> void:
	Session.send_to_host("probe.report", {"key": key, "value": value})


func wait_command(timeout_s: float = 20.0) -> Dictionary:
	await until(func() -> bool: return not commands.is_empty() or ended, timeout_s)
	return commands.pop_front() if not commands.is_empty() else {}


func _fail(msg: String) -> void:
	super._fail(msg)
	if not is_host() and Session.online():
		Session.send_to_host("probe.fail", {"msg": msg})


# --- Host side --------------------------------------------------------------------------------------------------

## The number of clients this run starts.
func clients() -> int:
	return peers - 1


func wait_reports(key: String, count: int, timeout_s: float = 20.0) -> bool:
	return await until(func() -> bool: return peers_with(key).size() >= count, timeout_s)


func wait_done(count: int, timeout_s: float = 20.0) -> bool:
	return await until(func() -> bool: return done_peers.size() >= count, timeout_s)


## Wait until `count` members (the host included) are in the session.
func wait_members(count: int, timeout_s: float = 20.0) -> bool:
	return await until(func() -> bool: return Session.members.size() >= count, timeout_s)


func peers_with(key: String) -> Array[int]:
	var out: Array[int] = []
	for p: int in reports:
		if (reports[p] as Dictionary).has(key):
			out.append(p)
	return out


func reported(peer: int, key: String) -> Variant:
	return (reports.get(peer, {}) as Dictionary).get(key)


func command(peer: int, cmd: String, data: Dictionary = {}) -> void:
	var d := data.duplicate()
	d["cmd"] = cmd
	Session.send_event(peer, "probe.cmd", d)


func command_all(cmd: String, data: Dictionary = {}) -> void:
	for p: int in Session.members:
		if p != 1:
			command(p, cmd, data)


## The roster as one comparable string: seat:peer:name, by seat.
static func roster_signature() -> String:
	var parts: PackedStringArray = []
	for e: Dictionary in Session.roster():
		parts.append("%d:%d:%s" % [int(e["seat"]), int(e["peer"]), str(e["name"])])
	return ";".join(parts)


func _on_event(from: int, kind: String, data: Dictionary, _stamp: float) -> void:
	match kind:
		"probe.report":
			if not reports.has(from):
				reports[from] = {}
			(reports[from] as Dictionary)[str(data["key"])] = data["value"]
		"probe.fail":
			super._fail("client peer %d: %s" % [from, str(data.get("msg", ""))])
		"probe.done":
			if not done_peers.has(from):
				done_peers.append(from)
		"probe.cmd":
			commands.append(data)
