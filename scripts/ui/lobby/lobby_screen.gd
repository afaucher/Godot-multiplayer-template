class_name LobbyScreen
extends Screen
## The lobby (docs/SPEC.md 2.4): the roster on the left (always MAX_SEATS rows; a bot plays every seat no human holds),
## the match options on the right (host editable, read-only for clients), actions and a status line at the bottom.
## Start (host) is enabled when every human is ready (solo: at once); a long press force-starts. The 3 s countdown
## cancels itself when the roster changes. The router leaves this screen when the match state moves on.

const FORCE_HOLD := 1.0

var roster_box: VBoxContainer
var options: MatchOptionsPanel
var status_label: Label
var notes_label: Label
var code_label: Label
var ready_button: Button
var start_button: Button
var invite_button: Button
var copy_button: Button
var results_button: Button
var settings_button: Button
var leave_button: Button
var kick_buttons: Dictionary = {}
var _hold_from := -1.0
var _notes: Array[String] = []


func build() -> void:
	UiKit.backdrop(self)
	if Session.is_host():
		var full := MatchOptionsPanel.complete(Session.opts)
		if full != Session.opts:
			Session.set_opts(full)
		Session.match_net.results_hold = float(full.get("results_hold", NetMatch.RESULTS_HOLD))
	var outer := UiKit.vbox(16)
	outer.name = "Layout"
	UiKit.fill(self, outer, 36)
	var head := UiKit.hbox(16)
	outer.add_child(head)
	head.add_child(UiKit.title("Lobby"))
	head.add_child(UiKit.spacer())
	code_label = UiKit.label("", UiKit.FONT_SMALL, Palette.TEXT_DIM)
	code_label.name = "Code"
	head.add_child(code_label)
	copy_button = UiKit.button("Copy code", func() -> void:
		DisplayServer.clipboard_set(Session.lobby_code())
		_note("Copied the lobby code"), "CopyCode")
	head.add_child(copy_button)
	var mid := UiKit.hbox(24)
	mid.name = "Middle"
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(mid)
	var left := UiKit.panel("Roster")
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.3
	mid.add_child(left)
	roster_box = UiKit.vbox(10)
	roster_box.name = "Rows"
	left.add_child(roster_box)
	var right := UiKit.panel("Options")
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(right)
	var rv := UiKit.vbox(12)
	right.add_child(rv)
	rv.add_child(UiKit.heading("Match options"))
	options = MatchOptionsPanel.new()
	options.name = "Fields"
	options.changed.connect(_on_opts_edited)
	rv.add_child(options)
	status_label = UiKit.label("", UiKit.FONT_HEAD, Palette.ACCENT)
	status_label.name = "Status"
	outer.add_child(status_label)
	notes_label = UiKit.dim("")
	notes_label.name = "Notes"
	outer.add_child(notes_label)
	var actions := UiKit.hbox(12)
	actions.name = "Actions"
	outer.add_child(actions)
	ready_button = _action(actions, "Ready", _toggle_ready, "Ready")
	start_button = _action(actions, "Start", _start, "Start")
	start_button.button_down.connect(func() -> void: _hold_from = _now())
	start_button.button_up.connect(func() -> void: _hold_from = -1.0)
	invite_button = _action(actions, "Invite friends", func() -> void: Session.invite_friends(), "Invite")
	results_button = _action(actions, "Last results", func() -> void: screens.open_last_results(), "LastResults")
	settings_button = _action(actions, "Settings", func() -> void: screens.open_settings(), "Settings")
	leave_button = _action(actions, "Leave", func() -> void: Session.leave(), "Leave")
	Session.opts_changed.connect(refresh)
	Session.note.connect(_note)
	refresh()


func _action(parent: Control, text: String, cb: Callable, n: String) -> Button:
	var b := UiKit.button(text, cb, n)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	return b


func default_focus() -> Control:
	return start_button if Session.is_host() and not start_button.disabled else ready_button


func back() -> bool:
	screens.ask("Leave the lobby?", "Leave", "Stay", func() -> void: Session.leave())
	return true


func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func _process(_delta: float) -> void:
	if _hold_from > 0.0 and _now() - _hold_from >= FORCE_HOLD and Session.is_host():
		_hold_from = -1.0
		if Session.match_net.state == NetMatch.LOBBY:
			Session.match_net.start_countdown(true)
	if Session.match_net.state == NetMatch.COUNTDOWN:
		_update_status()


