class_name NetSeats
extends RefCounted
## The four seats (docs/SPEC.md 2.4, 2.7; reference: cast `seat_handover.gd`). Every seat is always played: by a human
## (owner = that player's peer id) or by a bot (owner = 0, run on the host). Pure data, so the rules are unit-tested.
##
## Each seat has an OWNERSHIP EPOCH that goes up every time the seat changes hands. A seat's actor streams carry the
## epoch, so packets still in flight from the previous owner (the bot's stream after a drop-in) are dropped. The host
## changes seats (`take`, `release`); clients copy the host's table (`from_array`).
##
## `history` lists everyone who held a seat during the current match, for the results board ("Rook -> Ava 2:31").

const MAX_SEATS := 4
const BOT_NAMES := ["Rook", "Vesper", "Kestrel", "Juniper"]

## [{seat, owner, epoch, history: [{name, bot, at}]}], index = seat.
var seats: Array[Dictionary] = []


func _init() -> void:
	reset()


## Every seat back to its bot, epochs 0.
func reset() -> void:
	seats.clear()
	for i in MAX_SEATS:
		seats.append({"seat": i, "owner": 0, "epoch": 0, "history": []})


func owner(seat: int) -> int:
	return int(seats[seat]["owner"]) if seat >= 0 and seat < seats.size() else 0


func epoch(seat: int) -> int:
	return int(seats[seat]["epoch"]) if seat >= 0 and seat < seats.size() else 0


func is_bot(seat: int) -> bool:
	return owner(seat) == 0


## The seat a peer holds, or -1.
func seat_of(peer: int) -> int:
	if peer == 0:
		return -1
	for s: Dictionary in seats:
		if int(s["owner"]) == peer:
			return int(s["seat"])
	return -1


## The lowest seat a bot plays, or -1 when four humans are seated.
func lowest_bot_seat() -> int:
	for s: Dictionary in seats:
		if int(s["owner"]) == 0:
			return int(s["seat"])
	return -1


func free_count() -> int:
	var n := 0
	for s: Dictionary in seats:
		if int(s["owner"]) == 0:
			n += 1
	return n


func humans() -> Array[int]:
	var out: Array[int] = []
	for s: Dictionary in seats:
		if int(s["owner"]) != 0:
			out.append(int(s["owner"]))
	return out


## Host: `peer` takes the lowest bot seat (or `seat` if given and a bot plays it). Returns the seat or -1 when full.
## A peer already seated keeps its seat. The epoch goes up.
func take(peer: int, seat: int = -1) -> int:
	var have := seat_of(peer)
	if have >= 0:
		return have
	if seat < 0 or not is_bot(seat):
		seat = lowest_bot_seat()
	if seat < 0:
		return -1
	seats[seat]["owner"] = peer
	seats[seat]["epoch"] = epoch(seat) + 1
	return seat


## Host: the peer's seat goes back to its bot. Returns the seat or -1. The epoch goes up.
func release(peer: int) -> int:
	var seat := seat_of(peer)
	if seat < 0:
		return -1
	seats[seat]["owner"] = 0
	seats[seat]["epoch"] = epoch(seat) + 1
	return seat


## Record who holds a seat now (`name`, `bot`) at match time `at` seconds (a new match starts every history).
func note_holder(seat: int, name_: String, bot: bool, at: float) -> void:
	var h: Array = seats[seat]["history"]
	if not h.is_empty() and str((h[h.size() - 1] as Dictionary)["name"]) == name_:
		return
	h.append({"name": name_, "bot": bot, "at": snappedf(at, 0.1)})


func clear_history() -> void:
	for s: Dictionary in seats:
		s["history"] = []


func to_array() -> Array:
	var out := []
	for s: Dictionary in seats:
		out.append({"seat": s["seat"], "owner": s["owner"], "epoch": s["epoch"], "history": (s["history"] as Array).duplicate(true)})
	return out


func from_array(a: Array) -> void:
	reset()
	for d: Variant in a:
		if d is Dictionary and int(d.get("seat", -1)) >= 0 and int(d["seat"]) < MAX_SEATS:
			var i := int(d["seat"])
			seats[i]["owner"] = int(d.get("owner", 0))
			seats[i]["epoch"] = int(d.get("epoch", 0))
			seats[i]["history"] = (d.get("history", []) as Array).duplicate(true)


static func bot_name(seat: int) -> String:
	return BOT_NAMES[seat % BOT_NAMES.size()]
