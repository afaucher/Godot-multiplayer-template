extends NetTest
## The whole loop, hands-off, through the real screens (docs/SPEC.md 9.1 test_flow_loop): every process runs the menu
## scene (the Screens router), and the test presses the same buttons a player would. Lobby (clients press Ready, the host
## presses Start) -> countdown -> loading -> match with a bot in the empty seat -> results -> the host presses Rematch
## -> loading -> match -> results -> c1 presses "Back to lobby" early and sees the lobby while the others still see the
## board -> everyone is back in the lobby when the board's time runs out -> the host leaves, and every client lands on
## the main menu with the reason in a toast. Stub mode, so it never depends on the placeholder game.

const PEERS := 3
const LINKS := ["off", "coast"]
const TEST_TIMEOUT := 90

var screens: Screens = null
var seen: Array[String] = []


func before_session() -> void:
	ModeRegistry.register("stub", "res://scripts/test_support/stub_mode.gd")
	screens = (load("res://scenes/menu.tscn") as PackedScene).instantiate()
	screens.routed.connect(func(n: String) -> void:
		if seen.is_empty() or seen[seen.size() - 1] != n:
			seen.append(n))
	get_tree().root.add_child(screens)


func lobby() -> LobbyScreen:
	return screens.screen as LobbyScreen


func board() -> ResultsBoard:
	return screens.screen as ResultsBoard


func run_host() -> void:
	net_timeout = 85.0
	Session.match_net.outcome_hold = 0.5
	if not check(await wait_members(3), "both clients joined"):
		return
	check(await until(func() -> bool: return screens.current == "lobby", 5.0), "the host sees the lobby")
	Session.set_opts(MatchOptionsPanel.complete({"mode": "stub", "length": 2, "results_hold": 8}))
	await sleep(0.3)
	check(lobby().start_button.disabled, "Start waits for everyone to be ready")
	lobby().ready_button.pressed.emit()
	command_all("ready")
	check(await until(func() -> bool: return Session.match_net.all_ready(), 10.0), "everyone pressed Ready")
	await until(func() -> bool: return not lobby().start_button.disabled, 2.0)
	check(not lobby().start_button.disabled, "Start is enabled once everyone is ready")
	lobby().start_button.pressed.emit()
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.COUNTDOWN, 3.0), "Start begins the countdown")
	check(await until(func() -> bool: return screens.current == "match", 15.0), "the match shows")
	check(screens.hud != null, "with the HUD")
	eq(Flow.bots.size(), 1, "a bot plays the empty seat")
	check(await until(func() -> bool: return screens.current == "results", 15.0), "the results board shows after the match")
	check(board() != null and board().grid.get_child_count() == (Session.MAX_SEATS + 1) * 2, "the board has a header and a stat row")
	check(board().rematch_button.visible, "the host can rematch")
	command_all("watch_rematch")
	board().rematch_button.pressed.emit()
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.PLAYING, 15.0), "Rematch starts a new match")
	check(await until(func() -> bool: return screens.current == "results", 20.0), "the second match ends")
	command_all("back_early")
	check(await wait_reports("early_lobby", 2, 10.0), "c1 went back early")
	eq(screens.current, "results", "the host still sees the board")
	check(await until(func() -> bool: return Session.match_net.state == NetMatch.LOBBY, 15.0), "the board's time runs out")
	check(await until(func() -> bool: return screens.current == "lobby", 3.0), "everyone is back in the lobby")
	command_all("final")
	check(await wait_reports("final", 2, 10.0), "the clients report the screens they saw")
	for p: int in peers_with("final"):
		var want := ["lobby", "loading", "match", "results", "loading", "match", "results", "lobby"]
		var got: Array = reported(p, "final")
		eq(got.slice(got.find("lobby")), want, "peer %d saw every screen in order" % p)
	await wait_done(2, 10.0)


func run_client() -> void:
	expect_end = NetSession.HOST_ENDED
	if not check(await connect_client() == "", "joined"):
		return
	while Session.online():
		var c := await wait_command(60.0)
		match str(c.get("cmd", "")):
			"ready":
				await until(func() -> bool: return screens.current == "lobby" and lobby() != null, 5.0)
				lobby().ready_button.pressed.emit()
			"watch_rematch":
				pass
			"back_early":
				await until(func() -> bool: return screens.current == "results", 5.0)
				if index == 1:
					board().back_button.pressed.emit()
					var ok := await until(func() -> bool: return screens.current == "lobby", 5.0)
					report("early_lobby", ok and Session.match_net.state == NetMatch.RESULTS)
				else:
					report("early_lobby", screens.current == "results")
			"final":
				await until(func() -> bool: return screens.current == "lobby", 5.0)
				report("final", seen)
				return
			"":
				return


func after_end() -> void:
	# The host left: every client is back on the main menu, with the reason shown.
	await until(func() -> bool: return screens.current == "menu", 5.0)
	eq(screens.current, "menu", "the client lands on the main menu")
	check(screens.toasts.texts().has(NetSession.HOST_ENDED), "with the reason in a toast (%s)" % [screens.toasts.texts()])
	eq((screens.screen as MainMenu).reason_label.text, NetSession.HOST_ENDED, "and under the title")
