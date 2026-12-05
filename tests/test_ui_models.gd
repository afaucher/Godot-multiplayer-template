extends TestCase
## The UI's pure parts: HudModel (clock, outcome text, the strip), ResultsStats (leaders, seat holders), the lobby's
## schema-driven options (MatchOptionsPanel.complete), MainMenu.parse_address, LogPack.file_name and the Audio renderer.


func setup() -> void:
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")
	# HudModel
	eq(HudModel.clock_text(83.9), "1:23", "clock")
	eq(HudModel.clock_text(-3.0), "0:00", "clock never negative")
	var roster := [{"seat": 0, "name": "Ava", "bot": false}, {"seat": 1, "name": "Rook", "bot": true},
		{"seat": 2, "name": "Vesper", "bot": true}, {"seat": 3, "name": "Kit", "bot": false}]
	eq(HudModel.outcome_text({"winner_seats": [3]}, roster), "Kit wins!", "one winner")
	eq(HudModel.outcome_text({"winner_seats": [0, 3], "names": {0: "Ava", 3: "Kit"}}, roster), "Ava and Kit win!", "two winners")
	eq(HudModel.outcome_text({"winner_seats": []}, roster), "Draw", "no winner")
	var m := HudModel.build(roster, [Color.RED, Color.BLUE, Color.GREEN, Color.YELLOW],
		[{"label": "", "value": "3"}, {"label": "", "value": "1"}, {"label": "X", "value": "0"}, {"label": "", "value": "7"}],
		{"time_left": 61.0}, NetMatch.OUTCOME, 10.0, {"winner_seats": [3]}, 0)
	eq(m["clock"], "1:01", "time_left drives the clock when the mode has one")
	eq(m["banner"], "Kit wins!", "the outcome banner shows in OUTCOME")
	eq((m["seats"] as Array).size(), 4, "a strip entry per seat")
	eq(m["seats"][2]["name"], "X", "a scoreline label overrides the name")
	eq(m["seats"][0]["me"], true, "my seat is marked")
	eq(HudModel.build(roster, [], [], {}, NetMatch.PLAYING, 5.0, {}, -1)["banner"], "", "no banner while playing")
	# ResultsStats
	eq(ResultsStats.leaders({0: 3, 1: 5, 2: 5, 3: 1}, "high"), [1, 2] as Array[int], "ties all lead")
	eq(ResultsStats.leaders({0: 3, 1: 5, 2: 5, 3: 1}, "low"), [3] as Array[int], "low is better")
	eq(ResultsStats.leaders({0: 2, 1: 2, 2: 2, 3: 2}, "high"), [] as Array[int], "nothing marked when everyone ties")
	eq(ResultsStats.holders_text([{"name": "Rook", "at": 0.0}]), "Rook", "one holder")
	eq(ResultsStats.holders_text([{"name": "Rook", "at": 0.0}, {"name": "Ava", "at": 151.0}]), "Rook -> Ava 2:31", "a hand-over")
	eq(ResultsStats.format_value(7.25, "%.1f"), "7.2", "float format")
	eq(ResultsStats.format_value(7.0, "%d"), "7", "int format")
	eq(ResultsStats.format_value(null, "%d"), "-", "missing value")
	eq(ResultsStats.by_seat({"1": 4, "0": 2}), {1: 4, 0: 2}, "string keys become seats")
	# Lobby options from the schema.
	var full := MatchOptionsPanel.complete({"mode": "stub"})
	eq(full["length"], 3, "the mode's defaults fill in")
	eq(full["results_hold"], 20, "the template's options fill in")
	eq(MatchOptionsPanel.complete({"mode": "stub", "length": 9})["length"], 9, "a set value stays")
	check(ModeRegistry.has(str(MatchOptionsPanel.complete({"mode": "nope"})["mode"])), "an unknown mode falls back to a registered one")
	# Direct connect.
	eq(MainMenu.parse_address(""), ["127.0.0.1", NetSession.DEFAULT_PORT], "blank address")
	eq(MainMenu.parse_address("10.0.0.5:7777"), ["10.0.0.5", 7777], "host:port")
	eq(MainMenu.parse_address(" lan-box "), ["lan-box", NetSession.DEFAULT_PORT], "a name, default port")
	# Pack logs name.
	eq(LogPack.file_name("My Game", "0.1.0+20261205.1.gabc", {"year": 2026, "month": 12, "day": 5, "hour": 9, "minute": 8, "second": 7}),
		"My_Game_logs_v0.1.0_20261205.1.gabc_20261205_090807.zip", "bug report zip name")
	# CrewAuto flags.
	check(not CrewAuto.wanted(PackedStringArray(["--settings-file", "x"])), "no auto flags, no CrewAuto")
	check(CrewAuto.wanted(PackedStringArray(["--net-join", "10.0.0.2"])), "a net flag wants CrewAuto")
	var ca := CrewAuto.new()
	ca.configure(PackedStringArray(["--net-host", "--net-port", "3333", "--auto-launch", "3", "--auto-quit", "--net-name", "Ava",
		"--seed", "42", "--mode", "stub", "--opts", "points=3,ball_speed=fast,speed=1.5,bad", "--auto-play"]))
	check(ca.host and ca.quit_after and not ca.relaunch and ca.auto_play, "host / quit / relaunch / play flags")
	eq(ca.opts, {"points": 3, "ball_speed": "fast", "speed": 1.5}, "--opts parses ints, floats and words, and skips junk")
	eq([ca.port, ca.launch_at, ca.player, ca.seed_value, ca.mode], [3333, 3, "Ava", 42, "stub"], "values")
	ca.free()
	# Generated sounds.
	var w := AudioDirector.render(AudioDirector.SOUNDS["ui_accept"])
	eq(w.data.size(), (int(0.04 * AudioDirector.RATE) + int(0.06 * AudioDirector.RATE)) * 2, "a sound renders to 16-bit samples")
	finish()