func refresh() -> void:
	if roster_box == null or not Session.online():
		return
	_fill_roster()
	options.show_opts(Session.opts, Session.is_host() and Session.match_net.state == NetMatch.LOBBY)
	var host := Session.is_host()
	var st := Session.match_net.state
	var me := Session.member(Session.local_id())
	var between := st == NetMatch.LOBBY or st == NetMatch.COUNTDOWN
	ready_button.text = "Not ready" if bool(me.get("ready", false)) else "Ready"
	ready_button.visible = not Session.is_solo()
	ready_button.disabled = not between
	start_button.visible = host
	start_button.text = "Cancel" if st == NetMatch.COUNTDOWN else "Start"
	start_button.disabled = not between or (st == NetMatch.LOBBY and not Session.match_net.all_ready() and not Session.is_solo())
	start_button.tooltip_text = "Hold to start without waiting for everyone" if host else ""
	invite_button.visible = Session.steam_available() and not Session.is_solo()
	results_button.visible = not Session.match_net.last_results.is_empty()
	var code := Session.lobby_code()
	code_label.text = "Lobby code: %s" % code if code != "" else ("Solo" if Session.is_solo() else "")
	copy_button.visible = code != ""
	_update_status()


func _update_status() -> void:
	var st := Session.match_net.state
	var t := ""
	match st:
		NetMatch.COUNTDOWN:
			t = "Starting in %d..." % ceili(maxf(Session.match_net.countdown_at - Session.host_time(), 0.0))
		NetMatch.RESULTS:
			t = "The others are still on the results board"
		NetMatch.LOBBY:
			var waiting: Array[String] = []
			for e: Dictionary in Session.roster():
				if not bool(e["bot"]) and not bool(e["ready"]):
					waiting.append(str(e["name"]))
			if Session.is_solo():
				t = "Solo: three bots are ready when you are"
			elif waiting.is_empty():
				t = "Everyone is ready" + (": start when you like" if Session.is_host() else ". Waiting for the host")
			else:
				t = "Waiting for %s" % ", ".join(waiting)
		_:
			t = ""
	status_label.text = t


func _fill_roster() -> void:
	for c in roster_box.get_children():
		roster_box.remove_child(c)
		c.queue_free()
	kick_buttons.clear()
	var roster := Session.roster()
	var colors := Palette.seat_colors(roster)
	for e: Dictionary in roster:
		var row := UiKit.hbox(12)
		row.name = "Seat%d" % int(e["seat"])
		row.custom_minimum_size = Vector2(0, 56)
		row.add_child(UiKit.swatch(colors[int(e["seat"])], 18))
		row.add_child(_avatar(e, colors[int(e["seat"])]))
		var name_ := UiKit.label(str(e["name"]), UiKit.FONT_HEAD)
		name_.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_)
		var tags: Array[String] = []
		if bool(e["host"]):
			tags.append("Host")
		if bool(e["bot"]):
			tags.append("Bot")
		elif bool(e["in_lobby"]) and Session.match_net.state == NetMatch.RESULTS:
			tags.append("in lobby")
		elif int(e["peer"]) != 1:
			tags.append("%d ms" % roundi(float(e["rtt"])))
		row.add_child(UiKit.label("  ".join(tags), UiKit.FONT_SMALL, Palette.TEXT_DIM))
		var tick_text := "" if bool(e["bot"]) or Session.is_solo() else ("Ready" if bool(e["ready"]) else "...")
		var tick := UiKit.label(tick_text, UiKit.FONT, Palette.GOOD if bool(e["ready"]) else Palette.TEXT_DIM)
		tick.custom_minimum_size = Vector2(70, 0)
		row.add_child(tick)
		if Session.is_host() and not bool(e["bot"]) and int(e["peer"]) != 1:
			var peer := int(e["peer"])
			var k := UiKit.button("Kick", func() -> void:
				screens.ask("Kick %s?" % e["name"], "Kick", "Cancel", func() -> void: Session.kick(peer, "removed by the host")), "Kick")
			row.add_child(k)
			kick_buttons[peer] = k
		roster_box.add_child(row)


## A Steam avatar, or a lettered square in the seat colour.
func _avatar(e: Dictionary, color: Color) -> Control:
	var tex := Session.avatar(int(e["steam_id"]))
	if tex != null:
		var r := TextureRect.new()
		r.texture = tex
		r.custom_minimum_size = Vector2(44, 44)
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		return r
	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color.darkened(0.45)
	sb.set_corner_radius_all(6)
	box.add_theme_stylebox_override("panel", sb)
	box.custom_minimum_size = Vector2(44, 44)
	var l := UiKit.label(str(e["name"]).left(1).to_upper(), UiKit.FONT_HEAD)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(l)
	return box


func _toggle_ready() -> void:
	Session.set_ready(not bool(Session.member(Session.local_id()).get("ready", false)))


func _start() -> void:
	if not Session.is_host():
		return
	if Session.match_net.state == NetMatch.COUNTDOWN:
		Session.match_net.cancel_countdown()
	else:
		Session.match_net.start_countdown(Session.is_solo())


func _on_opts_edited(o: Dictionary) -> void:
	Session.match_net.results_hold = float(o.get("results_hold", NetMatch.RESULTS_HOLD))
	Session.set_opts(o)


func _note(t: String) -> void:
	_notes.append(t)
	while _notes.size() > 3:
		_notes.pop_front()
	if notes_label != null:
		notes_label.text = "   ".join(_notes)
