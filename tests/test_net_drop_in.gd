extends NetTest
## Drop-in / drop-out with no waiting for the round (docs/SPEC.md 2.7), against the stub mode: c2 joins mid-match, builds
## the same arena, takes the lowest bot seat with the seat's epoch bumped and continues that dot where the bot left it;
## a stale packet from the bot's stream (the old epoch) is dropped; the seat history shows the hand-over. c2 then
## leaves and the bot takes the seat back where c2 left it. c2 joins once more during the results and lands on them.

const PEERS := 3
const LINKS := ["off", "coast"]
const TEST_TIMEOUT := 80


func before_session() -> void:
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")


func run_host() -> void:
	net_timeout = 75.0
	Session.set_opts({"mode": "stub", "length": 14})
	Session.match_net.outcome_hold = 0.5
	Session.match_net.results_hold = 30.0
	if not check(await wait_members(2), "c1 joined"):
		return
	Session.match_net.start_countdown(true)
	if not check(await until(func() -> bool: return Flow.started, 15.0), "the match starts with c1 and two bots"):
		return
	var m := Flow.mode as StubMode
	# c2 connects 8 s into the run, after the match is running (about 5 s in), so these are the bot's.
	if not check(Session.members.size() == 2, "c2 is not in yet"):
		return
	var c2_seat := Session.seats.lowest_bot_seat()
	var epoch0 := Session.seats.epoch(c2_seat)
	check(await until(func() -> bool: return Session.members.size() == 3 and Session.seats.free_count() == 1, 15.0), "c2 dropped in")
	var c2 := Session.seats.owner(c2_seat)
	check(c2 > 1, "c2 took the lowest bot seat (%d)" % c2_seat)
	eq(Session.seats.epoch(c2_seat), epoch0 + 1, "the hand-over bumped the seat's epoch")
	var bot_angle := float(m.angles[c2_seat])
	if not check(await until(func() -> bool: return not Session.stream.puppet(c2_seat).is_empty(), 5.0), "c2's dot streams"):
		return
	var first := float(Session.stream.puppet(c2_seat)["a"])
	check(absf(angle_difference(bot_angle, first)) < 0.8, "c2's dot starts where the bot left it (%.2f vs %.2f rad)" % [first, bot_angle])
	check(await wait_reports("joined", 1, 10.0), "c2 reports its join")
	eq(str(reported(c2, "sum")), m.checksum(), "c2 built the same arena")
	eq(int(reported(c2, "seat")), c2_seat, "c2 knows its seat")
	# Packets from the bot's stream (the old epoch) reach c1: they must be dropped. Three, a frame apart: the link may lose
	# one, and under jitter the next stream packet can overtake one (the wire then drops it as out of order instead).
	var c1 := Session.seats.owner(1) if Session.seats.owner(1) != c2 else Session.seats.owner(2)
	var bytes := Session.stream.encode([[c2_seat, epoch0, Session.host_time(), {"a": 3.0}]])
	command(c1, "count_stale")
	check(await wait_reports("stale0", 1), "c1 counted its stale entries")
	for i in 3:
		Session.send_packet(c1, NetWire.T_SNAP, bytes)
		await get_tree().process_frame
	command(c1, "count_stale2")
	check(await wait_reports("stale1", 1), "c1 counted again")
	var dropped := int(reported(c1, "stale1")) - int(reported(c1, "stale0"))
	check(dropped >= 1 and dropped <= 3, "the old epoch's packets were dropped (%d of 3)" % dropped)
	var hist: Array = Session.seats.seats[c2_seat]["history"]
	check(hist.size() >= 2 and str(hist[hist.size() - 1]["name"]) == "c2", "the seat history shows the hand-over (%s)" % [hist])
	# c2 leaves: the bot takes over where c2 was.
	# Watch the dot every frame across the hand-back: it must never jump (the bot picks up where c2's dot was).
	var watch := {"prev": float(m.angles[c2_seat]), "jump": 0.0}
	var on_frame := func() -> void:
		if Flow.mode != m:
			return
		var a := float(m.angles[c2_seat])
		watch["jump"] = maxf(float(watch["jump"]), absf(angle_difference(float(watch["prev"]), a)))
		watch["prev"] = a
	get_tree().process_frame.connect(on_frame)
	command(c2, "leave")
	check(await until(func() -> bool: return Session.seats.is_bot(c2_seat), 10.0), "the bot took the seat back")
	eq(Session.seats.epoch(c2_seat), epoch0 + 2, "and the epoch went up again")
	await sleep(0.5)
	get_tree().process_frame.disconnect(on_frame)
	check(float(watch["jump"]) < 0.3, "the bot continues from c2's dot (largest step %.2f rad)" % float(watch["jump"]))
	# c2 comes back during the results.
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.RESULTS, 20.0), "the match ends")
	check(await until(func() -> bool: return Session.members.size() == 3, 15.0), "c2 rejoined during the results")
	check(await wait_reports("results_view", 1, 10.0), "c2 reports its view")
	await wait_done(2, 20.0)


func run_client() -> void:
	if index == 2:
		await _joiner()
		return
	if not check(await connect_client() == "", "c1 joined"):
		return
	while Session.online():
		var c := await wait_command(60.0)
		match str(c.get("cmd", "")):
			"count_stale":
				report("stale0", Session.stream.stale_epoch)
			"count_stale2":
				await sleep(0.4)
				report("stale1", Session.stream.stale_epoch)
				return
			"":
				return


## c2: waits for the match to be running, joins, leaves, rejoins during the results.
func _joiner() -> void:
	await sleep(8.0)
	if not check(await connect_client() == "", "c2 joined mid-match"):
		return
	check(await until(func() -> bool: return Flow.started and not Flow.awaiting_join, 10.0), "c2 is playing")
	report("sum", Flow.mode.checksum())
	report("seat", Net.my_seat())
	report("joined", true)
	await sleep(1.0)
	var c := await wait_command(30.0)
	eq(str(c.get("cmd", "")), "leave", "told to leave")
	Session.leave()
	# Back during the results: the match (14 s) ends about 19 s into the run and the host's results board holds 30 s.
	await sleep(13.0)
	var r := await connect_client()
	if not check(r == "", "c2 rejoined (%s)" % r):
		return
	report("results_view", Session.match_net.state)
	check(Session.match_net.state == NetMatch.RESULTS, "c2 lands on the results (%s)" % Session.match_net.state)
	check(not Session.match_net.last_results.is_empty(), "with the match that just ended")
	check(Session.seats.seat_of(Session.local_id()) >= 0, "seated at once between matches")
