extends Control
## Placeholder start screen until the main menu lands (M1): the game's name and the build stamp. Built in code with
## set_anchors_and_offsets_preset (babamech: set_anchors_preset on a Control already in the tree keeps a zero size).


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.color = Color(0.08, 0.09, 0.11)
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var title := Label.new()
	title.name = "Title"
	title.text = ProjectSettings.get_setting("application/config/name", "Game")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 48)
	add_child(title)
	title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(BuildVersion.make_label())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit()
