class_name TestCase
extends Node
## Base for tests in res://tests/ (from cast / babamech). Run with:
##   .\test_runner.ps1 -TestName <name>    or    .\test_runner.ps1 -TestAll
## Override setup() (may await). Assert with check / eq / near, then call finish().
## Use _physics_process / await for frame-based tests; the timeout is a Timer, so overriding _process is fine.
## Wait on a condition (wait_until), never on a number of frames or a sleep, unless frames are what is measured.
##
## A test passes only when it exits 0 AND prints ">>> [TEST PASSED] <name> <<<" AND its output has no SCRIPT ERROR,
## Parse Error or engine ERROR: / WARNING: line (test_runner.ps1; the engine-line rule is flap's).
##
## Markers the runner reads from the source (docs/testing.md):
##   const TEST_TIMEOUT := N   wall-clock limit for a long test
##   const SERIAL := true      measures wall-clock time: runs last, alone
##   const VISUAL := true      needs real pixels: only under -Visual
##   const PEERS := N          a NetTest run as N processes (M2)

## Game seconds before the test fails. Set it in _init() or setup(): setting it while the timer runs restarts the timer
## (babamech code-audit #8). Unset, a test's `const TEST_TIMEOUT := N` is used when larger.
var timeout_sec := 60.0:
	set(v):
		timeout_sec = v
		_timeout_set = true
		if _timer != null and not _timer.is_stopped():
			_timer.start(v)
var _failures := 0
var _done := false
var _timer: Timer = null
var _timeout_set := false
var _wall_limit := 0.0
var _wall_deadline_usec := 0


func _ready() -> void:
	if not _timeout_set:
		var consts: Dictionary = get_script().get_script_constant_map() if get_script() != null else {}
		if consts.has("TEST_TIMEOUT") and float(consts["TEST_TIMEOUT"]) > timeout_sec:
			timeout_sec = float(consts["TEST_TIMEOUT"])
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = timeout_sec
	_timer.timeout.connect(func():
		_fail("timed out after %.0fs (game time)" % timeout_sec)
		finish())
	add_child(_timer)
	_timer.start()
	print("Running test: ", name)
	await setup()


## Override.
func setup() -> void:
	finish()


func check(cond: bool, msg: String = "") -> bool:
	if not cond:
		_fail("check failed: " + msg)
	return cond


func eq(a: Variant, b: Variant, msg: String = "") -> bool:
	if typeof(a) != typeof(b) or a != b:
		_fail("expected %s == %s  %s" % [var_to_str(a), var_to_str(b), msg])
		return false
	return true


func near(a: float, b: float, tol: float = 0.001, msg: String = "") -> bool:
	if absf(a - b) > tol:
		_fail("expected %f ~= %f (tol %f)  %s" % [a, b, tol, msg])
		return false
	return true


## Prints the failure (printerr, so it lands in the .err.log the runner shows) and counts it. Not push_error: the
## runner fails a test on any engine "ERROR:" line, and a failed check must read as a check, not an engine error.
func _fail(msg: String) -> void:
	_failures += 1
	printerr("ASSERT FAILED [%s]: %s" % [name, msg])


## Wait n physics frames.
func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait until `cond` returns true, checking every physics frame; false (and a failed check) after `limit` game seconds.
func wait_until(cond: Callable, limit: float, what: String) -> bool:
	var t := 0.0
	while not cond.call():
		if t > limit:
			_fail("waited %.1fs for: %s" % [limit, what])
			return false
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return true


## For single-process tests that drive the session (its clock, countdowns and timeouts are wall time, while --fixed-fps
## runs game time as fast as the machine allows): the timeout becomes `limit` seconds of WALL time. Call it first in setup().
func use_wall_clock(limit: float) -> void:
	_timer.stop()
	_wall_limit = limit
	_wall_deadline_usec = Time.get_ticks_usec() + int(limit * 1e6)
	var dog := Timer.new()
	dog.wait_time = 0.25
	dog.ignore_time_scale = true
	dog.timeout.connect(_check_wall)
	add_child(dog)
	dog.start()


func _check_wall() -> void:
	if _wall_deadline_usec > 0 and Time.get_ticks_usec() > _wall_deadline_usec:
		_wall_deadline_usec = 0
		_fail("timed out after %.0fs (wall clock)" % _wall_limit)
		finish()


## Like wait_until, on the WALL clock (see use_wall_clock).
func wait_wall(cond: Callable, limit: float, what: String) -> bool:
	var end := Time.get_ticks_usec() + int(limit * 1e6)
	while not cond.call():
		if Time.get_ticks_usec() > end:
			_fail("waited %.1fs (wall clock) for: %s" % [limit, what])
			return false
		await get_tree().process_frame
	return true


func finish() -> void:
	if _done:
		return
	_done = true
	if _failures == 0:
		print(">>> [TEST PASSED] %s <<<" % name)
		get_tree().quit(0)
	else:
		print(">>> [TEST FAILED] %s (%d failures) <<<" % [name, _failures])
		get_tree().quit(1)


