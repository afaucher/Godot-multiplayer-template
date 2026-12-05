extends TestCase
## NetLink's reliable path (docs/networking.md 6, the template's one core change): under `coast`, about `loss` of the
## reliable events are "lost" once and arrive a round trip late, holding back the ones behind them; nothing is dropped
## and the order never changes.

const N := 4000


func setup() -> void:
	var link := NetLink.new("coast", 7)
	var at := 0
	for i in N:
		link.push_reliable(at, i)
		at += 8000   # one event every 8 ms
	var got: Array = []
	var late := 0
	var t := 0
	while got.size() < N and t < at + 2_000_000:
		for item: Variant in link.pop_due(t):
			got.append(item)
			# Sent at item * 8 ms: anything later than latency + jitter + a frame was held back by a resend.
			if t - int(item) * 8000 > int((link.latency_ms + link.jitter_ms) * 1000.0) + 1000:
				late += 1
		t += 1000
	eq(got.size(), N, "every reliable event arrives")
	var in_order := true
	for i in got.size():
		if int(got[i]) != i:
			in_order = false
			break
	check(in_order, "in order, once each")
	var rate := float(link.resent) / N
	check(rate > 0.008 and rate < 0.025, "about the link's 1.5%% are resent (%d, %.2f%%)" % [link.resent, rate * 100.0])
	check(late >= link.resent, "a resend delays its event and the ones queued behind it (%d late, %d resent)" % [late, link.resent])
	eq(NetLink.new("off", 7).resent, 0, "off resends nothing")
	finish()
