class_name SettingsScreen
extends Screen
## Settings (docs/SPEC.md 2.3): the same screen from the main menu, the lobby and the pause menu. Tabs down the left,
## the tab's rows on the right. Every change saves at once and applies live (GameSettings.set_value + apply): there is
## no Apply button. Each tab has "Reset to defaults". Controls has Keyboard / Mouse / Gamepad pages with a Rebind button
## per action (InputSetup); a duplicate binding is warned about.

const TAB_NAMES := ["Profile", "Video", "Audio", "Controls", "Gameplay", "Network", "About"]
const CONTROL_KINDS := ["keyboard", "mouse", "gamepad"]

var tab := "Profile"
var controls_kind := "keyboard"
var tab_buttons: Dictionary = {}
var content: VBoxContainer
var status_label: Label
var close_button: Button
## The action waiting for a new binding ("" = none).
var listening := ""
var _d: Dictionary = {}
var _first: Control = null


func build() -> void:
	UiKit.backdrop(self, Color(Palette.BG, 0.97))
	_d = GameSettings.load_settings()
	var root := UiKit.hbox(20)
	root.name = "Layout"
	UiKit.fill(self, root, 40)
	var left := UiKit.vbox(8)
	left.name = "Tabs"
	left.custom_minimum_size = Vector2(220, 0)
	root.add_child(left)
	left.add_child(UiKit.heading("Settings"))
	for t: String in TAB_NAMES:
		var b := UiKit.button(t, open_tab.bind(t), "Tab" + t)
		left.add_child(b)
		tab_buttons[t] = b
	left.add_child(UiKit.spacer())
	close_button = UiKit.button("Back", close, "Close")
	left.add_child(close_button)
	var right := UiKit.panel("Page")
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(right)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	content = UiKit.vbox(12)
	content.name = "Content"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	status_label = UiKit.label("", UiKit.FONT_SMALL, Palette.ACCENT)
	status_label.name = "Status"
	add_child(status_label)
	status_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	status_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	status_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	open_tab("Profile", false)


func default_focus() -> Control:
	return tab_buttons[tab]


func back() -> bool:
	if listening != "":
		_stop_listening("Rebind cancelled")
		return true
	close()
	return true


func close() -> void:
	if screens != null:
		screens.close_settings()
	else:
		queue_free()


func open_tab(t: String, focus_page: bool = true) -> void:
	tab = t
	listening = ""
	for k: String in tab_buttons:
		(tab_buttons[k] as Button).add_theme_color_override("font_color", Palette.ACCENT if k == t else Palette.TEXT)
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()
	_first = null
	content.add_child(UiKit.heading(t))
	match t:
		"Profile":
			_profile()
		"Video":
			_video()
		"Audio":
			_audio()
		"Controls":
			_controls()
		"Gameplay":
			_gameplay()
		"Network":
			_network()
		"About":
			_about()
	if t != "About":
		var reset := UiKit.button("Reset to defaults", _reset_tab, "Reset")
		reset.custom_minimum_size.x = 260
		reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		content.add_child(reset)
	if focus_page and _first != null:
		_first.grab_focus.call_deferred()


## The first control of the open page (focus from the tab list goes there).
func first_control() -> Control:
	return _first


func _change(key: String, value: Variant) -> void:
	_d = GameSettings.set_value(key, value)
	GameSettings.apply(_d)
	if screens != null and screens.dev != null:
		screens.dev.apply_settings(_d)


func _reset_tab() -> void:
	if tab == "Controls":
		InputSetup.reset(controls_kind)
	else:
		_d = GameSettings.reset_tab(tab.to_lower())
		GameSettings.apply(_d)
		if screens != null and screens.dev != null:
			screens.dev.apply_settings(_d)
	status_label.text = "%s reset to defaults" % tab
	open_tab(tab)


# --- Rows ---------------------------------------------------------------------------------------------------------

func _row(text: String, c: Control, key: String = "") -> Control:
	var h := UiKit.hbox(16)
	h.name = "Row" + (key.capitalize().replace(" ", "") if key != "" else str(content.get_child_count()))
	var l := UiKit.label(text)
	l.custom_minimum_size = Vector2(280, 0)
	h.add_child(l)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if c.name == "" or c.name.begins_with("@"):
		c.name = "Value"
	h.add_child(c)
	content.add_child(h)
	if _first == null and c.focus_mode != Control.FOCUS_NONE:
		_first = c
	return c


