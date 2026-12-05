extends TestCase
## The networking contract lint (docs/networking.md section 5; ported from babamech / cast test_net_contract, their
## sections 2-3). It keeps new code from quietly breaking the owner-authority model. Sections arrive with what they check:
## net_fields() declarations, stream carriers and the late-join table come with scripts/net/session/ (M2) and gameplay
## (M3/M4).
##
## A. Lint: source patterns that break the model (RULES). Most apply outside scripts/net/; the transport rules (no
##    unreliable_ordered, no high-level sync) apply everywhere, and NET_RULES hold scripts/net/ to the wire contract.
##    An allowlist entry needs a written reason, and adding one is a design decision to report, not a way to pass.
## B. The lint is run against lines that must fail (LINT_SAMPLES) and lines it must leave alone (LINT_CLEAN), so a broken
##    regex can't pass silently.
## C. Core isolation (rule 7): scripts/net/core/ references no class_name declared outside scripts/net/, so the core layer
##    can be re-copied from (and offered back to) other projects byte for byte (docs/net-provenance.md).

const SCAN_DIR := "res://scripts/"
const NET_DIR := "res://scripts/net/"
const CORE_DIR := "res://scripts/net/core/"

## [id, regex, message, {path: reason} allowlist, scope]. Scope "outside_net" (default) skips scripts/net/.
var RULES := [
	["unreliable_ordered", "unreliable_ordered|TRANSFER_MODE_UNRELIABLE_ORDERED",
		"GodotSteam sends unreliable_ordered as RELIABLE. Use unreliable + our own sequence numbers (NetWire).", {}, "everywhere"],
	["net_calls", "@rpc|\\brpc(_id)?\\(|send_bytes\\(|multiplayer_peer|ENetMultiplayerPeer",
		"Network calls live in scripts/net/ only. Ask Net / Session.", {}],
	["steam_api", "get_singleton\\(\\s*\"Steam\"|ClassDB\\.\\w+\\(\\s*\"Steam|\\bSteam\\.\\w+\\(|SteamMultiplayerPeer",
		"Steam is reached only from scripts/net/. Ask Session instead.", {}],
	["high_level_sync", "MultiplayerSynchronizer|MultiplayerSpawner",
		"No MultiplayerSynchronizer / MultiplayerSpawner: owned actors stream through NetStream (docs/networking.md).", {}, "everywhere"],
	["global_random", "(?<![\\w.])(randf|randi|randf_range|randi_range|randfn|randomize)\\(",
		"No global randomness: gameplay rolls use the match-seeded RNG, looks their own.", {}],
]

## scripts/net/ only: [id, trigger regex, required regex, message]. A line matching the trigger must match the requirement.
var NET_RULES := [
	["send_bytes_mode", "send_bytes\\(", "TRANSFER_MODE_UNRELIABLE\\b(?!_ORDERED)",
		"send_bytes is for unreliable, sequence-numbered packets: name TRANSFER_MODE_UNRELIABLE (its default is reliable)."],
	["rpc_reliable", "@rpc\\(", "\"reliable\"",
		"An @rpc is a reliable event; motion goes through send_bytes (NetWire)."],
]

const LINT_SAMPLES := [
	["res://scripts/ui/x.gd", "var s: Object = Engine.get_singleton(\"Steam\")", "steam_api"],
	["res://scripts/ui/x.gd", "var p := ClassDB.instantiate(\"SteamMultiplayerPeer\")", "steam_api"],
	["res://scripts/ui/x.gd", "Steam.run_callbacks()", "steam_api"],
	["res://scripts/ui/x.gd", "foo.rpc_id(1, 2)", "net_calls"],
	["res://scripts/game/x.gd", "var e := ENetMultiplayerPeer.new()", "net_calls"],
	["res://scripts/game/x.gd", "multiplayer.multiplayer_peer = p", "net_calls"],
	["res://scripts/game/x.gd", "var r := randf()", "global_random"],
	["res://scripts/game/x.gd", "randomize()", "global_random"],
	["res://scripts/net/x.gd", "@rpc(\"any_peer\", \"unreliable_ordered\")", "unreliable_ordered"],
	["res://scripts/net/x.gd", "@rpc(\"any_peer\", \"unreliable\")", "rpc_reliable"],
	["res://scripts/net/x.gd", "var n := MultiplayerSynchronizer.new()", "high_level_sync"],
	["res://scripts/net/x.gd", "mp.send_bytes(b, 1)", "send_bytes_mode"],
	["res://scripts/net/x.gd", "mp.send_bytes(b, 1, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED)", "send_bytes_mode"],
]
const LINT_CLEAN := [
	["res://scripts/net/x.gd", "mp.send_bytes(b, 1, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, 2)"],
	["res://scripts/net/x.gd", "@rpc(\"any_peer\", \"call_remote\", \"reliable\", 1)"],
	["res://scripts/net/x.gd", "var s: Object = Engine.get_singleton(\"Steam\")"],
	["res://scripts/ui/x.gd", "label.text = \"Steam not running\""],
	["res://scripts/game/x.gd", "var r := rng.randf()"],
	["res://scripts/game/x.gd", "x = 1  # randf() in a comment"],
]


