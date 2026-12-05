extends NetTest
## The host goes silent mid-lobby (docs/SPEC.md 2, 9.1): every client's session ends with HOST_SILENT after HOST_SILENCE.
## (HOST_ENDED, the host leaving properly, ends every other net test.)

const PEERS := 3
const LINKS := ["off"]
const TEST_TIMEOUT := 40


func run_host() -> void:
	if not check(await wait_members(3), "both clients joined"):
		return
	command_all("watch")
	await sleep(0.5)
	get_tree().multiplayer_poll = false
	Session.process_mode = Node.PROCESS_MODE_DISABLED
	await sleep(9.0)


func run_client() -> void:
	if not check(await connect_client() == "", "joined"):
		return
	var c := await wait_command(20.0)
	eq(str(c.get("cmd", "")), "watch", "the host's last word")
	check(await until(func() -> bool: return ended, 12.0), "the session ends when the host goes quiet")
	eq(ended_reason, NetSession.HOST_SILENT, "with the reason")
