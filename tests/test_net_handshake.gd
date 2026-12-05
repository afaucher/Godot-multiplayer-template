extends NetTest
## The handshake and roster (docs/SPEC.md 5.4, 9.1): ask / hello / welcome, every machine sees the same roster, joiners
## take the lowest bot seat, refusals with a reason (different build, full), kick, a profile change, a client's bye, and
## the host's bye at the end. Five processes: the host and c1-c3 fill the four seats; c4 is refused "Lobby is full".

const PEERS := 5
const LINKS := ["off", "coast"]
const TEST_TIMEOUT := 60


func before_session() -> void:
	if index == 3:
		expect_end = NetSession.KICKED + "test kick"


func run_host() -> void:
	check(Session.is_host() and Session.local_id() == 1, "the host is peer 1")
	eq(Session.seats.seat_of(1), 0, "the host takes seat 0")
	eq(Session.seats.free_count(), 3, "three bots play the other seats")
	if not check(await wait_members(4, 25.0), "c1-c3 joined (members %d)" % Session.members.size()):
		return
	var seen := {}
	for p: int in Session.members:
		var seat := Session.seats.seat_of(p)
		check(seat >= 0 and not seen.has(seat), "peer %d has a seat of its own (%d)" % [p, seat])
		seen[seat] = true
	eq(Session.seats.free_count(), 0, "no bot seats left")
	command_all("roster")
	check(await wait_reports("roster", 3), "every client reported its roster")
	for p: int in peers_with("roster"):
		eq(str(reported(p, "roster")), roster_signature(), "peer %d sees the host's roster" % p)
	for p: int in peers_with("build_refused"):
		eq(str(reported(p, "build_refused")), NetSession.DIFFERENT_BUILD, "a different build is refused with a reason")
	check(await until(func() -> bool: return not peers_with("build_refused").is_empty(), 5.0), "c3 was refused once for its build")
	# c4 tries once the seats are full and is refused. It reports to nobody: the host sees the refusal and no new member.
	check(await until(func() -> bool: return Session.refusals >= 2, 20.0), "c4 was refused (refusals %d)" % Session.refusals)
	eq(Session.members.size(), 4, "a fifth player is not admitted")
	# Kick c3.
	var c3 := _peer_named("c3")
	Session.kick(c3, "test kick")
	check(await until(func() -> bool: return not Session.members.has(c3), 5.0), "the kicked player is gone")
	eq(Session.seats.free_count(), 1, "the kicked player's seat went back to a bot")
	# A profile change reaches everyone.
	var c1 := _peer_named("c1")
	command(c1, "rename")
	check(await until(func() -> bool: return str(Session.member(c1).get("name", "")) == "Ava", 5.0), "c1's new name reached the host")
	# c2 leaves on its own.
	var c2 := _peer_named("c2")
	command(c2, "leave")
	check(await until(func() -> bool: return not Session.members.has(c2), 8.0), "c2's bye removed it")
	eq(Session.seats.free_count(), 2, "c2's seat went back to a bot")
	command(c1, "roster2")
	check(await wait_reports("roster2", 1), "c1 reported the roster after the changes")
	eq(str(reported(c1, "roster2")), roster_signature(), "c1 sees the host's roster after kick, rename and leave")
	await wait_done(1, 10.0)


func _peer_named(n: String) -> int:
	for p: int in Session.members:
		if str(Session.members[p]["name"]) == n:
			return p
	return -1


func run_client() -> void:
	if index == 4:
		await sleep(4.0)
		var r := await connect_client()
		eq(r, NetSession.FULL, "a fifth player hears why it was refused")
		return
	if index == 3:
		Session.build = "some other build"
		var refused := await connect_client()
		Session.build = BuildVersion.text()
		eq(refused, NetSession.DIFFERENT_BUILD, "a different build is refused")
		var ok := await connect_client()
		if not check(ok == "", "c3 joins with the right build (%s)" % ok):
			return
		report("build_refused", refused)
	else:
		var r := await connect_client()
		if not check(r == "", "c%d joined (%s)" % [index, r]):
			return
	while Session.online():
		var c := await wait_command(30.0)
		match str(c.get("cmd", "")):
			"roster":
				report("roster", roster_signature())
			"roster2":
				await sleep(0.5)
				report("roster2", roster_signature())
				return
			"rename":
				Session.set_profile("Ava", 2)
			"leave":
				Session.leave()
				expect_end = NetSession.YOU_LEFT
				return
			"":
				if index == 3:
					return   # kicked: the session ended; setup checks the reason
