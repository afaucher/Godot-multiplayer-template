class_name UiFixture
extends RefCounted
## Mounts every screen of the template in a known state, for tests/test_layout.gd, tests/test_focus.gd and
## tests/test_visual.gd: one list of cases, so a new screen added here is checked by all three.
##   var fx := UiFixture.new(test)       # test: the running TestCase (a Node in the tree)
##   var s: Control = await fx.mount("lobby_full")
##   ...
##   fx.unmount()

## Every case: the main menu and its pages, each settings tab, the lobby solo and full, loading, the HUD, the results
## board (four seats, one that changed hands), the pause menu, a confirm prompt.
const CASES := ["menu", "menu_direct", "busy", "settings_Profile", "settings_Video", "settings_Audio",
	"settings_Controls", "settings_Gameplay", "settings_Network", "settings_About", "lobby_solo", "lobby_full", "loading",
	"hud", "results", "pause", "prompt"]

var test: Node
var screens: Screens = null
var mounted: Control = null
var _layer: CanvasLayer = null


func _init(t: Node) -> void:
	test = t


## The Screens router everything hangs off (created once).
func router() -> Screens:
	if screens == null:
		screens = (load("res://scenes/menu.tscn") as PackedScene).instantiate()
		test.get_tree().root.add_child(screens)
		_layer = CanvasLayer.new()
		_layer.name = "FixtureLayer"
		_layer.layer = 30
		screens.add_child(_layer)
	return screens


## Build one case and return the screen Control to check.
func mount(case: String) -> Control:
	unmount()
	var r := router()
	await test.get_tree().process_frame
	match case:
		"menu":
			_offline()
			await _frames(2)
			mounted = r.screen
		"menu_direct":
			_offline()
			await _frames(2)
			(r.screen as MainMenu).open_page("direct")
			mounted = r.screen
		"busy":
			mounted = _add(BusyScreen.new())
		"lobby_solo":
			_solo()
			await _frames(2)
			mounted = r.screen
		"lobby_full":
			_solo()
			for i in range(1, Session.MAX_SEATS):
				var peer := 1000 + i
				Session.members[peer] = {"peer": peer, "name": "Player %d with a long name" % i, "color": i, "steam_id": 0,
					"ready": i % 2 == 0, "in_lobby": false, "rtt": 40.0 * i}
				Session.seats.take(peer, i)
			Session.roster_changed.emit()
			await _frames(2)
			mounted = r.screen
		"loading":
			_solo()
			mounted = _add(LoadingScreen.new())
		"hud":
			_solo()
			var h := HudShell.new()
			h.screens = r
			_layer.add_child(h)
			mounted = h
		"results":
			_solo()
			Session.match_net.last_results = sample_results()
			mounted = _add(ResultsBoard.new())
		"pause":
			_solo()
			mounted = _add(PauseMenu.new())
		"prompt":
			var p := ConfirmPrompt.new()
			p.setup("A friend with a very long name invited you. Leave this match and join?", "Join", "Not now", Callable())
			mounted = _add(p)
		_:
			if case.begins_with("settings_"):
				var s := SettingsScreen.new()
				mounted = _add(s)
				await _frames(1)
				s.open_tab(case.trim_prefix("settings_"), false)
	await _frames(2)
	return mounted


## Remove what mount() added and end any session.
func unmount() -> void:
	if mounted != null and is_instance_valid(mounted) and mounted.get_parent() == _layer:
		mounted.queue_free()
	mounted = null
	if Session.online():
		Session.leave()


func cleanup() -> void:
	unmount()
	if screens != null:
		screens.queue_free()
		screens = null


func _add(s: Control) -> Control:
	if s is Screen:
		(s as Screen).screens = router()
	_layer.add_child(s)
	return s


func _offline() -> void:
	if Session.online():
		Session.leave()


## A solo session on the stub mode (the template's tests never use the placeholder game: docs/SPEC.md 6.1).
func _solo() -> void:
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")
	if not Session.online():
		Session.start_solo()
		Session.set_opts(MatchOptionsPanel.complete({"mode": "stub"}))


func _frames(n: int) -> void:
	for i in n:
		await test.get_tree().process_frame


## Stub-mode results for four seats with long names; seat 2 changed hands mid-match.
static func sample_results() -> Dictionary:
	var seats := []
	for i in Session.MAX_SEATS:
		seats.append({"seat": i, "owner": 0, "epoch": 0, "history": [{"name": NetSeats.bot_name(i), "bot": true, "at": 0.0}]})
	(seats[2]["history"] as Array).append({"name": "Ava Longname-Example", "bot": false, "at": 151.0})
	return {"outcome": "win", "winner_seats": [2], "placements": [2, 0, 1, 3], "length_s": 183.0,
		"stats": {"travel": {0: 51.5, 1: 31.0, 2: 70.25, 3: 12.0}},
		"seats": seats, "names": {0: NetSeats.bot_name(0), 1: NetSeats.bot_name(1), 2: "Ava Longname-Example", 3: NetSeats.bot_name(3)}}
