class_name BuildVersion
extends RefCounted
## The build stamp shown on the menus, the pause menu and the results footer, and the string lobbies are matched on
## (with Net.PROTOCOL), so a playtest report or a screenshot says which build it came from. From babamech / cast /
## bridge-to-friendship (scripts/app/build_version.gd), extended with the semver in VERSION.
##
## build.ps1 writes `version.txt` into the project root right before each export:
##     <semver>+<yyyyMMdd>.<HHmmss UTC>.g<git short hash>[.dirty]      e.g. 0.1.0+20261205.153012.g1a2b3c4
## It is packed into the .pck (export_presets.cfg include_filter) and gitignored: an output, not source.
##
## A source or editor run always says "dev (<VERSION>)": version.txt is never cleaned up after a build, so an editor run
## would otherwise present the last export's stamp as its own.

const UNKNOWN := "unversioned"
const STAMP_PATH := "res://version.txt"
const SEMVER_PATH := "res://VERSION"


## Pure, so the awkward cases (missing file, blank file, a BOM) are testable without fixtures.
## `in_editor` is OS.has_feature("editor"): true in the editor or a source run, false in an export.
static func resolve(stamp_exists: bool, stamp_raw: String, in_editor: bool, semver_raw: String = "") -> String:
	if in_editor:
		var semver := _clean(semver_raw)
		return "dev (%s)" % (semver if semver != "" else UNKNOWN)
	var stamp := _clean(stamp_raw) if stamp_exists else ""
	return stamp if stamp != "" else UNKNOWN


## strip_edges() doesn't remove a byte-order mark (Windows PowerShell's Set-Content may write one), so it is trimmed
## explicitly. Written as a codepoint: a literal BOM is invisible and easy to delete by accident.
static func _clean(raw: String) -> String:
	return raw.strip_edges().trim_prefix(String.chr(0xFEFF)).strip_edges()


static func text() -> String:
	return resolve(FileAccess.file_exists(STAMP_PATH), _read(STAMP_PATH), OS.has_feature("editor"), _read(SEMVER_PATH))


## The semver alone ("0.1.0"), from the stamp in an export or VERSION in a source run; "" when neither says.
static func semver() -> String:
	var t := text()
	if t.begins_with("dev ("):
		t = t.trim_prefix("dev (").trim_suffix(")")
	return "" if t == UNKNOWN else t.get_slice("+", 0)


static func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


## A dim corner label that never takes clicks. Callers place it (default: bottom-left).
static func make_label() -> Label:
	var label := Label.new()
	label.name = "BuildVersion"
	label.text = "build " + text()
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	label.offset_left = 10.0
	label.offset_top = -26.0
	label.offset_bottom = -6.0
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.75, 0.72, 0.66, 0.75))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
