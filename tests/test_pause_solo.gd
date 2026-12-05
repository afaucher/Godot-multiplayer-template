extends TestCase
## The pause menu (docs/SPEC.md 2.5): solo, opening it pauses the tree and the shared clock together, so a scheduled
## effect (the match clock, a ball's flight) resumes exactly where it stopped; closing it resumes. Online nothing pauses
## (the clock check below only holds solo). Esc opens it from the match and closes it again. Stub mode.

const REALTIME := true
const TEST_TIMEOUT := 30


func setup() -> void:
	use_wall_clock(25.0)
	var fx := UiFixture.new(self)
	await fx.mount("lobby_solo")
	var r := fx.router()
	Session.set_opts(MatchOptionsPanel.complete({"mode": "stub", "length": 30}))
	Session.match_net.start_countdown(true)
	if not await wait_wall(func() -> bool: return r.current == "match", 10.0, "the match starts"):
		finish()
		return
	var esc := InputEventAction.new()
	esc.action = "pause"
	esc.pressed = true
	Input.parse_input_event(esc)
	await wait_wall(func() -> bool: return r.pause_menu != null, 2.0, "Esc opens the pause menu")
	check(get_tree().paused, "solo: the tree pauses")
	check(Session.solo_paused(), "and the shared clock")
	var t0 := Session.host_time()
	var mode := Flow.mode as StubMode
	var a0 := float(mode.angles[1])
	await get_tree().create_timer(0.6, true, false, true).timeout
	near(Session.host_time(), t0, 0.0001, "the clock stands still while paused")
	near(float(mode.angles[1]), a0, 0.0001, "and so does the match")
	eq(r.top(), r.pause_menu, "the pause menu owns focus")
	Input.parse_input_event(esc)
	await wait_wall(func() -> bool: return r.pause_menu == null, 2.0, "Esc closes it again")
	check(not get_tree().paused, "the tree runs again")
	check(Session.host_time() - t0 < 0.3, "the clock resumes where it stopped (%.3f s later)" % (Session.host_time() - t0))
	await wait_wall(func() -> bool: return not is_equal_approx(float(mode.angles[1]), a0), 2.0, "the match moves again")
	fx.cleanup()
	await frames(2)
	finish()
