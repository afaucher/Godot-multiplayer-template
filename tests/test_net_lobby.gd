extends NetTest
## The lobby over the network (docs/SPEC.md 2.4): match options replicate, every empty seat is a bot, Start needs every
## human ready, the countdown runs on the shared clock and cancels when the roster changes, and at zero every machine
## loads the match. Three processes.

const PEERS := 3
const LINKS := ["off", "coast"]


func before_session() -> void:
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")


func run_host() -> void:
	Session.set_opts({"mode": "stub", "length": 30})
	if not check(await wait_members(3), "both clients joined"):
		return
	eq(Session.seats.free_count(), 1, "the empty seat is a bot")
	eq(Session.roster()[3]["name"], NetSeats.bot_name(3), "the bot has its name")
	command_all("opts")
	check(await wait_reports("opts", 2), "the clients report the options")
	for p: int in peers_with("opts"):
		eq(str(reported(p, "opts")), JSON.stringify(Session.opts), "peer %d has the host's options" % p)
	check(not Session.match_net.start_countdown(), "Start waits for every human to be ready")
	Session.set_ready(true)
	command_all("ready")
	check(await until(func() -> bool: return Session.match_net.all_ready(), 10.0), "everyone is ready")
	check(Session.match_net.start_countdown(), "Start begins the countdown")
	command_all("watch_countdown")
	check(await wait_reports("countdown", 2), "the clients see the countdown")
	for p: int in peers_with("countdown"):
		near(float(reported(p, "countdown")), Session.match_net.countdown_at, 0.001, "peer %d counts down to the same moment" % p)
	# A roster change cancels it: c2 leaves.
	var c2 := Session.seats.owner(2)
	command(c2, "leave")
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.LOBBY, 8.0), "a leaver cancels the countdown")
	eq(Session.seats.free_count(), 2, "its seat is a bot again")
	check(Session.match_net.start_countdown(), "the rest start again")
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.PLAYING, 12.0), "at zero the match loads and starts")
	var c1 := Session.seats.owner(1)
	check(await wait_reports("playing", 1), "c1 reports it is playing")
	eq(int(reported(c1, "seed")), int(Session.match_net.launch["seed"]), "c1 built the same seed")
	await wait_done(1)


func run_client() -> void:
	if not check(await connect_client() == "", "joined"):
		return
	while Session.online():
		var c := await wait_command(30.0)
		match str(c.get("cmd", "")):
			"opts":
				report("opts", JSON.stringify(Session.opts))
			"ready":
				Session.set_ready(true)
			"watch_countdown":
				await until(func() -> bool: return Session.match_net.countdown_at > 0.0, 10.0)
				report("countdown", Session.match_net.countdown_at)
				if index == 1:
					await until(func() -> bool: return Session.match_net.state == NetMatch.PLAYING, 20.0)
					# The seed first: the host reads it once "playing" arrives (the link can release them a frame apart).
					report("seed", int(Session.match_net.launch.get("seed", 0)))
					report("playing", true)
					return
			"leave":
				expect_end = NetSession.YOU_LEFT
				Session.leave()
				return
			"":
				return
