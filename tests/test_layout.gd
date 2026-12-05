extends TestCase
## Every screen fits the window at 16:9, 16:10, 4:3 and 21:9 (docs/SPEC.md 9.1; babamech LayoutCheck): it fills the
## screen, nothing has a broken size, and every visible button is on screen and not clipped away. Headless still lays
## Controls out against the root viewport, so these rects are real. The cases are UiFixture.CASES (a new screen added
## there is checked here, in test_focus and in test_visual).

const REALTIME := true
const TEST_TIMEOUT := 120
const SIZES := [Vector2i(1600, 900), Vector2i(1440, 900), Vector2i(1200, 900), Vector2i(2100, 900)]
const NAMES := ["16:9", "16:10", "4:3", "21:9"]
## Cases whose screen is an overlay drawn over the match (not a full opaque screen): checked for buttons only.
const NOT_FULL := ["hud"]


func setup() -> void:
	use_wall_clock(110.0)
	var fx := UiFixture.new(self)
	var lc := LayoutCheck.new(self)
	for i in SIZES.size():
		get_tree().root.size = SIZES[i]
		for case: String in UiFixture.CASES:
			var s: Control = await fx.mount(case)
			var what := "%s @ %s" % [case, NAMES[i]]
			if not check(s != null, "%s mounted" % what):
				continue
			if not NOT_FULL.has(case):
				lc.fills_screen(s, what)
			lc.all_controls_sane(s, what)
			lc.buttons_on_screen(s, what, _scrolled(s))
	get_tree().root.size = SIZES[0]
	fx.cleanup()
	await frames(2)
	finish()


## Buttons inside a ScrollContainer may legitimately be scrolled out of view (long lists): skip those.
func _scrolled(root: Node) -> Array:
	var out := []
	for sc in root.find_children("*", "ScrollContainer", true, false):
		for b in (sc as Node).find_children("*", "BaseButton", true, false):
			var r := (b as Control).get_global_rect()
			if not (sc as Control).get_global_rect().encloses(r):
				out.append(b)
	return out
