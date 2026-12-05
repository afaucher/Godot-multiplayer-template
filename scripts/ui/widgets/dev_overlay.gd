class_name DevOverlay
extends Label
## F3 dev overlay and the "show FPS" / "show net stats" settings: FPS, frame time, and per-peer ping, loss and the
## interpolation delay while online. Hidden unless toggled (F3) or a setting asks for it.

var show_fps := false
var show_net := false
var _t := 0.0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size", UiKit.FONT_SMALL)
	add_theme_color_override("font_color", Palette.GOOD)
	add_theme_color_override("font_outline_color", Color.BLACK)
	add_theme_constant_override("outline_size", 4)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 8)
	apply_settings(GameSettings.load_settings())


func apply_settings(d: Dictionary) -> void:
	show_fps = bool(d["show_fps"])
	show_net = bool(d["show_net_stats"])
	visible = show_fps or show_net


func _process(delta: float) -> void:
	_t -= delta
	if not visible or _t > 0.0:
		return
	_t = 0.25
	text = "\n".join(lines())


func lines() -> Array[String]:
	var out: Array[String] = ["%d fps  %.1f ms" % [Engine.get_frames_per_second(), 1000.0 / maxf(Engine.get_frames_per_second(), 1.0)]]
	if Session.online() and not Session.is_solo():
		out.append("link %s" % Session.link_preset)
		for e: Dictionary in Session.roster():
			if not bool(e["bot"]) and int(e["peer"]) != Session.local_id():
				out.append("%s  %d ms" % [e["name"], roundi(float(e["rtt"]))])
		if not Session.is_host():
			out.append("ping %d ms (jitter %.1f)" % [roundi(Session.clock.rtt_ms), Session.clock.jitter_ms])
		out.append("stale %d  refused %d" % [Session.stream.stale_epoch, Session.stream.refused])
	return out
