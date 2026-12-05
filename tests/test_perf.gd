extends TestCase
## A match with four bots stays inside the frame budget headless (docs/SPEC.md 9.1). SERIAL: it measures wall-clock
## time, so the runner runs it last and alone. It plays the default mode (the placeholder until you replace it: your
## game inherits the budget) with the full UI (router, HUD) for PLAY seconds of wall time with frames uncapped
## (--fixed-fps: each frame runs as soon as the last ends), and checks the mean and 99th percentile wall time per frame:
## the whole frame's CPU cost, engine included. Headless draws nothing, so this is CPU, not GPU.

const SERIAL := true
const TEST_TIMEOUT := 60
const PLAY := 6.0
const MEAN_MS := 2.0
const P99_MS := 8.0

var samples: Array[float] = []


func setup() -> void:
	use_wall_clock(50.0)
	# The baseline: an idle frame on this machine, for the log (a slow box shows here first).
	var idle := await _frame_ms(120)
	var fx := UiFixture.new(self)
	await fx.mount("lobby_solo")
	Session.set_opts(MatchOptionsPanel.complete({"mode": ModeRegistry.default_id()}))
	Session.match_net.start_countdown(true)
	if not await wait_wall(func() -> bool: return fx.router().current == "match", 10.0, "the match starts"):
		finish()
		return
	# The player's seat is a bot too, where the mode supports it.
	if "autopilot" in Flow.mode:
		Flow.mode.set("autopilot", true)
	var until_t := Time.get_ticks_msec() + int(PLAY * 1000.0)
	var last := Time.get_ticks_usec()
	while Time.get_ticks_msec() < until_t and Session.match_net.state == NetMatch.PLAYING:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		samples.append((now - last) / 1000.0)
		last = now
	check(samples.size() > 60, "enough frames measured (%d)" % samples.size())
	var sorted := samples.duplicate()
	sorted.sort()
	var mean := 0.0
	for s in samples:
		mean += s
	mean /= maxf(samples.size(), 1)
	var p99: float = sorted[mini(int(sorted.size() * 0.99), sorted.size() - 1)] if not sorted.is_empty() else 0.0
	print("[Perf] %s: %d frames, frame mean %.2f ms, p99 %.2f ms (idle frame %.2f ms)" % [Flow.mode.id(), samples.size(), mean, p99, idle])
	check(mean <= MEAN_MS, "mean frame time %.2f ms <= %.1f ms" % [mean, MEAN_MS])
	check(p99 <= P99_MS, "99th percentile %.2f ms <= %.1f ms" % [p99, P99_MS])
	fx.cleanup()
	await frames(2)
	finish()


## Mean wall time of `n` idle frames.
func _frame_ms(n: int) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		await get_tree().process_frame
	return (Time.get_ticks_usec() - t0) / 1000.0 / n
