extends TestCase
## Every screen works with a gamepad alone (docs/SPEC.md 2.3, 9.1): it names a default focus that is visible and
## focusable, and every visible enabled control can be reached from it with ui_up / ui_down / ui_left / ui_right (the
## engine's focus neighbours, as a player moving the stick would). Cases: UiFixture.CASES.

const REALTIME := true
const TEST_TIMEOUT := 90
const SIDES := [SIDE_TOP, SIDE_BOTTOM, SIDE_LEFT, SIDE_RIGHT]
## The HUD never takes focus (the match does): nothing to reach.
const NO_FOCUS := ["hud"]


func setup() -> void:
	use_wall_clock(80.0)
	var fx := UiFixture.new(self)
	for case: String in UiFixture.CASES:
		var s: Control = await fx.mount(case)
		if not check(s != null, "%s mounted" % case) or NO_FOCUS.has(case):
			continue
		var scr := s as Screen
		var start := scr.default_focus() if scr != null else null
		if not check(start != null and start.is_visible_in_tree() and start.focus_mode == Control.FOCUS_ALL,
				"%s has a visible default focus (%s)" % [case, start]):
			continue
		start.grab_focus()
		var all := UiKit.focusables(s)
		var reached := reachable(start, s)
		var missing: Array[String] = []
		for c in all:
			if not reached.has(c):
				missing.append("%s '%s'" % [c.name, (c as Button).text if c is Button else ""])
		check(missing.is_empty(), "%s: every control is reachable from %s (%d / %d; missing %s)" % [case, start.name, reached.size(), all.size(), ", ".join(missing.slice(0, 6))])
	fx.cleanup()
	await frames(2)
	finish()


## Every control under `root` the focus walk reaches from `start` in the four directions (and Tab order).
static func reachable(start: Control, root: Control) -> Array[Control]:
	var seen: Array[Control] = [start]
	var queue: Array[Control] = [start]
	while not queue.is_empty():
		var c: Control = queue.pop_front()
		var next: Array[Control] = []
		for side: int in SIDES:
			next.append(c.find_valid_focus_neighbor(side as Side))
		next.append(c.find_next_valid_focus())
		next.append(c.find_prev_valid_focus())
		for n in next:
			if n != null and not seen.has(n) and root.is_ancestor_of(n):
				seen.append(n)
				queue.append(n)
	return seen