func setup() -> void:
	var scripts := all_scripts(SCAN_DIR)
	check(scripts.size() >= 3, "found the scripts (%d)" % scripts.size())
	_check_lint_samples()
	_check_lint(scripts)
	_check_core_isolation(scripts)
	finish()


func _compiled() -> Array:
	var out := []
	for r: Array in RULES:
		var re := RegEx.new()
		re.compile(r[1])
		out.append([r[0], re, r[2], r[3], r[4] if r.size() > 4 else "outside_net"])
	return out


func _compiled_net() -> Array:
	var out := []
	for r: Array in NET_RULES:
		var t := RegEx.new()
		t.compile(r[1])
		var q := RegEx.new()
		q.compile(r[2])
		out.append([r[0], t, q, r[3]])
	return out


## "rule_id: message" for every rule `code` (one line, comment already stripped) breaks in file `p`.
func violations(p: String, code: String, compiled: Array, compiled_net: Array) -> Array[String]:
	var out: Array[String] = []
	var in_net := p.begins_with(NET_DIR)
	for r: Array in compiled:
		if r[4] == "outside_net" and in_net:
			continue
		if (r[3] as Dictionary).has(p):
			continue
		if (r[1] as RegEx).search(code) != null:
			out.append("%s: %s" % [r[0], r[2]])
	if in_net:
		for r: Array in compiled_net:
			if (r[1] as RegEx).search(code) != null and (r[2] as RegEx).search(code) == null:
				out.append("%s: %s" % [r[0], r[3]])
	return out


func _check_lint(paths: Array[String]) -> void:
	var compiled := _compiled()
	var compiled_net := _compiled_net()
	for p in paths:
		var lines := FileAccess.get_file_as_string(p).split("\n")
		for i in lines.size():
			var code := strip_comment(lines[i])
			for v in violations(p, code, compiled, compiled_net):
				check(false, "%s:%d %s\n    %s" % [p, i + 1, v, lines[i].strip_edges()])


func _check_lint_samples() -> void:
	var compiled := _compiled()
	var compiled_net := _compiled_net()
	for s: Array in LINT_SAMPLES:
		var hits := violations(s[0], strip_comment(s[1]), compiled, compiled_net)
		check(hits.any(func(h: String) -> bool: return h.begins_with(s[2] + ":")), "lint must flag (%s) %s" % [s[2], s[1]])
	for s: Array in LINT_CLEAN:
		var hits := violations(s[0], strip_comment(s[1]), compiled, compiled_net)
		check(hits.is_empty(), "lint must not flag %s: %s" % [s[1], hits])


## Rule 7: no file in scripts/net/core/ names a class declared outside scripts/net/.
func _check_core_isolation(paths: Array[String]) -> void:
	var outside: Array[String] = []
	var decl := RegEx.new()
	decl.compile("(?m)^class_name\\s+(\\w+)")
	for p in paths:
		if p.begins_with(NET_DIR):
			continue
		for m in decl.search_all(FileAccess.get_file_as_string(p)):
			outside.append(m.get_string(1))
	check(outside.has("BuildVersion"), "class scan sees app classes (BuildVersion)")
	# Self-check: the scan below must catch a reference.
	check(not core_refs("var v := BuildVersion.text()", outside).is_empty(), "core isolation flags BuildVersion.text()")
	check(core_refs("var v := version  # BuildVersion in a comment", outside).is_empty(), "core isolation ignores comments")
	for p in paths:
		if not p.begins_with(CORE_DIR):
			continue
		var lines := FileAccess.get_file_as_string(p).split("\n")
		for i in lines.size():
			for name in core_refs(lines[i], outside):
				check(false, "%s:%d core references %s (outside scripts/net/): pass it in instead" % [p, i + 1, name])


func core_refs(line: String, names: Array[String]) -> Array[String]:
	var code := strip_comment(line)
	var out: Array[String] = []
	for n in names:
		var re := RegEx.new()
		re.compile("\\b%s\\b" % n)
		if re.search(code) != null:
			out.append(n)
	return out


## The line without its # comment (a # inside a string is kept).
static func strip_comment(line: String) -> String:
	var quote := ""
	var i := 0
	while i < line.length():
		var ch := line[i]
		if quote != "":
			if ch == "\\":
				i += 1
			elif ch == quote:
				quote = ""
		elif ch == "\"" or ch == "'":
			quote = ch
		elif ch == "#":
			return line.substr(0, i)
		i += 1
	return line


static func all_scripts(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(all_scripts(dir + d + "/"))
	return out