func _check(text: String, key: String) -> CheckButton:
	var b := CheckButton.new()
	b.button_pressed = bool(_d[key])
	b.focus_mode = Control.FOCUS_ALL
	b.toggled.connect(func(on: bool) -> void: _change(key, on))
	_row(text, b, key)
	return b


func _choice(text: String, key: String, values: Array, labels: Array) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_ALL
	for i in values.size():
		o.add_item(str(labels[i]), i)
	o.selected = maxi(values.find(_d[key]), 0)
	o.item_selected.connect(func(i: int) -> void: _change(key, values[i]))
	_row(text, o, key)
	return o


func _slider(text: String, key: String) -> HSlider:
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = float(_d[key])
	s.focus_mode = Control.FOCUS_ALL
	s.custom_minimum_size = Vector2(240, UiKit.BUTTON_H)
	s.value_changed.connect(func(v: float) -> void: _change(key, v))
	_row(text, s, key)
	return s


# --- Tabs -----------------------------------------------------------------------------------------------------------

func _profile() -> void:
	var e := LineEdit.new()
	e.text = str(_d["player_name"])
	e.placeholder_text = GameSettings.player_name({"player_name": ""})
	e.max_length = GameSettings.NAME_MAX
	e.custom_minimum_size = Vector2(0, UiKit.BUTTON_H)
	e.text_changed.connect(func(t: String) -> void: _change("player_name", t))
	_row("Name (blank: your Steam name)", e, "player_name")
	var colors := UiKit.hbox(8)
	colors.name = "Colors"
	for i in Palette.CHOICES.size():
		var b := Button.new()
		b.name = "Color%d" % i
		b.custom_minimum_size = Vector2(UiKit.BUTTON_H, UiKit.BUTTON_H)
		b.focus_mode = Control.FOCUS_ALL
		var sb := StyleBoxFlat.new()
		sb.bg_color = Palette.CHOICES[i]
		sb.set_corner_radius_all(6)
		sb.set_border_width_all(4 if int(_d["color"]) == i else 0)
		sb.border_color = Color.WHITE
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.pressed.connect(func() -> void:
			_change("color", i)
			open_tab("Profile"))
		colors.add_child(b)
	content.add_child(UiKit.label("Preferred colour (a lower seat with the same colour keeps it)"))
	content.add_child(colors)


func _video() -> void:
	_check("Fullscreen", "fullscreen")
	var res: Array = [""]
	var labels: Array = ["Default (1600 x 900)"]
	for r: Vector2i in GameSettings.resolution_list(GameSettings.screen_size()):
		res.append(GameSettings.resolution_id(r))
		labels.append("%d x %d" % [r.x, r.y])
	if not res.has(_d["resolution"]):
		res.append(_d["resolution"])
		labels.append(str(_d["resolution"]))
	_choice("Window size", "resolution", res, labels)
	_check("V-sync", "vsync")
	_choice("Anti-aliasing", "msaa", [0, 1, 2], ["Off", "2x", "4x"])
	var fps_labels: Array = []
	for f: int in GameSettings.MAX_FPS_CHOICES:
		fps_labels.append("Unlimited" if f == 0 else str(f))
	_choice("Frame rate cap", "max_fps", GameSettings.MAX_FPS_CHOICES, fps_labels)


func _audio() -> void:
	_slider("Master", "master")
	_slider("Music", "music")
	_slider("Effects", "sfx")
	_slider("Interface", "ui")
	_check("Mute when the window is in the background", "mute_unfocused")


func _gameplay() -> void:
	var floors: Array = []
	for f: float in GameSettings.UI_SCALE_FLOORS:
		floors.append("%d%%" % roundi(f * 100.0))
	_choice("Smallest text size", "ui_scale_floor", GameSettings.UI_SCALE_FLOORS, floors)
	_check("Screen shake", "screen_shake")
	_check("Colour-blind safe seat colours", "colorblind_palette")
	_check("Show FPS", "show_fps")
	_check("Show network stats", "show_net_stats")


