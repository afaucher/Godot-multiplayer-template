class_name Screens
extends Node
## The screen router (scenes/menu.tscn; docs/SPEC.md 2, 2.4a). No screen decides on its own where the group goes next:
## every machine's screens follow the session and the replicated match state (Session.match_net.state):
##   offline              -> main menu (Busy while a lobby opens or joins)
##   lobby / countdown    -> lobby
##   loading (or a drop-in still building)   -> loading screen
##   playing / outcome    -> the match (Flow's root) + the HUD shell; Esc / Start opens the pause menu
##   results              -> results board (or the lobby once this player went back early)
## Overlays sit above the base screen: settings (from the menu, the lobby and the pause menu), the pause menu, an invite
## prompt, toasts, key hints (F1), the dev overlay (F3). F4 marks a bad moment in telemetry.

signal routed(screen: String)

const SCREENS := {
	"menu": "res://scripts/ui/menu/main_menu.gd",
	"busy": "res://scripts/ui/menu/busy_screen.gd",
	"lobby": "res://scripts/ui/lobby/lobby_screen.gd",
	"loading": "res://scripts/ui/loading/loading_screen.gd",
	"match": "",
	"results": "res://scripts/ui/results/results_board.gd",
}

## The base screen being shown ("menu", "busy", "lobby", "loading", "match", "results").
var current := ""
var screen: Screen = null
var hud: HudShell = null
var pause_menu: PauseMenu = null
var settings: SettingsScreen = null
var toasts: Toasts = null
var hints: Control = null
var dev: DevOverlay = null
var prompt: ConfirmPrompt = null
## The lobby's "Last results" (a results board in review mode).
var review: ResultsBoard = null
## Where the menu opens (Boot --menu-screen): main, settings, browse, direct.
var menu_page := "main"

var _hud_layer: CanvasLayer
var _screen_layer: CanvasLayer
var _overlay_layer: CanvasLayer
var _last_reason := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_hud_layer = _layer("Hud", 5)
	_screen_layer = _layer("Screens", 10)
	_overlay_layer = _layer("Overlay", 20)
	toasts = Toasts.new()
	toasts.name = "Toasts"
	_overlay_layer.add_child(toasts)
	dev = DevOverlay.new()
	dev.name = "DevOverlay"
	_overlay_layer.add_child(dev)
	var s := Session
	s.session_started.connect(func(_h: bool) -> void: route())
	s.session_ended.connect(_on_session_ended)
	s.status_changed.connect(func(_t: String) -> void: route())
	s.roster_changed.connect(_on_roster)
	s.note.connect(func(t: String) -> void: toast(t))
	s.invite_received.connect(_on_invite)
	s.match_net.state_changed.connect(_on_state)
	s.match_net.countdown_changed.connect(func(_a: float) -> void: _refresh())
	Flow.match_built.connect(func(_r: Node) -> void: route())
	Flow.match_started.connect(func() -> void: route())
	get_tree().root.size_changed.connect(_on_resize)
	route()


func _layer(n: String, layer: int) -> CanvasLayer:
	var l := CanvasLayer.new()
	l.name = n
	l.layer = layer
	add_child(l)
	return l


## The base screen the state calls for.
func wanted() -> String:
	if not Session.online():
		return "busy" if Session.busy() else "menu"
	var st := Session.match_net.state
	match st:
		NetMatch.LOBBY, NetMatch.COUNTDOWN:
			return "lobby"
		NetMatch.LOADING:
			return "loading"
		NetMatch.PLAYING, NetMatch.OUTCOME:
			return "match" if Flow.in_match() and Flow.started and not Flow.awaiting_join else "loading"
		NetMatch.RESULTS:
			return "lobby" if bool(Session.member(Session.local_id()).get("in_lobby", false)) else "results"
	return "lobby"


## Show the screen the state calls for (no-op when it already shows).
func route() -> void:
	var want := wanted()
	if want != current:
		_show(want)
	else:
		_refresh()


func _show(n: String) -> void:
	if screen != null:
		screen.queue_free()
		screen = null
	if n != "match" and pause_menu != null:
		close_pause()
	current = n
	if n == "match":
		_ensure_hud()
	elif hud != null:
		hud.queue_free()
		hud = null
	var path: String = SCREENS.get(n, "")
	if path != "":
		screen = (load(path) as GDScript).new()
		screen.name = n.capitalize().replace(" ", "")
		screen.screens = self
		_screen_layer.add_child(screen)
		if n == "menu" and menu_page != "main":
			(screen as MainMenu).open_page(menu_page)
			menu_page = "main"
	print("[Flow] screen %s" % n)
	routed.emit(n)
	_focus_top.call_deferred()


func _refresh() -> void:
	if screen != null:
		screen.refresh()
	if hud != null:
		hud.refresh()


func _ensure_hud() -> void:
	if hud == null:
		hud = HudShell.new()
		hud.name = "HudShell"
		hud.screens = self
		_hud_layer.add_child(hud)


