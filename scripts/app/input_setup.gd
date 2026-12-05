class_name InputSetup
extends RefCounted
## Input actions, registered in code (docs/SPEC.md 2.3; flap / cast / Ballista: physical keycodes), so project.godot stays
## readable. Rebinds are layered over these defaults and saved in the [input] section of the settings file
## (project_deep_space's remapping, saved to user://, never res://). Loading the bindings is skipped under --run-test.
##
## ACTIONS lists every remappable action: the game's own first (edit them for your game: the placeholder moves a paddle
## along one axis), then the template's. Each has a label and default keyboard / mouse / gamepad bindings.
## Gamepad buttons are named the Xbox way.

const KINDS := ["keyboard", "mouse", "gamepad"]

## action -> {label, keyboard: [physical keycodes], mouse: [buttons], gamepad: [buttons or "axis:<n>:<sign>"]}
const ACTIONS := {
	# The game's (Rally's paddle).
	"move_left": {"label": "Move left", "keyboard": [KEY_A, KEY_LEFT], "mouse": [], "gamepad": ["axis:0:-1", JOY_BUTTON_DPAD_LEFT]},
	"move_right": {"label": "Move right", "keyboard": [KEY_D, KEY_RIGHT], "mouse": [], "gamepad": ["axis:0:1", JOY_BUTTON_DPAD_RIGHT]},
	# The template's.
	"pause": {"label": "Pause menu", "keyboard": [KEY_ESCAPE], "mouse": [], "gamepad": [JOY_BUTTON_START]},
	"show_hints": {"label": "Key hints", "keyboard": [KEY_F1], "mouse": [], "gamepad": [JOY_BUTTON_BACK]},
	"dev_overlay": {"label": "Dev overlay (FPS, net)", "keyboard": [KEY_F3], "mouse": [], "gamepad": []},
	"net_mark": {"label": "Mark a bad moment (telemetry)", "keyboard": [KEY_F4], "mouse": [], "gamepad": []},
}
const SECTION := "input"
const DEADZONE := 0.35

const PAD_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y", JOY_BUTTON_BACK: "View",
	JOY_BUTTON_GUIDE: "Guide", JOY_BUTTON_START: "Menu", JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_DPAD_UP: "D-pad up",
	JOY_BUTTON_DPAD_DOWN: "D-pad down", JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
}
const AXIS_NAMES := {JOY_AXIS_LEFT_X: "Left stick", JOY_AXIS_LEFT_Y: "Left stick", JOY_AXIS_RIGHT_X: "Right stick",
	JOY_AXIS_RIGHT_Y: "Right stick", JOY_AXIS_TRIGGER_LEFT: "LT", JOY_AXIS_TRIGGER_RIGHT: "RT"}


## Register every action with its defaults, then layer the saved rebinds on top (unless `load_saved` is false).
static func setup(load_saved: bool = true) -> void:
	for action: String in ACTIONS:
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
		else:
			InputMap.add_action(action, DEADZONE)
		for kind: String in KINDS:
			for ev: InputEvent in default_events(action, kind):
				InputMap.action_add_event(action, ev)
	if load_saved:
		var saved := load_bindings()
		for action: String in saved:
			for kind: String in saved[action]:
				set_binding(action, kind, saved[action][kind])


## The default events of one kind for an action.
static func default_events(action: String, kind: String) -> Array[InputEvent]:
	var out: Array[InputEvent] = []
	for b: Variant in ACTIONS[action].get(kind, []):
		var ev := make_event(kind, b)
		if ev != null:
			out.append(ev)
	return out


## An event from a binding value: a physical keycode, a mouse button, a pad button or "axis:<n>:<sign>".
static func make_event(kind: String, b: Variant) -> InputEvent:
	match kind:
		"keyboard":
			if b is int and int(b) > 0:
				var k := InputEventKey.new()
				k.physical_keycode = int(b) as Key
				return k
		"mouse":
			if b is int and int(b) > 0:
				var m := InputEventMouseButton.new()
				m.button_index = int(b) as MouseButton
				return m
		"gamepad":
			if b is int and int(b) >= 0:
				var j := InputEventJoypadButton.new()
				j.button_index = int(b) as JoyButton
				return j
			if b is String and str(b).begins_with("axis:"):
				var p := str(b).split(":")
				if p.size() == 3 and p[1].is_valid_int() and p[2].is_valid_int():
					var a := InputEventJoypadMotion.new()
					a.axis = int(p[1]) as JoyAxis
					a.axis_value = signf(float(p[2]))
					return a
	return null


## The binding value of an event (the inverse of make_event), or null for an event that can't be bound.
static func binding_of(ev: InputEvent) -> Variant:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		return int(k.physical_keycode) if k.physical_keycode != KEY_NONE else int(k.keycode)
	if ev is InputEventMouseButton:
		return int((ev as InputEventMouseButton).button_index)
	if ev is InputEventJoypadButton:
		return int((ev as InputEventJoypadButton).button_index)
	if ev is InputEventJoypadMotion:
		var a := ev as InputEventJoypadMotion
		if absf(a.axis_value) < 0.5:
			return null
		return "axis:%d:%d" % [a.axis, 1 if a.axis_value > 0.0 else -1]
	return null


