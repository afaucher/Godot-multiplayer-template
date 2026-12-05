class_name Palette
extends RefCounted
## Every colour the template draws with (docs/SPEC.md 3.3): flat UI colours and the seat colours, with a CVD-safe set
## (Okabe-Ito) for Settings > Accessibility > colour-blind palette. Games read seat colours from here too.

const SEATS := [Color("#e8553d"), Color("#3d8be8"), Color("#4cc06a"), Color("#e8c23d")]
const SEATS_CVD := [Color("#d55e00"), Color("#0072b2"), Color("#009e73"), Color("#f0e442")]
const SEAT_NAMES := ["Red", "Blue", "Green", "Yellow"]
## Profile colour choices (Settings > Profile): a player's preferred colour, used when no lower seat has it.
const CHOICES := [Color("#e8553d"), Color("#3d8be8"), Color("#4cc06a"), Color("#e8c23d"), Color("#b05ce8"), Color("#e87fb5"),
	Color("#4fd1d9"), Color("#f2f2f2")]
const BG := Color("#14161c")
const PANEL := Color("#1e222b")
const PANEL_HI := Color("#2a303c")
const TEXT := Color("#e8eaf0")
const TEXT_DIM := Color("#9aa3b5")
const ACCENT := Color("#f2a33a")
const GOOD := Color("#5fd38a")
const BAD := Color("#e85d5d")

static var colorblind := false


static func seat(i: int) -> Color:
	var set_: Array = SEATS_CVD if colorblind else SEATS
	return set_[i % set_.size()]


## Each seat's colour for a roster: a human's preferred CHOICES colour when no lower seat took it, else the seat's own.
static func seat_colors(roster: Array) -> Array[Color]:
	var out: Array[Color] = []
	var used: Array[int] = []
	for e: Dictionary in roster:
		var pref := int(e.get("color", -1))
		if not colorblind and not bool(e.get("bot", true)) and pref >= 0 and pref < CHOICES.size() and not used.has(pref):
			used.append(pref)
			out.append(CHOICES[pref])
		else:
			out.append(seat(int(e.get("seat", out.size()))))
	return out
