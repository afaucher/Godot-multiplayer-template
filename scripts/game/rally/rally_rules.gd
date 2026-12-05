class_name RallyRules
extends RefCounted
## Rally's scoring, pure (docs/SPEC.md 3.1). Host-owned state: the host decides, everyone else copies it from rally.goal
## and the late-join snapshot. Shape: HOST-ARBITRATED (docs/networking.md 5).
##   - a ball through your goal gives a point to the last player who touched it; none if nobody touched it since the serve,
##     none if the last toucher is the seat that conceded;
##   - first to `target` points wins;
##   - stats per seat: points, goals conceded, hits, longest rally (the most hits in a rally the seat took part in).

const SEATS := 4

var target := 7
var scores: Array[int] = [0, 0, 0, 0]
var conceded: Array[int] = [0, 0, 0, 0]
var hits: Array[int] = [0, 0, 0, 0]
var longest: Array[int] = [0, 0, 0, 0]
## The last seat to touch the ball since the serve, or -1.
var toucher := -1
## Hits in the current rally, and the seats that hit in it.
var rally_hits := 0
var rally_seats: Array[int] = []


func net_fields() -> Dictionary:
	return {"target": Net.SPAWN, "scores": Net.OWNER, "conceded": Net.OWNER, "hits": Net.OWNER, "longest": Net.OWNER,
		"toucher": Net.OWNER, "rally_hits": Net.OWNER, "rally_seats": Net.OWNER}


func _init(points_target: int = 7) -> void:
	target = points_target


## A new serve: nobody has touched the ball.
func serve() -> void:
	toucher = -1
	rally_hits = 0
	rally_seats.clear()


func hit(seat: int) -> void:
	toucher = seat
	hits[seat] += 1
	rally_hits += 1
	if not rally_seats.has(seat):
		rally_seats.append(seat)


## The ball went through `seat`'s goal. Returns the scoring seat, or -1 when no point is given.
func goal(seat: int) -> int:
	conceded[seat] += 1
	for s in rally_seats:
		longest[s] = maxi(longest[s], rally_hits)
	var scorer := toucher if toucher >= 0 and toucher != seat else -1
	if scorer >= 0:
		scores[scorer] += 1
	serve()
	return scorer


func winner() -> int:
	for s in SEATS:
		if scores[s] >= target:
			return s
	return -1


## Seats by points, best first (ties: fewer conceded, then seat order).
func placements() -> Array:
	var order := [0, 1, 2, 3]
	order.sort_custom(func(a: int, b: int) -> bool:
		if scores[a] != scores[b]:
			return scores[a] > scores[b]
		if conceded[a] != conceded[b]:
			return conceded[a] < conceded[b]
		return a < b)
	return order


func to_dict() -> Dictionary:
	return {"target": target, "scores": scores.duplicate(), "conceded": conceded.duplicate(), "hits": hits.duplicate(),
		"longest": longest.duplicate(), "toucher": toucher, "rally_hits": rally_hits, "rally_seats": rally_seats.duplicate()}


func from_dict(d: Dictionary) -> void:
	target = int(d.get("target", target))
	for k in ["scores", "conceded", "hits", "longest"]:
		var src: Array = d.get(k, [0, 0, 0, 0])
		var dst: Array[int] = get(k)
		for i in SEATS:
			dst[i] = int(src[i]) if i < src.size() else 0
	toucher = int(d.get("toucher", -1))
	rally_hits = int(d.get("rally_hits", 0))
	rally_seats.clear()
	for s: Variant in d.get("rally_seats", []):
		rally_seats.append(int(s))
