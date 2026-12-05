class_name Boot
extends Node
## Entry point (scenes/boot.tscn). From babamech / cast. A plain run opens the main menu (M1: until then a title
## placeholder). Command-line options go after `--` (OS.get_cmdline_user_args()):
##   --run-test <name>    run res://tests/<name>.gd and quit with its result (test_runner.ps1). In an exported build the
##                        tests are not packed: it finds none and exits 2.
##   --scene <res path>   open this scene instead of the menu
##   --help               print these options and quit
## More arrive with their milestones (docs/SPEC.md section 9.3): --settings-file, --seed, --menu-screen, --net-*, ...

const MENU_SCENE := "res://scenes/title.tscn"
const HELP := """Options (after --):
  --run-test <name>    run res://tests/<name>.gd and quit
  --scene <res path>   open this scene instead of the menu
  --help               print this and quit"""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--help"):
		print(HELP)
		get_tree().quit(0)
		return
	var test := arg_value(args, "--run-test")
	if test != "":
		_run_test(test)
		return
	print("[Flow] boot %s" % BuildVersion.text())
	var scene := arg_value(args, "--scene")
	get_tree().change_scene_to_file.call_deferred(scene if scene != "" else MENU_SCENE)


## The value after `key`, or "".
static func arg_value(args: PackedStringArray, key: String) -> String:
	var i := args.find(key)
	if i >= 0 and i + 1 < args.size():
		return args[i + 1]
	return ""


func _run_test(test_name: String) -> void:
	# Every test starts from the same global seed (bridge-to-friendship), so a test that forgets its own RNG still
	# behaves the same on every run. Gameplay never uses the global RNG (test_net_contract).
	seed(20260808)
	var path := "res://tests/%s.gd" % test_name
	if not ResourceLoader.exists(path):
		printerr("No such test: " + path)
		print(">>> [TEST FAILED] %s <<<" % test_name)
		get_tree().quit(2)
		return
	var script: GDScript = load(path)
	# A script that fails to parse loads as null or uninstantiable: fail loudly instead of hanging the runner.
	if script == null or not script.can_instantiate():
		printerr("Test failed to load (parse error?): " + path)
		print(">>> [TEST FAILED] %s <<<" % test_name)
		get_tree().quit(3)
		return
	var t: Node = script.new()
	t.name = test_name
	get_tree().root.add_child.call_deferred(t)
