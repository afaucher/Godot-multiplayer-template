class_name HudShell
extends Control
## The template's HUD over the match (docs/SPEC.md 2.5): the scoreboard strip (seat colour, name, score), the match clock
## and the outcome banner. Toasts, key hints and the net stats are the router's overlays. Draws what HudModel says;
## never takes focus or blocks the mouse.

var screens: Screens = null
var strip: HBoxContainer
var clock_label: Label
var banner: Label
var model: Dictionary = {}
var _t := 0.0


func _ready() -> void:
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	strip = UiKit.hbox(18)
	strip.name = "Strip"
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(strip)
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 12)
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	clock_label = UiKit.label("0:00", UiKit.FONT_HEAD)
	clock_label.name = "Clock"
	add_child(clock_label)
	clock_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	clock_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	banner = UiKit.label("", 64, Palette.ACCENT)
	banner.name = "Banner"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 10)
	add_child(banner)
	banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	refresh()


func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = 0.1
		refresh()


func refresh() -> void:
	if strip == null or not Session.online():
		return
	var mode := Flow.mode
	var pub := mode.public_state() if mode != null else {}
	var line := mode.hud_scoreline(pub) if mode != null else []
	var roster := Session.roster()
	var elapsed := maxf(Session.host_time() - Session.match_net.start_at, 0.0)
	model = HudModel.build(roster, Palette.seat_colors(roster), line, pub, Session.match_net.state, elapsed,
		Session.match_net.last_results, Net.my_seat() if not Session.is_solo() else 0)
	_draw_strip()
	clock_label.text = str(model["clock"])
	banner.text = str(model["banner"])


func _draw_strip() -> void:
	var seats: Array = model["seats"]
	while strip.get_child_count() < seats.size():
		var p := UiKit.panel("Seat%d" % strip.get_child_count())
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var h := UiKit.hbox(8)
		h.add_child(UiKit.swatch(Color.WHITE, 16))
		h.add_child(UiKit.label(""))
		h.add_child(UiKit.label("", UiKit.FONT_HEAD, Palette.ACCENT))
		p.add_child(h)
		strip.add_child(p)
	for i in seats.size():
		var s: Dictionary = seats[i]
		var h := strip.get_child(i).get_child(0)
		(h.get_child(0) as ColorRect).color = s["color"]
		(h.get_child(1) as Label).text = str(s["name"]) + (" (you)" if bool(s["me"]) else "")
		(h.get_child(2) as Label).text = str(s["value"])
