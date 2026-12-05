class_name Net
extends RefCounted
## The facade game code talks to (docs/SPEC.md 5.5; reference: cast / babamech `net.gd`). Actor-agnostic: an actor is a
## seat number here, and anything with `net_fields()` can declare its authority with these kinds:
##   SPAWN    set when it is created, the same on every machine (from the seed or launch params)
##   OWNER    the owner writes it and it streams (it needs a carrier in the NetStream field list)
##   PRIVATE  only the owner's machine has it
##   LOCAL    per machine, never synced (looks, caches)
## Every gameplay class's net_fields() classifies EVERY script var (tests/test_net_contract.gd).

const SPAWN := "spawn"
const OWNER := "owner"
const PRIVATE := "private"
const LOCAL := "local"
const KINDS := [SPAWN, OWNER, PRIVATE, LOCAL]


static func session() -> NetSession:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Session") as NetSession if tree != null else null


static func online() -> bool:
	var s := session()
	return s != null and s.online()


## This machine decides host-owned things (solo included).
static func is_host() -> bool:
	var s := session()
	return s == null or not s.online() or s.is_host()


static func local_id() -> int:
	var s := session()
	return s.local_id() if s != null else 0


static func host_time() -> float:
	var s := session()
	return s.host_time() if s != null and s.online() else float(Time.get_ticks_usec()) / 1e6


## Who plays a seat: a peer id, or 0 for a bot (run on the host).
static func owner_of(seat: int) -> int:
	var s := session()
	return s.seats.owner(seat) if s != null else 0


static func epoch_of(seat: int) -> int:
	var s := session()
	return s.seats.epoch(seat) if s != null else 0


## The seat this machine's player holds, or -1.
static func my_seat() -> int:
	var s := session()
	return s.seats.seat_of(s.local_id()) if s != null and s.online() else -1


## This machine simulates and streams the seat's actor (its own player's, or a bot's on the host).
static func resolves(seat: int) -> bool:
	var o := owner_of(seat)
	return (o == 0 and is_host()) or (o != 0 and o == local_id())


## Another machine owns it: show it from the stream.
static func is_puppet(seat: int) -> bool:
	return not resolves(seat)


## A reliable game event to the host (delivered here at once when this machine hosts).
static func request(kind: String, data: Dictionary = {}) -> void:
	var s := session()
	if s != null:
		s.send_to_host(kind, data)


## Host: a reliable game event to everyone, this machine included.
static func broadcast(kind: String, data: Dictionary = {}) -> void:
	var s := session()
	if s != null:
		s.broadcast(kind, data)


static func stream() -> NetStream:
	var s := session()
	return s.stream if s != null else null
