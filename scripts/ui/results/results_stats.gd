class_name ResultsStats
extends RefCounted
## The results board's arithmetic (babamech DebriefStats), pure and tested (tests/test_ui_models.gd).


## The seats leading a stat: every seat tied for the best value; none when every seat ties (nothing to highlight).
## values: {seat: number}; better: "high" | "low".
static func leaders(values: Dictionary, better: String) -> Array[int]:
	var out: Array[int] = []
	if values.size() < 2:
		return out
	var best := 0.0
	var first := true
	var all_same := true
	var prev: Variant = null
	for k: Variant in values:
		var v := float(values[k])
		if prev != null and not is_equal_approx(v, float(prev)):
			all_same = false
		prev = v
		if first or (v > best if better == "high" else v < best):
			best = v
			first = false
	if all_same:
		return out
	for k: Variant in values:
		if is_equal_approx(float(values[k]), best):
			out.append(int(k))
	out.sort()
	return out


## Who held a seat: "Rook" or, when it changed hands, "Rook -> Ava 2:31" (the time each newcomer took over).
static func holders_text(history: Array) -> String:
	if history.is_empty():
		return ""
	var parts: Array[String] = [str(history[0]["name"])]
	for i in range(1, history.size()):
		parts.append("%s %s" % [history[i]["name"], HudModel.clock_text(float(history[i]["at"]))])
	return " -> ".join(parts)


## A stat value with the schema's format ("%d", "%.1f").
static func format_value(v: Variant, fmt: String) -> String:
	if v == null:
		return "-"
	if fmt.contains("d"):
		return fmt % int(v)
	return fmt % float(v)


## A stat's {seat: value} with int keys (results that crossed the wire or JSON may carry string keys).
static func by_seat(values: Variant) -> Dictionary:
	var out := {}
	if values is Dictionary:
		for k: Variant in values:
			out[int(k)] = values[k]
	return out
