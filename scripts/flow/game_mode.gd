class_name GameMode
extends RefCounted
## THE SEAM between the template and a game (docs/SPEC.md 6; docs/game-mode-contract.md). MatchFlow and the UI only ever
## call this interface. A game registers its subclass in ModeRegistry.MODES. Every seat (Session.MAX_SEATS = 4) is
## always played, by a human or by the game's bot.
##
## Networking (docs/networking.md): the mode streams its owned actors with Net.stream() (actor id = seat), sends
## decisions with Net.request() / Net.broadcast() using event kinds "<id()>.*" (they come back in on_event), and asks
## Net.resolves(seat) whether this machine simulates a seat (its own player, or a bot on the host).
##
## Rules a mode must keep (tests/test_game_mode_contract.gd checks them for every registered mode):
## - build() and checksum() are deterministic for the same (seed, opts, seats);
## - options_schema(), profile_schema() and stats_schema() are valid; results() matches stats_schema();
## - late_join_state() -> apply_late_join() on a fresh build gives the same checksum() and public_state();
## - every gameplay class declares net_fields() (tests/test_net_contract.gd).


# --- Identity and lobby ---------------------------------------------------------------------------------------

func id() -> String:
	return "mode"


func display_name() -> String:
	return id().capitalize()


## [{key, label, type: "bool" | "int" | "enum" | "float", default, min?, max?, choices?}]
func options_schema() -> Array[Dictionary]:
	return []


## Extra per-player lobby fields; [] for none.
func profile_schema() -> Array[Dictionary]:
	return []


# --- Match lifecycle (every machine) ------------------------------------------------------------------------------

## Build the match from its inputs only and return its root (Node2D / Node3D / Control). `seats` is NetSeats.to_array().
func build(_seed: int, _opts: Dictionary, _seats: Array) -> Node:
	return Node.new()


## Compared at the load barrier: a different arena gets the member kicked ("Desync: different arena").
func checksum() -> String:
	return ""


## Released by match.go: the match runs from shared-clock time `at`.
func start(_at: float) -> void:
	pass


## Drop-in / drop-out: hand the seat's actor over IN PLACE to `owner` (0 = the bot), with the new ownership epoch.
func on_seat_changed(_seat: int, _owner: int, _epoch: int) -> void:
	pass


## Host: everything a fresh machine needs to show the match as it is now.
func late_join_state() -> Dictionary:
	return {}


## Joiner: the inverse of late_join_state().
func apply_late_join(_state: Dictionary) -> void:
	pass


## A game event ("<id()>.*") from `from`, stamped on the shared clock.
func on_event(_from: int, _kind: String, _data: Dictionary, _stamp: float) -> void:
	pass


## Every frame on every machine while the match runs (after start). Simulate the seats this machine resolves.
func tick(_dt: float) -> void:
	pass


# --- Host only ----------------------------------------------------------------------------------------------------

func host_tick(_dt: float) -> void:
	pass


## The bot for a seat no human holds. The template adds it under the match root on the host and frees it when a human
## takes the seat. One behaviour, no difficulty levels.
func make_bot(_seat: int) -> Node:
	return Node.new()


func is_over() -> bool:
	return false


## {outcome, winner_seats, placements, stats: {stat_id: {seat: value}}, length_s}
func results() -> Dictionary:
	return {}


## What the HUD shows (scores, phase, clock); replicated by the mode itself.
func public_state() -> Dictionary:
	return {}


# --- Presentation ------------------------------------------------------------------------------------------------

## [{id, label, better: "high" | "low", format}]
func stats_schema() -> Array[Dictionary]:
	return []


## Per seat {label, value} for the HUD strip.
func hud_scoreline(_state: Dictionary) -> Array:
	return []


## Scenes to register in the lab.
func lab_subjects() -> Array:
	return []


## Default option values from options_schema(), merged with `opts`.
func merged_opts(opts: Dictionary) -> Dictionary:
	var out := {}
	for o: Dictionary in options_schema():
		out[o["key"]] = opts.get(o["key"], o["default"])
	return out
