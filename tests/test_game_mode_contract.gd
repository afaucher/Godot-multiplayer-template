extends TestCase
## The GameMode contract (docs/SPEC.md 6, 6.1), for EVERY registered mode (the placeholder, the stub, your game):
## build + checksum deterministic for a seed (and different for another seed), schemas valid, results() matching
## stats_schema(), a late_join_state() -> apply_late_join() round trip giving the same checksum and public_state(), and a
## bot for every seat. Runs a short solo match of each mode so results() has something to report. In the template it
## also checks the skeleton mode tools/new_project.ps1 writes for a new game (tools/new_project/skeleton_mode.gd.tmpl).

const REALTIME := true
const TEST_TIMEOUT := 90
const TYPES := ["bool", "int", "enum", "float"]
const SKELETON := "res://tools/new_project/skeleton_mode.gd.tmpl"
const SKELETON_OUT := "user://contract_skeleton/mode.gd"


func setup() -> void:
	use_wall_clock(85.0)
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")
	_register_skeleton()
	var ids := ModeRegistry.ids()
	check(ids.has("stub"), "the stub is registered")
	check(ids.size() >= 2, "the placeholder game is registered too (%s)" % [ids])
	for mode_id in ids:
		await _check_mode(mode_id)
	finish()


## The skeleton as new_project.ps1 writes it (its class_name line dropped: it is checked here under another name).
func _register_skeleton() -> void:
	if not FileAccess.file_exists(SKELETON):
		return
	var src := FileAccess.get_file_as_string(SKELETON)
	src = src.replace("__CLASS__", "SkeletonCheck").replace("__ID__", "skeleton").replace("__TITLE__", "Skeleton")
	var lines := Array(src.split("\n")).filter(func(l: String) -> bool: return not l.begins_with("class_name "))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SKELETON_OUT.get_base_dir()))
	var f := FileAccess.open(SKELETON_OUT, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	ModeRegistry.register("skeleton", SKELETON_OUT)


func _check_mode(mode_id: String) -> void:
	var a := ModeRegistry.create(mode_id)
	if not check(a != null, "%s: creates" % mode_id):
		return
	eq(a.id(), mode_id, "%s: id() matches its registry key" % mode_id)
	check(a.display_name() != "", "%s: has a display name" % mode_id)
	_check_schema(mode_id, a.options_schema(), true)
	_check_schema(mode_id, a.profile_schema(), true)
	var stats := a.stats_schema()
	check(not stats.is_empty(), "%s: has at least one stat" % mode_id)
	for st: Dictionary in stats:
		check(st.has("id") and st.has("label") and ["high", "low"].has(str(st.get("better", ""))), "%s: stat %s is complete" % [mode_id, st])
	# Determinism: two builds from the same inputs agree; another seed differs.
	var seats := NetSeats.new().to_array()
	var opts := a.merged_opts({})
	var ra := a.build(1234, opts, seats)
	var b := ModeRegistry.create(mode_id)
	var rb := b.build(1234, opts, seats)
	eq(a.checksum(), b.checksum(), "%s: the same seed builds the same arena" % mode_id)
	var c := ModeRegistry.create(mode_id)
	var rc := c.build(999, opts, seats)
	check(c.checksum() != a.checksum(), "%s: another seed builds another checksum" % mode_id)
	for r: Node in [ra, rb, rc]:
		r.free()
	# A bot for every seat.
	for seat in Session.MAX_SEATS:
		var bot := a.make_bot(seat)
		check(bot is Node, "%s: a bot for seat %d" % [mode_id, seat])
		bot.free()
	# A short solo match: results and the late-join round trip.
	await _solo_match(mode_id)


func _solo_match(mode_id: String) -> void:
	Session.start_solo()
	var o := ModeRegistry.create(mode_id).merged_opts({})
	o["mode"] = mode_id
	Session.set_opts(o)
	Session.match_net.start_countdown()
	if not await wait_wall(func() -> bool: return Session.match_net.state == NetMatch.PLAYING and Flow.started, 8.0, "%s starts" % mode_id):
		Session.leave()
		return
	await wait_wall(func() -> bool: return Session.host_time() > Session.match_net.start_at + 1.0, 5.0, "a second of play")
	var m := Flow.mode
	var late := m.late_join_state()
	check(not late.is_empty(), "%s: late_join_state() has something" % mode_id)
	var twin := ModeRegistry.create(mode_id)
	var root := twin.build(int(Flow.params["seed"]), twin.merged_opts(Flow.params["opts"]), Flow.params["seats"])
	add_child(root)
	twin.apply_late_join(late)
	eq(twin.checksum(), m.checksum(), "%s: a late joiner has the same arena" % mode_id)
	eq(JSON.stringify(twin.public_state()), JSON.stringify(m.public_state()), "%s: and shows the same public state" % mode_id)
	root.free()
	var r := m.results()
	for k in ["outcome", "winner_seats", "placements", "stats", "length_s"]:
		check(r.has(k), "%s: results() has %s" % [mode_id, k])
	for st: Dictionary in m.stats_schema():
		var per: Dictionary = (r.get("stats", {}) as Dictionary).get(st["id"], {})
		eq(per.size(), Session.MAX_SEATS, "%s: stat %s has a value for every seat" % [mode_id, st["id"]])
	eq((r.get("placements", []) as Array).size(), Session.MAX_SEATS, "%s: every seat is placed" % mode_id)
	eq(m.hud_scoreline(m.public_state()).size(), Session.MAX_SEATS, "%s: the HUD strip has every seat" % mode_id)
	Session.leave()
	await get_tree().process_frame


func _check_schema(mode_id: String, schema: Array[Dictionary], _options: bool) -> void:
	for o: Dictionary in schema:
		var ok := o.has("key") and o.has("label") and o.has("default") and TYPES.has(str(o.get("type", "")))
		if str(o.get("type", "")) == "enum":
			ok = ok and (o.get("choices", []) as Array).has(o["default"])
		if str(o.get("type", "")) in ["int", "float"]:
			ok = ok and o.has("min") and o.has("max") and float(o["default"]) >= float(o["min"]) and float(o["default"]) <= float(o["max"])
		check(ok, "%s: schema entry is valid: %s" % [mode_id, o])
