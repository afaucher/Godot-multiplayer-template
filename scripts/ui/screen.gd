class_name Screen
extends Control
## A full-window screen the router (Screens) shows. Built in code in build(); `screens` is set before it enters the tree.
## Every screen names a default focus (gamepad play: tests/test_focus.gd) and answers "back" (Esc / B).

var screens: Screens = null


func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	build()


## Build the controls (called once from _ready).
func build() -> void:
	pass


## The control that takes focus when the screen opens.
func default_focus() -> Control:
	var f := UiKit.focusables(self)
	return f[0] if not f.is_empty() else null


## Esc / B on this screen; return true when handled.
func back() -> bool:
	return false


## The session or match changed: update what is shown.
func refresh() -> void:
	pass


func grab_default_focus() -> void:
	var f := default_focus()
	if f != null and f.is_visible_in_tree():
		f.grab_focus()
