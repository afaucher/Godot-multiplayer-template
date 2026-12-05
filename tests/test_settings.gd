extends TestCase
## GameSettings and InputSetup (docs/SPEC.md 2.3): load / sanitize / save round trip, unknown keys dropped, bad types and
## out-of-range values give the defaults, a broken file gives the defaults, a writer never drops another's section,
## reset per tab, and the input bindings round-trip through the [input] section (rebind, conflict, reset).

const FILE := "user://test_settings/settings.cfg"


func setup() -> void:
	var old_path := GameSettings.path
	GameSettings.path = FILE
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	# Missing file: the defaults.
	eq(GameSettings.load_settings(), GameSettings.DEFAULTS, "no file gives the defaults")
	# Round trip.
	var d := GameSettings.load_settings()
	d["player_name"] = "  Ava  "
	d["master"] = 0.25
	d["max_fps"] = 144
	d["lobby_type"] = "public"
	d["resolution"] = "1280X720"
	check(GameSettings.save_settings(d), "saves")
	var back := GameSettings.load_settings()
	eq(back["player_name"], "Ava", "names are trimmed")
	near(float(back["master"]), 0.25, 0.0001, "a float survives")
	eq(back["max_fps"], 144, "an int survives")
	eq(back["lobby_type"], "public", "a choice survives")
	eq(back["resolution"], "1280x720", "a resolution is normalised")
	# Bad values and unknown keys.
	var cfg := ConfigFile.new()
	cfg.load(FILE)
	cfg.set_value("audio", "master", "loud")
	cfg.set_value("audio", "sfx", 7.5)
	cfg.set_value("video", "max_fps", 61)
	cfg.set_value("network", "lobby_type", "everyone")
	cfg.set_value("profile", "color", 99)
	cfg.set_value("profile", "player_name", "x".repeat(80))
	cfg.set_value("video", "resolution", "tiny")
	cfg.set_value("junk", "unknown_key", 3)
	cfg.save(FILE)
	back = GameSettings.load_settings()
	eq(back["master"], GameSettings.DEFAULTS["master"], "a wrong type gives the default")
	eq(back["sfx"], 1.0, "a volume is clamped to 0..1")
	eq(back["max_fps"], GameSettings.DEFAULTS["max_fps"], "an unlisted frame cap gives the default")
	eq(back["lobby_type"], GameSettings.DEFAULTS["lobby_type"], "an unknown choice gives the default")
	eq(back["color"], GameSettings.DEFAULTS["color"], "an out-of-range colour gives the default")
	eq(str(back["player_name"]).length(), GameSettings.NAME_MAX, "a long name is cut")
	eq(back["resolution"], "", "a broken resolution gives the default window")
	check(not back.has("unknown_key"), "unknown keys are dropped")
	eq(back.keys().size(), GameSettings.DEFAULTS.keys().size(), "exactly the known keys")
	# An empty file. (A file ConfigFile can't parse also gives the defaults, through the same branch, but the engine
	# logs the parse error, which the runner rejects; garbage values are covered above.)
	var f := FileAccess.open(FILE, FileAccess.WRITE)
	f.store_string("")
	f.close()
	eq(GameSettings.load_settings(), GameSettings.DEFAULTS, "an empty file gives the defaults")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	# set_value, reset_tab.
	GameSettings.set_value("show_fps", true)
	GameSettings.set_value("music", 0.1)
	eq(GameSettings.load_settings()["show_fps"], true, "set_value saves one key")
	GameSettings.reset_tab("audio")
	near(float(GameSettings.load_settings()["music"]), float(GameSettings.DEFAULTS["music"]), 0.0001, "reset_tab resets its keys")
	eq(GameSettings.load_settings()["show_fps"], true, "and leaves other tabs alone")
	# Input bindings: rebind, saved, reloaded over the defaults; settings writers keep [input] and vice versa.
	InputSetup.setup(false)
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_J
	check(InputSetup.rebind("move_left", ev), "rebind")
	eq(InputSetup.bindings("move_left", "keyboard"), [KEY_J], "the rebind replaces that kind's bindings")
	check(not InputSetup.bindings("move_left", "gamepad").is_empty(), "and keeps the gamepad's")
	GameSettings.set_value("show_net_stats", true)   # a settings writer must keep [input]
	InputSetup.setup(false)
	eq(InputSetup.bindings("move_left", "keyboard"), [KEY_A, KEY_LEFT], "setup(false) is the defaults")
	InputSetup.setup(true)
	eq(InputSetup.bindings("move_left", "keyboard"), [KEY_J], "setup(true) loads the saved rebind")
	eq(GameSettings.load_settings()["show_net_stats"], true, "bindings never drop the settings")
	var pad := InputEventJoypadMotion.new()
	pad.axis = JOY_AXIS_RIGHT_X
	pad.axis_value = 0.9
	check(InputSetup.rebind("move_right", pad), "a stick direction binds")
	eq(InputSetup.bindings("move_right", "gamepad"), ["axis:2:1"], "as axis:<n>:<sign>")
	eq(InputSetup.binding_text("gamepad", "axis:2:1"), "Right stick right", "and reads as text")
	var clash := InputEventKey.new()
	clash.physical_keycode = KEY_D
	eq(InputSetup.find_conflict("move_left", clash), "move_right", "a duplicate binding is found")
	InputSetup.reset()
	InputSetup.setup(true)
	eq(InputSetup.bindings("move_left", "keyboard"), [KEY_A, KEY_LEFT], "reset brings the defaults back")
	var cfg2 := ConfigFile.new()
	cfg2.load(FILE)
	check(not cfg2.has_section("input"), "defaults are not written")
	# Junk in [input] is ignored.
	cfg2.set_value("input", "move_left.keyboard", "not a list")
	cfg2.set_value("input", "no_such_action.keyboard", [KEY_K])
	cfg2.save(FILE)
	eq(InputSetup.load_bindings(), {}, "junk bindings are dropped")
	InputSetup.setup(false)
	GameSettings.path = old_path
	finish()
