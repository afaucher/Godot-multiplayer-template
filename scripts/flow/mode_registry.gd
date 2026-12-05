class_name ModeRegistry
extends RefCounted
## The game modes this build offers (docs/SPEC.md 6). The first one is the default. A game made from the template
## replaces the placeholder entry with its own (tools/new_project.ps1 does it). Tests register the stub mode at run time.

const MODES := {
	"rally": "res://scripts/game/rally/mode.gd",
}

static var _extra: Dictionary = {}


## Tests: add a mode for this process (the stub, test_support/stub_mode.gd).
static func register(mode_id: String, path: String) -> void:
	_extra[mode_id] = path


static func ids() -> Array[String]:
	var out: Array[String] = []
	for k: String in MODES:
		if ResourceLoader.exists(MODES[k]):
			out.append(k)
	for k: String in _extra:
		if not out.has(k):
			out.append(k)
	return out


static func default_id() -> String:
	var all := ids()
	return all[0] if not all.is_empty() else ""


static func has(mode_id: String) -> bool:
	return ids().has(mode_id)


## A fresh instance, or null for an unknown id.
static func create(mode_id: String) -> GameMode:
	var path := str(_extra.get(mode_id, MODES.get(mode_id, "")))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var script: Script = load(path)
	return script.new() as GameMode if script != null else null
