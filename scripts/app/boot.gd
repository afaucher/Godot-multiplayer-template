class_name Boot
extends Node
## Entry point (scenes/boot.tscn; babamech / cast). Loads the settings, registers the input actions, applies video and
## audio before the first frame, then opens the menu. Command-line options go after `--` (OS.get_cmdline_user_args()):
const HELP := """Options (after --):
  --run-test <name>        run res://tests/<name>.gd and quit with its result (exports have no tests: exit 2)
  --scene <res path>       open this scene instead of the menu
  --settings-file <path>   read and write settings there instead of user://settings.cfg
  --menu-screen <page>     open the menu on main | settings | browse | direct
  --menu-shot <png>        save a screenshot of the menu once it shows, then quit
  --solo                   start a solo session straight away
  --net-host               host on ENet (--net-port, default 24600)
  --net-join <ip[:port]>   join an ENet host
  --net-port <n>           the ENet port
  --net-name <name>        play under this name (not saved)
  --net-link <preset>      the simulated link when hosting: off | coast | rough
  --mode <id>              the game mode to host
  --opts <k=v,...>         host: match options, e.g. points=3,ball_speed=fast
  --seed <n>               fixed match seed (host)
  --auto-launch <n>        host: start the match once n players are in (bots fill the rest)
  --auto-relaunch          host: start again after every results board
  --auto-quit              quit after the first match's results (host) or when the session ends (client)
  --auto-play              the mode's bot behaviour plays this machine's own seat (modes with an autopilot)
  --help                   print this and quit
Steam's +connect_lobby <id> (launched to accept an invite) joins that lobby."""

const MENU_SCENE := "res://scenes/menu.tscn"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--help"):
		print(HELP)
		get_tree().quit(0)
		return
	var settings_file := arg_value(args, "--settings-file")
	if settings_file != "":
		GameSettings.path = settings_file
	var test := arg_value(args, "--run-test")
	if test != "":
		InputSetup.setup(false)   # defaults only: a player's rebinds never leak into a test
		_run_test(test)
		return
	InputSetup.setup(true)
	GameSettings.apply(GameSettings.load_settings())
	print("[Flow] boot %s" % BuildVersion.text())
	if CrewAuto.wanted(args):
		var auto := CrewAuto.new()
		auto.name = "CrewAuto"
		auto.configure(args)
		get_tree().root.add_child.call_deferred(auto)
	var lobby := _connect_lobby(OS.get_cmdline_args())
	if lobby != 0:
		Session.join_lobby.call_deferred(lobby)
	var scene := arg_value(args, "--scene")
	if scene == "":
		var page := arg_value(args, "--menu-screen")
		if page != "":
			_menu_page = page
		get_tree().node_added.connect(_on_node_added)
	var shot := arg_value(args, "--menu-shot")
	if shot != "":
		get_tree().create_timer(1.5, true).timeout.connect(Boot.save_shot.bind(shot))
	get_tree().change_scene_to_file.call_deferred(scene if scene != "" else MENU_SCENE)


var _menu_page := ""


## --menu-shot: save what the window shows as a PNG and quit (2 = no pixels, e.g. headless).
static func save_shot(path: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var img := tree.root.get_texture().get_image()
	if img == null or img.is_empty():
		printerr("[Boot] no pixels to save (headless?)")
		tree.quit(2)
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := img.save_png(path)
	print("[Boot] menu shot %s (%s)" % [path, error_string(err)])
	tree.quit(0 if err == OK else 1)


func _on_node_added(n: Node) -> void:
	if n is Screens:
		get_tree().node_added.disconnect(_on_node_added)
		if _menu_page != "":
			(n as Screens).menu_page = _menu_page


## The value after `key`, or "".
static func arg_value(args: PackedStringArray, key: String) -> String:
	var i := args.find(key)
	if i >= 0 and i + 1 < args.size():
		return args[i + 1]
	return ""


## Steam's "+connect_lobby <id>" (an invite accepted while the game wasn't running), or 0.
static func _connect_lobby(args: PackedStringArray) -> int:
	var v := arg_value(args, "+connect_lobby")
	return int(v) if v.is_valid_int() else 0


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
