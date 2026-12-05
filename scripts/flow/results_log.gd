class_name ResultsLog
extends RefCounted
## Every finished match's results, written to user://results/<UTC stamp>.json (docs/SPEC.md 2.6) with the build, the
## mode and the options, for playtest reports (LogPack zips the folder). Flow calls write() on match.end.

const DIR := "user://results"
## Tests point it elsewhere ("" turns it off).
static var dir := DIR


static func write(results: Dictionary, mode_id: String, opts: Dictionary) -> String:
	if dir == "":
		return ""
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var t := Time.get_datetime_dict_from_system(true)
	var stamp := "%04d%02d%02d_%02d%02d%02d_%03d" % [t["year"], t["month"], t["day"], t["hour"], t["minute"], t["second"],
		Time.get_ticks_msec() % 1000]
	var path := dir.path_join(stamp + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify({"build": BuildVersion.text(), "mode": mode_id, "opts": opts, "results": results}, "  "))
	f.close()
	return path
