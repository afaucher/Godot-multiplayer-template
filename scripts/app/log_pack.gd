class_name LogPack
extends RefCounted
## "Pack logs for a bug report" (docs/SPEC.md 8.6; cast's pack_logs, in GDScript so it works on Windows and Linux).
## Zips the Godot logs, the net telemetry, the results, settings.cfg and the build stamp into
## user://bug_reports/<Game>_logs_v<version>_<UTC time>.zip and returns its absolute path ("" on failure).
## tools/release/pack_logs.ps1 does the same from outside the game (shipped beside the exe).

const SOURCES := ["user://logs", "user://net", "user://results"]
const FILES := ["user://settings.cfg", "res://version.txt"]
const OUT_DIR := "user://bug_reports"
const MAX_FILE_BYTES := 32 * 1024 * 1024


static func file_name(game: String, version: String, utc: Dictionary) -> String:
	var safe := game.validate_filename().replace(" ", "_")
	var v := version.validate_filename().replace(" ", "_").replace("+", "_")
	return "%s_logs_v%s_%04d%02d%02d_%02d%02d%02d.zip" % [safe, v, utc["year"], utc["month"], utc["day"], utc["hour"],
		utc["minute"], utc["second"]]


static func pack() -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var game := str(ProjectSettings.get_setting("application/config/name", "Game"))
	var out := ProjectSettings.globalize_path(OUT_DIR.path_join(file_name(game, BuildVersion.text(), Time.get_datetime_dict_from_system(true))))
	var zip := ZIPPacker.new()
	if zip.open(out) != OK:
		return ""
	var n := 0
	for dir: String in SOURCES:
		n += _add_dir(zip, dir, dir.trim_prefix("user://"))
	for f: String in FILES:
		if FileAccess.file_exists(f):
			n += _add_file(zip, f, f.get_file())
	zip.close()
	print("[App] packed %d files into %s" % [n, out])
	return out


static func _add_dir(zip: ZIPPacker, dir: String, prefix: String) -> int:
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	var n := 0
	for f in d.get_files():
		n += _add_file(zip, dir.path_join(f), prefix.path_join(f))
	for sub in d.get_directories():
		n += _add_dir(zip, dir.path_join(sub), prefix.path_join(sub))
	return n


static func _add_file(zip: ZIPPacker, path: String, entry: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_FILE_BYTES:
		return 0
	if zip.start_file(entry) != OK:
		return 0
	zip.write_file(f.get_buffer(f.get_length()))
	zip.close_file()
	return 1
