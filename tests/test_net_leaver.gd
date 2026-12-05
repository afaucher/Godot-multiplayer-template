extends NetTest
## A member drops mid-match without a word (docs/SPEC.md 2.7, 9.1): c2 goes silent; after CLIENT_SILENCE the host drops it,
## a bot takes its seat, the seat's stat keeps counting and the match ends normally for the rest. Stub mode.

const PEERS := 3
const LINKS := ["off", "coast"]
const TEST_TIMEOUT := 70


func before_session() -> void:
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")


func run_host() -> void:
	Session.set_opts({"mode": "stub", "length": 20})
	Session.match_net.outcome_hold = 0.5
	if not check(await wait_members(3), "both clients joined"):
		return
	Session.match_net.start_countdown(true)
	if not check(await until(func() -> bool: return Flow.started, 15.0), "the match starts"):
		return
	var m := Flow.mode as StubMode
	var c2 := Session.seats.owner(2)
	command(c2, "go_silent")
	check(await until(func() -> bool: return not Session.members.has(c2), 16.0), "the silent member is dropped")
	check(Session.seats.is_bot(2), "a bot took its seat")
	var before := float(m.travelled[2])
	await sleep(1.0)
	check(float(m.travelled[2]) > before, "the seat's stat keeps counting under the bot")
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.RESULTS, 20.0), "the match ends normally")
	var r := Session.match_net.last_results
	eq(((r["stats"] as Dictionary)["travel"] as Dictionary).size(), 4, "results cover every seat")
	command_all("results")
	check(await wait_reports("results", 1, 10.0), "c1 saw the results")
	await wait_done(1, 10.0)


func run_client() -> void:
	if not check(await connect_client() == "", "joined"):
		return
	while Session.online():
		var c := await wait_command(60.0)
		match str(c.get("cmd", "")):
			"go_silent":
				# Freeze everything that sends: the session and its children (wire, stream, match each process ALWAYS, which
				# overrides a disabled parent) and the flow. ENet stops being polled too, so not even keepalives go out.
				var frozen: Array[Node] = [Session, Flow]
				frozen.append_array(Session.get_children())
				var modes: Array[int] = []
				for n in frozen:
					modes.append(n.process_mode)
					n.process_mode = Node.PROCESS_MODE_DISABLED
				get_tree().multiplayer_poll = false
				await sleep(13.0)
				get_tree().multiplayer_poll = true
				for i in frozen.size():
					frozen[i].process_mode = modes[i] as Node.ProcessMode
				await until(func() -> bool: return not Session.online(), 10.0)
				if Session.online():
					Session.leave()
				return
			"results":
				report("results", Session.match_net.state == NetMatch.RESULTS)
				return
			"":
				return
