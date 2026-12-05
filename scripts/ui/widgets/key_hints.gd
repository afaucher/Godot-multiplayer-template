class_name KeyHints
extends Control
## F1: the current bindings of every action (flap's key-hint overlay), read from InputSetup so rebinds show.


func _ready() -> void:
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var p := UiKit.panel("Hints")
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 18)
	p.add_child(g)
	for h: String in ["Action", "Keyboard", "Gamepad"]:
		g.add_child(UiKit.label(h, UiKit.FONT_SMALL, Palette.ACCENT))
	for action: String in InputSetup.ACTIONS:
		g.add_child(UiKit.label(str(InputSetup.ACTIONS[action]["label"]), UiKit.FONT_SMALL))
		g.add_child(UiKit.label(InputSetup.action_text(action, "keyboard"), UiKit.FONT_SMALL, Palette.TEXT_DIM))
		g.add_child(UiKit.label(InputSetup.action_text(action, "gamepad"), UiKit.FONT_SMALL, Palette.TEXT_DIM))
