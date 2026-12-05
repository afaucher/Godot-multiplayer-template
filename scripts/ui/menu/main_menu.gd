class_name MainMenu
extends Screen
## The main menu (docs/SPEC.md 2.2; babamech FrontEnd, flap's menu). Pages: main, browse (Steam lobby list), direct
## (IP[:port] over ENet). The build label sits bottom left, the Steam chip top right, the last session's end reason
## under the title. Every action goes through Session; the router moves to Busy / the lobby when the session says so.

var page := "main"
var pages: Dictionary = {}
var buttons: Dictionary = {}
var reason_label: Label
var lobby_list: VBoxContainer
var browse_status: Label
var address_edit: LineEdit
var hide_full: CheckBox
var hide_in_match: CheckBox
var _lobbies: Array = []


func build() -> void:
	UiKit.backdrop(self)
	_build_main()
	_build_browse()
	_build_direct()
	var chip := UiKit.label(_steam_text(), UiKit.FONT_SMALL, Palette.GOOD if Session.steam_available() else Palette.TEXT_DIM)
	chip.name = "SteamChip"
	add_child(chip)
	chip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(BuildVersion.make_label())
	Session.lobbies_listed.connect(_on_lobbies)
	open_page("main")


func _build_main() -> void:
	var col := UiKit.centre_column(self, 420, "Main")
	pages["main"] = col.get_parent()
	var t := UiKit.title(ProjectSettings.get_setting("application/config/name", "Game"))
	t.name = "Title"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)
	reason_label = UiKit.label("", UiKit.FONT, Palette.ACCENT)
	reason_label.name = "Reason"
	reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(reason_label)
	var steam := Session.steam_available()
	_add(col, "solo", "Play solo", _solo)
	_add(col, "host", "Host", _host)
	_add(col, "quick", "Quick join", _quick)
	_add(col, "browse", "Browse lobbies", func() -> void: open_page("browse"))
	(buttons["browse"] as Button).disabled = not steam
	(buttons["browse"] as Button).tooltip_text = "" if steam else "Needs Steam"
	if bool(ProjectSettings.get_setting("features/direct_connect", true)):
		_add(col, "direct", "Direct connect", func() -> void: open_page("direct"))
	_add(col, "settings", "Settings", func() -> void: screens.open_settings())
	_add(col, "quit", "Quit", func() -> void: get_tree().quit())
	refresh()


func _add(parent: Control, key: String, text: String, cb: Callable) -> Button:
	var b := UiKit.button(text, cb, key.capitalize())
	parent.add_child(b)
	buttons[key] = b
	return b


func _build_browse() -> void:
	var col := UiKit.centre_column(self, 760, "Browse")
	pages["browse"] = col.get_parent()
	col.add_child(UiKit.heading("Lobbies"))
	var filters := UiKit.hbox(16)
	col.add_child(filters)
	hide_full = CheckBox.new()
	hide_full.name = "HideFull"
	hide_full.text = "Hide full"
	hide_full.button_pressed = true
	hide_full.toggled.connect(func(_on: bool) -> void: _fill_list())
	filters.add_child(hide_full)
	hide_in_match = CheckBox.new()
	hide_in_match.name = "HideInMatch"
	hide_in_match.text = "Hide in match"
	hide_in_match.toggled.connect(func(_on: bool) -> void: _fill_list())
	filters.add_child(hide_in_match)
	browse_status = UiKit.dim("")
	col.add_child(browse_status)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.custom_minimum_size = Vector2(0, 320)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	lobby_list = UiKit.vbox(6)
	lobby_list.name = "List"
	lobby_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(lobby_list)
	var row := UiKit.hbox(12)
	col.add_child(row)
	var refresh_b := UiKit.button("Refresh", _browse, "Refresh")
	refresh_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(refresh_b)
	buttons["refresh"] = refresh_b
	var back_b := UiKit.button("Back", func() -> void: open_page("main"), "Back")
	back_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(back_b)
	buttons["browse_back"] = back_b


