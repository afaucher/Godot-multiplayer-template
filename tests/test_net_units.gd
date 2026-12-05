extends TestCase
## The session layer's pure parts, in one process: NetSeats (take / release / epochs / history), NetStream's codec
## (quantisation, angles, epochs, MTU) and NetPuppetBuffer (interpolation, extrapolation cap, teleports, adaptive delay).


func setup() -> void:
	_seats()
	_codec()
	_buffer()
	finish()


func _seats() -> void:
	var s := NetSeats.new()
	eq(s.free_count(), 4, "every seat starts with a bot")
	eq(s.take(1), 0, "the host takes seat 0")
	eq(s.take(50), 1, "a joiner takes the lowest bot seat")
	eq(s.take(50), 1, "taking again keeps the seat")
	eq(s.epoch(1), 1, "a hand-over bumps the epoch")
	eq(s.take(60, 3), 3, "a specific bot seat can be asked for")
	eq(s.take(70), 2, "the next joiner fills the gap")
	eq(s.take(80), -1, "four humans: full")
	eq(s.release(50), 1, "a leaver's seat goes back")
	eq(s.epoch(1), 2, "and its epoch goes up again")
	check(s.is_bot(1), "a bot plays it now")
	s.note_holder(1, "Rook", true, 0.0)
	s.note_holder(1, "Ava", false, 151.0)
	s.note_holder(1, "Ava", false, 152.0)
	eq((s.seats[1]["history"] as Array).size(), 2, "history keeps each change once")
	var t := NetSeats.new()
	t.from_array(s.to_array())
	eq(t.to_array(), s.to_array(), "the seat table survives the wire")


func _codec() -> void:
	var st := NetStream.new()
	st.configure([{"name": "x", "kind": "mm", "interp": "hermite", "vel": "vx"}, {"name": "vx", "kind": "mm"},
		{"name": "yaw", "kind": "angle", "interp": "angle"}, {"name": "f", "kind": "u8", "interp": "step"}])
	var entries := []
	for a in 4:
		entries.append([a, 300 + a, 1000.25, {"x": -1.23456, "vx": 4.5, "yaw": -2.0, "f": 7}])
	var bytes := st.encode(entries)
	check(bytes.size() + NetWire.HEADER < NetStream.MTU, "four actors fit one packet (%d bytes)" % bytes.size())
	var back := st.decode(bytes, 1000.3)
	eq(back.size(), 4, "every entry decodes")
	eq(int(back[2][0]), 2, "actor id")
	eq(int(back[2][1]), (302 & 0xFF), "the epoch rides in 8 bits")
	near(float(back[2][2]), 1000.25, 0.0015, "sample time to the ms")
	near(float((back[2][3] as Dictionary)["x"]), -1.23456, 0.0006, "positions to the mm")
	near(float((back[2][3] as Dictionary)["yaw"]), -2.0, 0.001, "angles to 16 bits")
	eq(int((back[2][3] as Dictionary)["f"]), 7, "step fields exact")
	var many := []
	for a in NetStream.MAX_ACTORS + 5:
		many.append([a, 0, 1.0, {"x": 1.0, "vx": 0.0, "yaw": 0.0, "f": 0}])
	check(st.encode(many).size() + NetWire.HEADER < NetStream.MTU, "even MAX_ACTORS entries stay under the MTU")
	st.free()


func _buffer() -> void:
	var b := NetPuppetBuffer.new([{"name": "x", "interp": "hermite", "vel": "vx"}, {"name": "vx", "interp": "linear"},
		{"name": "a", "interp": "angle"}, {"name": "tp", "interp": "step"}])
	for i in 10:
		var t := i * 0.1
		b.push({"t": t, "x": t * 2.0, "vx": 2.0, "a": 3.0 + t, "tp": 0}, t + 0.05)
	near(float(b.sample(0.45)["x"]), 0.9, 0.0001, "hermite on a straight line is exact between samples")
	near(float(b.sample(0.95)["x"]), 1.9, 0.0001, "extrapolates along the velocity")
	near(float(b.sample(5.0)["x"]), 1.8 + 2.0 * NetPuppetBuffer.EXTRAP_MAX, 0.0001, "then holds after EXTRAP_MAX")
	check(not b.push({"t": 0.5, "x": 0.0, "vx": 0.0, "a": 0.0, "tp": 0}, 1.0), "an older sample is refused")
	check(absf(wrapf(float(b.sample(0.15)["a"]) - 3.15, -PI, PI)) < 0.001, "angles the short way round")
	near(b.delay, NetPuppetBuffer.DELAY, 0.0001, "a punctual stream sits at the base delay")
	b.push({"t": 1.0, "x": 50.0, "vx": 0.0, "a": 0.0, "tp": 1}, 1.05)
	check(b.take_teleport(), "a teleport is reported once")
	near(float(b.sample(0.95)["x"]), 50.0, 0.0001, "and the puppet jumps instead of sliding")
	var late := NetPuppetBuffer.new([{"name": "x", "interp": "linear"}])
	for i in 30:
		late.push({"t": i * 0.1, "x": 0.0}, i * 0.1 + 0.25)
	check(late.delay > 0.25, "late samples widen the delay (%.3f)" % late.delay)