func _network() -> void:
	_choice("Lobby when hosting", "lobby_type", GameSettings.LOBBY_TYPES, ["Friends only", "Public", "Invite only"])
	content.add_child(UiKit.heading("Diagnostics"))
	content.add_child(UiKit.dim("Simulated link for everyone when this machine hosts (testing lag)."))
	_choice("Link simulator", "link_sim", GameSettings.LINK_PRESETS, ["Off", "Coast to coast (90 ms)", "Rough (160 ms, 4% loss)"])


func _controls() -> void:
	var kinds := UiKit.hbox(8)
	kinds.name = "Kinds"
	content.add_child(kinds)
	for k: String in CONTROL_KINDS:
		var b := UiKit.button(k.capitalize(), func() -> void:
			controls_kind = k
			open_tab("Controls"), "Kind" + k.capitalize())
		b.custom_minimum_size.x = 150
		if k == controls_kind:
			b.add_theme_color_override("font_color", Palette.ACCENT)
		kinds.add_child(b)
		if _first == null:
			_first = b
	for action: String in InputSetup.ACTIONS:
		var h := UiKit.hbox(16)
		h.name = "Action_" + action
		var l := UiKit.label(str(InputSetup.ACTIONS[action]["label"]))
		l.custom_minimum_size = Vector2(280, 0)
		h.add_child(l)
		var cur := UiKit.label(_binding_text(action), UiKit.FONT, Palette.TEXT_DIM)
		cur.name = "Current"
		cur.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(cur)
		var b := UiKit.button("Rebind", _listen.bind(action), "Rebind")
		b.custom_minimum_size.x = 140
		h.add_child(b)
		content.add_child(h)


func _binding_text(action: String) -> String:
	var t := InputSetup.action_text(action, controls_kind)
	return t if t != "" else "(none)"


func _listen(action: String) -> void:
	listening = action
	status_label.text = "Press a %s input for \"%s\" (Esc cancels)" % [controls_kind, InputSetup.ACTIONS[action]["label"]]


func _stop_listening(msg: String) -> void:
	listening = ""
	status_label.text = msg
	open_tab("Controls")


func _input(event: InputEvent) -> void:
	if listening == "" or not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_stop_listening("Rebind cancelled")
		return
	if InputSetup.kind_of(event) != controls_kind or InputSetup.binding_of(event) == null:
		return
	get_viewport().set_input_as_handled()
	var action := listening
	var clash := InputSetup.find_conflict(action, event)
	InputSetup.rebind(action, event)
	var msg := "%s: %s" % [InputSetup.ACTIONS[action]["label"], InputSetup.binding_text(controls_kind, InputSetup.binding_of(event))]
	if clash != "":
		msg += "   (also bound to %s)" % InputSetup.ACTIONS[clash]["label"]
	_stop_listening(msg)


func _about() -> void:
	content.add_child(UiKit.label("Version  %s" % BuildVersion.text()))
	content.add_child(UiKit.label("Protocol  %d" % NetSession.PROTOCOL, UiKit.FONT_SMALL, Palette.TEXT_DIM))
	var lic := UiKit.label(_licenses(), UiKit.FONT_SMALL, Palette.TEXT_DIM)
	lic.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(lic)
	var open := UiKit.button("Open logs folder", func() -> void:
		OS.shell_open(ProjectSettings.globalize_path("user://logs")), "OpenLogs")
	open.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	open.custom_minimum_size.x = 300
	content.add_child(open)
	_first = open
	var pack := UiKit.button("Pack logs for a bug report", func() -> void:
		var out := LogPack.pack()
		status_label.text = ("Saved %s" % out) if out != "" else "Couldn't pack the logs"
		if out != "":
			OS.shell_show_in_file_manager(out), "PackLogs")
	pack.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pack.custom_minimum_size.x = 300
	content.add_child(pack)


func _licenses() -> String:
	var f := FileAccess.open("res://assets/LICENSES.md", FileAccess.READ)
	return f.get_as_text() if f != null else "Godot Engine: MIT license."
