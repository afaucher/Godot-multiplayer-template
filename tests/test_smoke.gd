extends TestCase
## The project opens: settings the template relies on, the engine is the pinned one, the start screen builds and fills
## the 1600x900 canvas. Runs first in -TestAll (the runner stops the batch when it fails).


func setup() -> void:
	eq(ProjectSettings.get_setting("display/window/size/viewport_width"), 1600, "canvas width")
	eq(ProjectSettings.get_setting("display/window/size/viewport_height"), 900, "canvas height")
	eq(ProjectSettings.get_setting("display/window/stretch/mode"), "canvas_items", "stretch mode")
	eq(ProjectSettings.get_setting("application/run/main_scene"), "res://scenes/boot.tscn", "main scene")
	# The engine running the tests is the one godot.manifest pins (godot_env.ps1 refuses any other, this double-checks).
	var tag := ""
	for line in FileAccess.get_file_as_string("res://godot.manifest").split("\n"):
		var code := line.get_slice("#", 0).strip_edges()
		if code.begins_with("godot ") or code.begins_with("godot="):
			tag = code.get_slice("=", 1).strip_edges()
	var v := Engine.get_version_info()
	var running := "%d.%d%s-%s" % [v.major, v.minor, (".%d" % v.patch) if v.patch > 0 else "", v.status]
	eq(running, tag, "engine version matches godot.manifest")
	# Every bus the settings sliders drive exists.
	for bus in ["Master", "Music", "SFX", "UI"]:
		check(AudioServer.get_bus_index(bus) >= 0, "audio bus %s" % bus)
	# The start screen builds and fills the canvas.
	var scene: PackedScene = load("res://scenes/title.tscn")
	check(scene != null, "title scene loads")
	var title: Control = scene.instantiate()
	get_tree().root.add_child(title)
	await frames(2)
	var rect := title.get_global_rect()
	check(rect.size.x >= 1600.0 and rect.size.y >= 900.0, "start screen fills the canvas (%s)" % rect.size)
	check(title.find_child("BuildVersion", true, false) != null, "start screen shows the build stamp")
	title.queue_free()
	await frames(1)
	finish()
