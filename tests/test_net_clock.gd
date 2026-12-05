extends NetTest
## The shared clock under a lagged link (docs/networking.md 4, NetClock): a client's host_time() agrees with the host's.
## Each side stamps reliable events with its host_time() and the other side measures arrival minus stamp: that is the
## one-way delay plus the clock error (client -> host) or minus it (host -> client). On a symmetric link the error is
## half the difference of the two means. Measured: about 2-8 ms with no link, within about a frame (17 ms) under coast;
## the bound here is 20 ms. Also: host_time() never runs backwards on the client while it slews.

const PEERS := 2
const LINKS := ["off", "coast"]
const N := 120

var _delays: Array[float] = []


func _listen() -> void:
	Session.event_received.connect(func(_from: int, kind: String, _data: Dictionary, stamp: float) -> void:
		if kind == "t.clock":
			_delays.append(Session.host_time() - stamp))


func run_host() -> void:
	_listen()
	if not check(await wait_members(2, 15.0), "the client joins"):
		return
	var client := Session.seats.owner(1)
	check(await wait_reports("synced", 1, 15.0), "the client's clock settled")
	for i in N:
		Session.send_event(client, "t.clock", {})
		await get_tree().process_frame
	check(await until(func() -> bool: return _delays.size() >= N, 15.0), "the client's stamps arrived (%d)" % _delays.size())
	check(await wait_reports("delays", 1, 15.0), "the client reports its side")
	var c2h := _mean(_delays)
	var h2c := float(reported(client, "delays"))
	var err := (c2h - h2c) * 0.5 * 1000.0
	print("[NetTest] client->host %.1f ms, host->client %.1f ms, clock error %.1f ms" % [c2h * 1000.0, h2c * 1000.0, err])
	check(absf(err) < 20.0, "the client's clock is within 20 ms of the host's (%.1f ms)" % err)
	eq(reported(client, "backwards"), 0, "the client's host_time() never ran backwards")
	await wait_done(1)


func run_client() -> void:
	_listen()
	if not check(await connect_client() == "", "joined"):
		return
	check(await until(func() -> bool: return Session.clock.samples >= 20, 10.0), "the clock has its fast pings")
	await sleep(1.0)
	report("synced", true)
	var last := Session.host_time()
	var backwards := 0
	for i in N:
		Session.send_to_host("t.clock", {})
		await get_tree().process_frame
		var now := Session.clock.raw_host_time(Time.get_ticks_usec())
		if now < last - 0.0001:
			backwards += 1
		last = now
	check(await until(func() -> bool: return _delays.size() >= N, 15.0), "the host's stamps arrived (%d)" % _delays.size())
	report("backwards", backwards)
	report("delays", _mean(_delays))


static func _mean(a: Array[float]) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / maxf(a.size(), 1.0)
