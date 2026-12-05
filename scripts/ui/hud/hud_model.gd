class_name HudModel
extends RefCounted
## The HUD's model (docs/SPEC.md 2.5; BtF hud_model.gd, babamech MissionHudModel): a pure function from the match's
## state to what the HUD shows, so it is tested headless (tests/test_ui_models.gd) and the view only draws.


## roster: Session.roster(); colors: Palette.seat_colors(roster); scoreline: GameMode.hud_scoreline(public_state);
## public: GameMode.public_state(); state: NetMatch state; elapsed: seconds since match.go; results: last results;
## me: this machine's seat (-1 for none).
static func build(roster: Array, colors: Array, scoreline: Array, public: Dictionary, state: String, elapsed: float,
		results: Dictionary, me: int) -> Dictionary:
	var seats := []
	for e: Dictionary in roster:
		var i := int(e["seat"])
		var line: Dictionary = scoreline[i] if i < scoreline.size() else {}
		var label := str(line.get("label", ""))
		seats.append({"seat": i, "name": label if label != "" else str(e["name"]), "value": str(line.get("value", "")),
			"color": colors[i] if i < colors.size() else Color.WHITE, "bot": bool(e["bot"]), "me": i == me})
	var clock := clock_text(float(public["time_left"])) if public.has("time_left") else clock_text(elapsed)
	var banner := ""
	if state == NetMatch.OUTCOME:
		banner = outcome_text(results, roster)
	return {"seats": seats, "clock": clock, "banner": banner}


## 83.4 -> "1:23".
static func clock_text(seconds: float) -> String:
	var s := maxi(int(floor(seconds)), 0)
	return "%d:%02d" % [s / 60, s % 60]


## "Ava wins!", "Ava and Rook win!", "Draw" (from results.winner_seats and the names of who held the seats at the end).
static func outcome_text(results: Dictionary, roster: Array) -> String:
	var winners: Array = results.get("winner_seats", [])
	if winners.is_empty():
		return "Draw"
	var names: Array[String] = []
	var by_seat: Dictionary = results.get("names", {})
	for w: Variant in winners:
		var n := str(by_seat.get(int(w), ""))
		if n == "":
			for e: Dictionary in roster:
				if int(e["seat"]) == int(w):
					n = str(e["name"])
		names.append(n if n != "" else "Seat %d" % (int(w) + 1))
	if names.size() == 1:
		return "%s wins!" % names[0]
	return "%s win!" % " and ".join(names)