func _build_direct() -> void:
	var col := UiKit.centre_column(self, 460, "Direct")
	pages["direct"] = col.get_parent()
	col.add_child(UiKit.heading("Direct connect"))
	col.add_child(UiKit.dim("IP[:port] of a host on ENet (LAN, dev). Default port %d." % NetSession.DEFAULT_PORT))
	address_edit = LineEdit.new()
	address_edit.name = "Address"
	address_edit.placeholder_text = "127.0.0.1"
	address_edit.custom_minimum_size = Vector2(0, UiKit.BUTTON_H)
	address_edit.text_submitted.connect(func(_t: String) -> void: _direct())
	col.add_child(address_edit)
	_add(col, "connect", "Connect", _direct)
	_add(col, "direct_back", "Back", func() -> void: open_page("main"))


func open_page(p: String) -> void:
	if p == "settings":
		p = "main"
		screens.open_settings.call_deferred()
	if not pages.has(p):
		p = "main"
	page = p
	for k: String in pages:
		(pages[k] as Control).visible = k == p
	if p == "browse":
		_browse()
	if is_inside_tree():
		grab_default_focus()


func default_focus() -> Control:
	match page:
		"browse":
			var rows := lobby_list.get_children()
			return rows[0] as Control if not rows.is_empty() else buttons["refresh"]
		"direct":
			return address_edit
	return buttons["solo"]


func back() -> bool:
	if page != "main":
		open_page("main")
		return true
	return false


func refresh() -> void:
	if reason_label != null and screens != null:
		var r := screens.last_reason()
		reason_label.text = r if r != NetSession.YOU_LEFT else ""


func _steam_text() -> String:
	return "Steam: %s" % SteamIdentity.player_name("?") if Session.steam_available() else "Steam offline (LAN only)"


# --- Actions ----------------------------------------------------------------------------------------------------------

func _solo() -> void:
	Session.start_solo()


func _host() -> void:
	if Session.steam_available():
		Session.host_steam()
	else:
		Session.host_enet(NetSession.DEFAULT_PORT)


func _quick() -> void:
	if Session.steam_available():
		Session.join_first()
	else:
		Session.join_enet("127.0.0.1", NetSession.DEFAULT_PORT)


func _direct() -> void:
	var a := parse_address(address_edit.text)
	Session.join_enet(str(a[0]), int(a[1]))


## "host[:port]" -> [host, port] (blank -> 127.0.0.1, the default port).
static func parse_address(text: String) -> Array:
	var t := text.strip_edges()
	if t == "":
		return ["127.0.0.1", NetSession.DEFAULT_PORT]
	var i := t.rfind(":")
	if i > 0 and t.substr(i + 1).is_valid_int() and t.count(":") == 1:
		return [t.substr(0, i), clampi(int(t.substr(i + 1)), 1, 65535)]
	return [t, NetSession.DEFAULT_PORT]


func _browse() -> void:
	browse_status.text = "Looking for lobbies..."
	if not Session.browse():
		browse_status.text = "Steam is not running."


func _on_lobbies(rows: Array) -> void:
	_lobbies = rows
	_fill_list()


func _fill_list() -> void:
	for c in lobby_list.get_children():
		c.queue_free()
	var shown := 0
	for r: Dictionary in _lobbies:
		if hide_full.button_pressed and not bool(r["joinable"]):
			continue
		if hide_in_match.button_pressed and str(r["state"]) != NetMatch.LOBBY:
			continue
		var players := Session.MAX_SEATS - int(r["seats_free"])
		var text := "%s   %d/%d   %s   %s" % [r["name"], players, Session.MAX_SEATS, r["mode"], "in match" if str(r["state"]) != NetMatch.LOBBY else "lobby"]
		var b := UiKit.button(text, Session.join_lobby.bind(int(r["id"])), "Lobby%d" % shown)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not bool(r["joinable"])
		lobby_list.add_child(b)
		shown += 1
	browse_status.text = "%d lobbies" % shown if shown > 0 else NetSession.NO_LOBBIES
