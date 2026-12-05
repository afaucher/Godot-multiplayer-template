class_name GameSettings
extends RefCounted
## The player's settings (docs/SPEC.md 2.3; persistence model from babamech). One ConfigFile at user://settings.cfg
## (`--settings-file` points tests and each `run.ps1 -Crew` window elsewhere). Static, not an autoload.
##
## Writers load, set their keys and save, so independent features never overwrite each other's keys: set_value() for one
## key, InputSetup for the [input] section (it never touches the others and these functions never touch [input]).
## On load each value is type-checked against its default and sanitized; unknown keys are dropped; a broken file gives
## the defaults. Every change applies live (apply()); there is no Apply button.

const DEFAULT_PATH := "user://settings.cfg"
const DEFAULTS := {
	# Profile
	"player_name": "",          # "" = the Steam persona (or "Player")
	"color": 0,                 # Palette.CHOICES index: the preferred seat colour
	# Video
	"fullscreen": false,
	"resolution": "",           # "WxH" windowed size; "" = the project's window
	"vsync": true,
	"msaa": 0,                  # 0 off, 1 2x, 2 4x (2D)
	"max_fps": 0,               # 0 = unlimited (vsync still caps)
	# Audio (0..1 linear on the buses of default_bus_layout.tres)
	"master": 0.8,
	"music": 0.6,
	"sfx": 0.8,
	"ui": 0.7,
	"mute_unfocused": false,
	# Gameplay & accessibility
	"ui_scale_floor": 1.0,      # UiScale: text never draws smaller than this on a small window
	"screen_shake": true,
	"colorblind_palette": false,
	"show_fps": false,
	"show_net_stats": false,
	# Network
	"lobby_type": "friends",    # friends / public / invite (SteamLobby.TYPES)
	"link_sim": "off",          # off / coast / rough: the simulated link when this machine hosts (Diagnostics)
}
const SECTIONS := {
	"player_name": "profile", "color": "profile",
	"fullscreen": "video", "resolution": "video", "vsync": "video", "msaa": "video", "max_fps": "video",
	"master": "audio", "music": "audio", "sfx": "audio", "ui": "audio", "mute_unfocused": "audio",
	"ui_scale_floor": "gameplay", "screen_shake": "gameplay", "colorblind_palette": "gameplay", "show_fps": "gameplay",
	"show_net_stats": "gameplay",
	"lobby_type": "network", "link_sim": "network",
}
## The keys each tab's "Reset to defaults" resets.
const TABS := {
	"profile": ["player_name", "color"],
	"video": ["fullscreen", "resolution", "vsync", "msaa", "max_fps"],
	"audio": ["master", "music", "sfx", "ui", "mute_unfocused"],
	"gameplay": ["ui_scale_floor", "screen_shake", "colorblind_palette", "show_fps", "show_net_stats"],
	"network": ["lobby_type", "link_sim"],
}
const LOBBY_TYPES := ["friends", "public", "invite"]
const LINK_PRESETS := ["off", "coast", "rough"]
const MAX_FPS_CHOICES := [0, 30, 60, 90, 120, 144, 165, 240]
const UI_SCALE_FLOORS := [0.75, 1.0, 1.25, 1.5]
const BUSES := {"master": "Master", "music": "Music", "sfx": "SFX", "ui": "UI"}
const NAME_MAX := 24

## The project's window ("" resolution) and the smallest offered.
const DEFAULT_WINDOW := Vector2i(1600, 900)
const MIN_WINDOW := Vector2i(1024, 576)
const RESOLUTIONS := [Vector2i(1024, 576), Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1366, 768),
	Vector2i(1440, 900), Vector2i(1600, 900), Vector2i(1680, 1050), Vector2i(1920, 1080), Vector2i(1920, 1200),
	Vector2i(2560, 1080), Vector2i(2560, 1440), Vector2i(3440, 1440), Vector2i(3840, 2160)]

static var path := DEFAULT_PATH
static var _applied_res := ""


## Every key: saved values over the defaults, each sanitized.
static func load_settings() -> Dictionary:
	var out := DEFAULTS.duplicate(true)
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return out
	for k: String in DEFAULTS:
		out[k] = sanitize(k, cfg.get_value(SECTIONS[k], k, DEFAULTS[k]))
	return out