# --- Overlays ---------------------------------------------------------------------------------------------------------

func open_settings() -> void:
	if settings != null:
		return
	settings = SettingsScreen.new()
	settings.name = "Settings"
	settings.screens = self
	_overlay_layer.add_child(settings)
	settings.tree_exited.connect(func() -> void:
		settings = null
		_focus_top.call_deferred())
	_focus_top.call_deferred()


func close_settings() -> void:
	if settings != null:
		settings.queue_free()


func open_last_results() -> void:
	if review != null or Session.match_net.last_results.is_empty():
		return
	review = ResultsBoard.new()
	review.name = "LastResults"
	review.review = true
	review.screens = self
	_overlay_layer.add_child(review)
	review.tree_exited.connect(func() -> void:
		review = null
		_focus_top.call_deferred())
	_focus_top.call_deferred()


func open_pause() -> void:
	if pause_menu != null or current != "match":
		return
	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	pause_menu.screens = self
	_overlay_layer.add_child(pause_menu)
	_set_solo_pause(true)
	_focus_top.call_deferred()


func close_pause() -> void:
	if pause_menu != null:
		pause_menu.queue_free()
		pause_menu = null
	close_settings()
	_set_solo_pause(false)
	_focus_top.call_deferred()


## Solo pauses the tree and the shared clock together (cast: online, nothing pauses).
func _set_solo_pause(on: bool) -> void:
	if not Session.is_solo():
		return
	Session.pause_solo(on)
	get_tree().paused = on


## A yes/no question over everything: `on_yes` runs on Yes.
func ask(text: String, yes: String, no: String, on_yes: Callable) -> void:
	if prompt != null:
		prompt.queue_free()
	prompt = ConfirmPrompt.new()
	prompt.name = "Prompt"
	prompt.screens = self
	prompt.setup(text, yes, no, on_yes)
	_overlay_layer.add_child(prompt)
	prompt.tree_exited.connect(func() -> void:
		prompt = null
		_focus_top.call_deferred())
	_focus_top.call_deferred()


func toast(text: String) -> void:
	if text != "" and toasts != null:
		toasts.show_toast(text)


## The topmost thing that should own focus: prompt, settings, pause menu, then the base screen.
func top() -> Screen:
	for s: Screen in [prompt, settings, review, pause_menu, screen]:
		if s != null and is_instance_valid(s) and not s.is_queued_for_deletion():
			return s
	return null


func _focus_top() -> void:
	var t := top()
	if t != null and t.is_inside_tree():
		t.grab_default_focus()


# --- Input ------------------------------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		var t := top()
		if t != null and t.back():
			get_viewport().set_input_as_handled()
			return
		if t == null and current == "match":
			open_pause()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("show_hints"):
		_toggle_hints()
	elif event.is_action_pressed("dev_overlay"):
		dev.visible = not dev.visible
	elif event.is_action_pressed("net_mark") and Session.online():
		Session.telemetry_note("MARK (F4) from %s" % Session.display_name())
		toast("Marked this moment in the log")
	# A click on empty space mustn't strand a gamepad player without focus.
	if (event is InputEventJoypadButton or event is InputEventKey) and get_viewport().gui_get_focus_owner() == null:
		_focus_top()


func _notification(what: int) -> void:
	# Solo pauses when the window loses focus (flap), online never.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and current == "match" and Session.is_solo() and not OS.has_feature("headless"):
		open_pause()


func _toggle_hints() -> void:
	if hints != null:
		hints.queue_free()
		hints = null
		return
	hints = KeyHints.new()
	hints.name = "KeyHints"
	_overlay_layer.add_child(hints)


# --- Session events ---------------------------------------------------------------------------------------------------

func _on_state(st: String) -> void:
	var a := get_tree().root.get_node_or_null("Audio") as AudioDirector
	if a != null:
		match st:
			NetMatch.PLAYING:
				a.play("go")
			NetMatch.OUTCOME:
				a.play("win")
	route()


func _on_roster() -> void:
	route()


func _on_session_ended(reason: String) -> void:
	if not is_inside_tree():
		return
	get_tree().paused = false
	close_pause()
	if Session.left_by_choice:
		reason = ""
	if reason != "":
		toast(reason)
	_last_reason = reason
	route()


func _on_invite(_lobby_id: int, inviter: String) -> void:
	var who := inviter if inviter != "" else "A friend"
	var q := "%s invited you. Join?" % who
	if Session.online() and Session.match_net.in_match():
		q = "%s invited you. Leave this match and join?" % who
	ask(q, "Join", "Not now", func() -> void:
		if Session.online():
			Session.leave()
		Session.accept_invite())


func _on_resize() -> void:
	var d := GameSettings.load_settings()
	UiScale.apply(get_tree().root, float(d["ui_scale_floor"]))


## The reason the last session ended (the menu shows it under the title).
func last_reason() -> String:
	return _last_reason
