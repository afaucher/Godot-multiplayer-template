class_name Toasts
extends Control
## Short messages stacked at the top centre ("Ava took over from Rook", "The host ended the session"). Each fades after
## HOLD seconds; at most MAX show at once.

const HOLD := 4.0
const MAX := 4

var _box: VBoxContainer


func _ready() -> void:
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box = UiKit.vbox(6)
	_box.name = "Stack"
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_box.position.y = 70
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH


func show_toast(text: String) -> void:
	print("[UI] toast: %s" % text)
	var p := UiKit.panel("Toast")
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UiKit.label(text, UiKit.FONT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	_box.add_child(p)
	while _box.get_child_count() > MAX:
		var old := _box.get_child(0)
		_box.remove_child(old)
		old.queue_free()
	var tw := p.create_tween()
	tw.tween_interval(HOLD)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(p.queue_free)


func count() -> int:
	return _box.get_child_count()


func texts() -> Array[String]:
	var out: Array[String] = []
	for p in _box.get_children():
		out.append((p.get_child(0) as Label).text)
	return out