## One value checked against its default's type and range; anything wrong gives the default.
static func sanitize(key: String, v: Variant) -> Variant:
	var d: Variant = DEFAULTS[key]
	if d is float and v is int:
		v = float(v)
	if typeof(v) != typeof(d):
		return d
	match key:
		"player_name":
			return str(v).strip_edges().left(NAME_MAX)
		"color":
			return int(v) if int(v) >= 0 and int(v) < Palette.CHOICES.size() else d
		"msaa":
			return clampi(int(v), 0, 2)
		"max_fps":
			return int(v) if MAX_FPS_CHOICES.has(int(v)) else d
		"master", "music", "sfx", "ui":
			return clampf(float(v), 0.0, 1.0)
		"ui_scale_floor":
			return clampf(float(v), 0.5, 2.0)
		"lobby_type":
			return v if LOBBY_TYPES.has(v) else d
		"link_sim":
			return v if LINK_PRESETS.has(v) else d
		"resolution":
			var r := parse_resolution(str(v))
			return resolution_id(r) if r != Vector2i.ZERO else ""
	return v


## Write `d`'s keys (sanitized) into the file, keeping every other section ([input]) as it is.
static func save_settings(d: Dictionary) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(path)   # keep the sections others own
	for k: String in DEFAULTS:
		cfg.set_value(SECTIONS[k], k, sanitize(k, d.get(k, DEFAULTS[k])))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var err := cfg.save(path)
	if err != OK:
		push_warning("[Settings] could not save %s (error %d)" % [path, err])
	return err == OK


## Change one key, save, and return the settings.
static func set_value(key: String, value: Variant) -> Dictionary:
	var d := load_settings()
	d[key] = sanitize(key, value)
	save_settings(d)
	return d


## Put a tab's keys back to their defaults.
static func reset_tab(tab: String) -> Dictionary:
	var d := load_settings()
	for k: String in TABS.get(tab, []):
		d[k] = DEFAULTS[k]
	save_settings(d)
	return d


## Push the settings to the engine and the session. `window` false leaves the window alone (tests, screenshots).
static func apply(d: Dictionary, window: bool = true) -> void:
	for k: String in BUSES:
		var i := AudioServer.get_bus_index(BUSES[k])
		if i >= 0:
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(float(d[k]), 0.0001)))
			AudioServer.set_bus_mute(i, float(d[k]) <= 0.001)
	Palette.colorblind = bool(d["colorblind_palette"])
	Engine.max_fps = int(d["max_fps"])
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var s := tree.root.get_node_or_null("Session") as NetSession
		if s != null:
			s.lobby_type = str(d["lobby_type"])
			if not s.online():
				s.link_preset = str(d["link_sim"])
			var n := player_name(d)
			if n != s.player_name or int(d["color"]) != s.player_color:
				s.set_profile(n, int(d["color"]))
		var audio := tree.root.get_node_or_null("Audio") as AudioDirector
		if audio != null:
			audio.mute_unfocused = bool(d["mute_unfocused"])
		UiScale.apply(tree.root, float(d["ui_scale_floor"]))
		tree.root.msaa_2d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][int(d["msaa"])]
	if DisplayServer.get_name() == "headless" or not window:
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(d["vsync"]) else DisplayServer.VSYNC_DISABLED)
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if bool(d["fullscreen"]) else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)
	_apply_resolution(str(d["resolution"]), bool(d["fullscreen"]))


## The name this player goes by: the setting, else the Steam persona, else "Player".
static func player_name(d: Dictionary) -> String:
	var n := str(d.get("player_name", "")).strip_edges()
	return n if n != "" else SteamIdentity.player_name("Player")


# --- Resolution ------------------------------------------------------------------------------------------------------

static func parse_resolution(s: String) -> Vector2i:
	var parts := s.to_lower().split("x")
	if parts.size() != 2 or not parts[0].strip_edges().is_valid_int() or not parts[1].strip_edges().is_valid_int():
		return Vector2i.ZERO
	var r := Vector2i(int(parts[0]), int(parts[1]))
	return r if r.x >= MIN_WINDOW.x and r.y >= MIN_WINDOW.y and r.x <= 16384 and r.y <= 16384 else Vector2i.ZERO


static func resolution_id(r: Vector2i) -> String:
	return "%dx%d" % [r.x, r.y]


## The sizes offered on a `screen`-sized display: those that fit, smallest first.
static func resolution_list(screen: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for r: Vector2i in RESOLUTIONS:
		if r.x <= screen.x and r.y <= screen.y:
			out.append(r)
	return out


static func screen_size() -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return Vector2i(1920, 1080)
	return DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())


static func _apply_resolution(res: String, fullscreen: bool) -> void:
	if fullscreen or res == _applied_res:
		return
	_applied_res = res
	var screen := screen_size()
	var size := parse_resolution(res)
	if size == Vector2i.ZERO:
		size = DEFAULT_WINDOW
	size = Vector2i(mini(size.x, screen.x), mini(size.y, screen.y))
	var cur := DisplayServer.window_get_current_screen()
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(DisplayServer.screen_get_position(cur) + (screen - size) / 2)
