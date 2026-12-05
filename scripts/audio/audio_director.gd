class_name AudioDirector
extends Node
## The `Audio` autoload (docs/SPEC.md 4): plays short generated sounds on the buses of default_bus_layout.tres, so the
## template ships no audio files. play(id) for a sound from SOUNDS; a game adds its own ids with add_sound(). Volumes are
## the buses' (GameSettings.apply); "mute when unfocused" is handled here.
##
## SOUNDS: id -> {bus, notes: [[freq Hz, seconds], ...], wave: sine|square|noise, gain}. Each is rendered once to an
## AudioStreamWAV (16-bit mono, 22050 Hz) on first use.

const RATE := 22050
const VOICES := 8
const SOUNDS := {
	"ui_move": {"bus": "UI", "notes": [[880.0, 0.03]], "wave": "sine", "gain": 0.25},
	"ui_accept": {"bus": "UI", "notes": [[660.0, 0.04], [990.0, 0.06]], "wave": "sine", "gain": 0.3},
	"ui_back": {"bus": "UI", "notes": [[520.0, 0.04], [390.0, 0.06]], "wave": "sine", "gain": 0.3},
	"countdown": {"bus": "UI", "notes": [[740.0, 0.08]], "wave": "square", "gain": 0.15},
	"go": {"bus": "UI", "notes": [[1180.0, 0.18]], "wave": "square", "gain": 0.15},
	"join": {"bus": "UI", "notes": [[523.0, 0.06], [784.0, 0.1]], "wave": "sine", "gain": 0.3},
	"leave": {"bus": "UI", "notes": [[784.0, 0.06], [523.0, 0.1]], "wave": "sine", "gain": 0.3},
	"hit": {"bus": "SFX", "notes": [[440.0, 0.05]], "wave": "square", "gain": 0.2},
	"goal": {"bus": "SFX", "notes": [[180.0, 0.25]], "wave": "noise", "gain": 0.25},
	"win": {"bus": "SFX", "notes": [[523.0, 0.1], [659.0, 0.1], [784.0, 0.1], [1046.0, 0.3]], "wave": "sine", "gain": 0.35},
}

var _defs: Dictionary = SOUNDS.duplicate(true)
var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var mute_unfocused := false
## Nothing plays headless or on the Dummy driver (tests): a voice still playing at quit leaks its playback, which the
## test runner rejects, and nobody hears it anyway.
var silent := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	silent = DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy"
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.name = "Voice%d" % i
		add_child(p)
		_players.append(p)


func add_sound(id: String, def: Dictionary) -> void:
	_defs[id] = def
	_streams.erase(id)


func has_sound(id: String) -> bool:
	return _defs.has(id)


func play(id: String, pitch: float = 1.0) -> void:
	if not _defs.has(id) or silent:
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream(id)
	p.bus = str(_defs[id].get("bus", "SFX")) if AudioServer.get_bus_index(str(_defs[id].get("bus", "SFX"))) >= 0 else "Master"
	p.pitch_scale = pitch
	p.play()


## The rendered stream for a sound (cached).
func stream(id: String) -> AudioStreamWAV:
	if not _streams.has(id):
		_streams[id] = render(_defs[id])
	return _streams[id]


## A sound definition rendered to 16-bit mono PCM. Noise uses its own fixed-seed generator (cosmetic; never global).
static func render(def: Dictionary) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var data := PackedByteArray()
	var gain := float(def.get("gain", 0.3))
	var wave := str(def.get("wave", "sine"))
	for note: Array in def.get("notes", []):
		var f := float(note[0])
		var n := int(float(note[1]) * RATE)
		for i in n:
			var t := float(i) / RATE
			var env := minf(1.0, float(i) / 80.0) * minf(1.0, float(n - i) / 400.0)
			var v := 0.0
			match wave:
				"square":
					v = 1.0 if fmod(t * f, 1.0) < 0.5 else -1.0
				"noise":
					v = rng.randf_range(-1.0, 1.0) * (1.0 - float(i) / n)
				_:
					v = sin(TAU * f * t)
			var s := clampi(int(v * env * gain * 32767.0), -32768, 32767)
			data.append(s & 0xFF)
			data.append((s >> 8) & 0xFF)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w


func _notification(what: int) -> void:
	if not mute_unfocused:
		return
	var master := AudioServer.get_bus_index("Master")
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		AudioServer.set_bus_mute(master, true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		AudioServer.set_bus_mute(master, float(GameSettings.load_settings()["master"]) <= 0.001)


func _exit_tree() -> void:
	# A voice still playing at quit leaks its playback (the runner fails on the leak warning).
	for p in _players:
		p.stop()
		p.stream = null
	_streams.clear()
