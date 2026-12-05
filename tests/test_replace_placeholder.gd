extends TestCase
## The placeholder game can be deleted without breaking the template (docs/SPEC.md 6.1, 10): no file outside
## scripts/game/rally/ names one of its classes or its folder, except ModeRegistry's entry and the placeholder's own
## tests, which tools/new_project.ps1 removes with it (its $PlaceholderTests list). After the rename (no rally folder) the
## same scan finds nothing at all, and a registered mode other than the placeholder exists.

const PLACEHOLDER := "res://scripts/game/rally"
const REGISTRY := "res://scripts/flow/mode_registry.gd"
const NEW_PROJECT := "res://tools/new_project.ps1"


func setup() -> void:
	var classes := _class_names(PLACEHOLDER)
	var allowed: Array[String] = [REGISTRY]
	if FileAccess.file_exists(NEW_PROJECT):
		var src := FileAccess.get_file_as_string(NEW_PROJECT)
		var m := RegEx.create_from_string("\\$PlaceholderTests = @\\(([^)]*)\\)").search(src)
		check(m != null, "new_project.ps1 lists the placeholder's tests")
		if m != null:
			for q in RegEx.create_from_string("\"([^\"]+)\"").search_all(m.get_string(1)):
				allowed.append("res://" + q.get_string(1))
		for t in allowed.slice(1):
			check(FileAccess.file_exists(t), "%s (in new_project.ps1's list) exists" % t)
	if DirAccess.dir_exists_absolute(PLACEHOLDER):
		check(not classes.is_empty(), "the placeholder declares its classes")
	var pats: Array[RegEx] = [RegEx.create_from_string(PLACEHOLDER.replace(".", "\\.") + "/")]
	for c in classes:
		pats.append(RegEx.create_from_string("\\b%s\\b" % c))
	var hits: Array[String] = []
	for root in ["res://scripts", "res://tests", "res://scenes"]:
		_scan(root, pats, allowed, hits)
	eq(hits, [] as Array[String], "only the placeholder's own files name it (or add them to new_project.ps1's list)")
	var real: Array[String] = []
	for k: String in ModeRegistry.MODES:
		real.append(k)
	check(not real.is_empty(), "ModeRegistry has a game mode (%s)" % [real])
	finish()


func _class_names(dir: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	var re := RegEx.create_from_string("(?m)^class_name\\s+(\\w+)")
	for f in d.get_files():
		if f.get_extension() == "gd":
			var m := re.search(FileAccess.get_file_as_string(dir.path_join(f)))
			if m != null:
				out.append(m.get_string(1))
	return out


func _scan(dir: String, pats: Array[RegEx], allowed: Array[String], hits: Array[String]) -> void:
	if dir == PLACEHOLDER:
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_scan(dir.path_join(sub), pats, allowed, hits)
	for f in d.get_files():
		var path := dir.path_join(f)
		if not (f.get_extension() in ["gd", "tscn", "tres"]) or allowed.has(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		for p in pats:
			if p.search(text) != null:
				hits.append("%s: %s" % [path, p.get_pattern()])
				break
