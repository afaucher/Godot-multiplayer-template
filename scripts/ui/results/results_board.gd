class_name ResultsBoard
extends Screen
## The results board (docs/SPEC.md 2.6; babamech's debrief board): the outcome banner with the mode and match length,
## the placings, and a stat grid with a column per seat headed by who held it (a seat that changed hands lists everyone:
## "Rook -> Ava 2:31"), one row per GameMode.stats_schema() stat with its leaders highlighted. Back to lobby (everyone
## returns when the board's time runs out), Rematch (host), Leave. In review mode (the lobby's "Last results") it only
## closes.

var review := false
var results: Dictionary = {}
var grid: GridContainer
var banner: Label
var timer_label: Label
var back_button: Button
var rematch_button: Button
var leave_button: Button
var leader_cells: Array = []
var _until := 0.0


func build() -> void:
	results = Session.match_net.last_results
	_until = Session.host_time() + Session.match_net.hold()
	UiKit.backdrop(self, Color(Palette.BG, 0.98))
	var outer := UiKit.vbox(14)
	outer.name = "Layout"
	UiKit.fill(self, outer, 36)
	banner = UiKit.title(HudModel.outcome_text(results, Session.roster() if Session.online() else []))
	banner.name = "Banner"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(banner)
	var mode := ModeRegistry.create(str(Session.opts.get("mode", ModeRegistry.default_id())))
	var sub := UiKit.dim("%s  -  %s" % [mode.display_name() if mode != null else "", HudModel.clock_text(float(results.get("length_s", 0.0)))])
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(sub)
	outer.add_child(_placements())
	var p := UiKit.panel("Stats")
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(p)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	p.add_child(scroll)
	grid = GridContainer.new()
	grid.name = "Grid"
	grid.columns = Session.MAX_SEATS + 1
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	_fill_grid(mode)
	timer_label = UiKit.dim("")
	timer_label.name = "Timer"
	outer.add_child(timer_label)
	var actions := UiKit.hbox(12)
	actions.name = "Actions"
	outer.add_child(actions)
	if review:
		back_button = _action(actions, "Close", func() -> void: queue_free(), "Close")
	else:
		back_button = _action(actions, "Back to lobby", func() -> void: Session.match_net.go_back(), "BackToLobby")
		rematch_button = _action(actions, "Rematch", func() -> void: Session.match_net.rematch(), "Rematch")
		rematch_button.visible = Session.is_host()
		leave_button = _action(actions, "Leave", func() -> void:
			screens.ask("Leave the game?", "Leave", "Stay", func() -> void: Session.leave()), "Leave")


func _action(parent: Control, text: String, cb: Callable, n: String) -> Button:
	var b := UiKit.button(text, cb, n)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	return b


func default_focus() -> Control:
	return back_button


func back() -> bool:
	if review:
		queue_free()
	else:
		Session.match_net.go_back()
	return true


func _names() -> Dictionary:
	return ResultsStats.by_seat(results.get("names", {}))


func _placements() -> Control:
	var h := UiKit.hbox(24)
	h.name = "Placements"
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var names := _names()
	var colors := Palette.seat_colors(Session.roster() if Session.online() else [])
	var place := 1
	for s: Variant in results.get("placements", []):
		var row := UiKit.hbox(6)
		row.add_child(UiKit.label("%d." % place, UiKit.FONT_HEAD, Palette.TEXT_DIM))
		if int(s) < colors.size():
			row.add_child(UiKit.swatch(colors[int(s)], 18))
		row.add_child(UiKit.label(str(names.get(int(s), "Seat %d" % (int(s) + 1))), UiKit.FONT_HEAD))
		h.add_child(row)
		place += 1
	return h


func _fill_grid(mode: GameMode) -> void:
	leader_cells.clear()
	grid.add_child(UiKit.label(""))
	var seats: Array = results.get("seats", [])
	var names := _names()
	for i in Session.MAX_SEATS:
		var hist: Array = (seats[i] as Dictionary).get("history", []) if i < seats.size() else []
		var head := ResultsStats.holders_text(hist)
		var l := UiKit.label(head if head != "" else str(names.get(i, "Seat %d" % (i + 1))), UiKit.FONT, Palette.seat(i))
		l.name = "Head%d" % i
		grid.add_child(l)
	var stats: Dictionary = results.get("stats", {})
	var schema: Array[Dictionary] = mode.stats_schema() if mode != null else []
	for st: Dictionary in schema:
		grid.add_child(UiKit.label(str(st["label"]), UiKit.FONT, Palette.TEXT_DIM))
		var vals := ResultsStats.by_seat(stats.get(st["id"], {}))
		var lead := ResultsStats.leaders(vals, str(st.get("better", "high")))
		for i in Session.MAX_SEATS:
			var is_lead := lead.has(i)
			var cell := UiKit.label(ResultsStats.format_value(vals.get(i), str(st.get("format", "%d"))), UiKit.FONT_HEAD,
				Palette.ACCENT if is_lead else Palette.TEXT)
			cell.name = "%s_%d" % [st["id"], i]
			grid.add_child(cell)
			if is_lead:
				leader_cells.append(cell.name)


func _process(_delta: float) -> void:
	if review or timer_label == null:
		return
	timer_label.text = "Back to the lobby in %d s" % ceili(maxf(_until - Session.host_time(), 0.0))