static func kind_of(ev: InputEvent) -> String:
	if ev is InputEventKey:
		return "keyboard"
	if ev is InputEventMouseButton:
		return "mouse"
	if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
		return "gamepad"
	return ""


## The action's current bindings of one kind.
static func bindings(action: String, kind: String) -> Array:
	var out := []
	if not InputMap.has_action(action):
		return out
	for ev: InputEvent in InputMap.action_get_events(action):
		if kind_of(ev) == kind:
			var b: Variant = binding_of(ev)
			if b != null:
				out.append(b)
	return out


## Replace the action's bindings of one kind (other kinds untouched).
static func set_binding(action: String, kind: String, values: Array) -> void:
	if not InputMap.has_action(action) or not KINDS.has(kind):
		return
	for ev: InputEvent in InputMap.action_get_events(action):
		if kind_of(ev) == kind:
			InputMap.action_erase_event(action, ev)
	for b: Variant in values:
		var ev := make_event(kind, b)
		if ev != null:
			InputMap.action_add_event(action, ev)


## Rebind: `ev` becomes the action's only binding of its kind; saved at once.
static func rebind(action: String, ev: InputEvent) -> bool:
	var kind := kind_of(ev)
	var b: Variant = binding_of(ev)
	if kind == "" or b == null or not ACTIONS.has(action):
		return false
	set_binding(action, kind, [b])
	save_bindings()
	return true


## Another action already using this binding (warn on duplicates), or "".
static func find_conflict(action: String, ev: InputEvent) -> String:
	var kind := kind_of(ev)
	var b: Variant = binding_of(ev)
	for other: String in ACTIONS:
		if other != action and bindings(other, kind).has(b):
			return other
	return ""


## Back to the defaults: one kind, or every kind with kind "".
static func reset(kind: String = "") -> void:
	for action: String in ACTIONS:
		for k: String in KINDS:
			if kind == "" or k == kind:
				var vals := []
				for ev: InputEvent in default_events(action, k):
					vals.append(binding_of(ev))
				set_binding(action, k, vals)
	save_bindings()


## Saved rebinds: action -> kind -> [values]; only actions and kinds that differ from the defaults are written.
static func load_bindings() -> Dictionary:
	var out := {}
	var cfg := ConfigFile.new()
	if cfg.load(GameSettings.path) != OK or not cfg.has_section(SECTION):
		return out
	for key: String in cfg.get_section_keys(SECTION):
		var parts := key.split(".")
		var v: Variant = cfg.get_value(SECTION, key)
		if parts.size() != 2 or not ACTIONS.has(parts[0]) or not KINDS.has(parts[1]) or not (v is Array):
			continue
		var clean := []
		for b: Variant in v:
			if make_event(parts[1], b) != null:
				clean.append(b)
		if not out.has(parts[0]):
			out[parts[0]] = {}
		out[parts[0]][parts[1]] = clean
	return out


static func save_bindings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(GameSettings.path)
	if cfg.has_section(SECTION):
		cfg.erase_section(SECTION)
	for action: String in ACTIONS:
		for kind: String in KINDS:
			var now := bindings(action, kind)
			var def := []
			for ev: InputEvent in default_events(action, kind):
				def.append(binding_of(ev))
			if now != def:
				cfg.set_value(SECTION, "%s.%s" % [action, kind], now)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(GameSettings.path.get_base_dir()))
	cfg.save(GameSettings.path)


## A binding as text: "A", "Left", "Mouse 1", "LB", "Left stick right".
static func binding_text(kind: String, b: Variant) -> String:
	match kind:
		"keyboard":
			return OS.get_keycode_string(int(b) as Key) if b is int else "?"
		"mouse":
			return "Mouse %d" % int(b) if b is int else "?"
		"gamepad":
			if b is int:
				return PAD_NAMES.get(int(b), "Button %d" % int(b))
			var p := str(b).split(":")
			if p.size() == 3:
				var axis := int(p[1])
				var dir := ""
				if axis == JOY_AXIS_LEFT_X or axis == JOY_AXIS_RIGHT_X:
					dir = " left" if int(p[2]) < 0 else " right"
				elif axis == JOY_AXIS_LEFT_Y or axis == JOY_AXIS_RIGHT_Y:
					dir = " up" if int(p[2]) < 0 else " down"
				return str(AXIS_NAMES.get(axis, "Axis %d" % axis)) + dir
	return "?"


## Every binding of one kind for an action as text ("" = unbound).
static func action_text(action: String, kind: String) -> String:
	var parts: Array[String] = []
	for b: Variant in bindings(action, kind):
		parts.append(binding_text(kind, b))
	return ", ".join(parts)
