extends Node

const LAUNCH_MENU_SCENE: PackedScene = preload("res://scene/boot/launch_menu.tscn")
const ServerBootstrap: GDScript = preload("res://scripts/net/server_bootstrap.gd")

const DEFAULT_PORT: int = 43003


func _ready() -> void:
	var wants_server: bool = _has_flag("--server") or OS.has_feature("dedicated_server")

	if wants_server:
		var port: int = get_port_arg()
		var headless: bool = _is_headless()
		GameLog.info("boot", "entering server mode; port=%d headless=%s" % [port, str(headless)])
		ServerBootstrap.start(port, headless)
		return

	GameLog.info("boot", "showing launch menu; headless=%s" % str(_is_headless()))
	add_child(LAUNCH_MENU_SCENE.instantiate())


static func get_port_arg(default_port: int = DEFAULT_PORT) -> int:
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	var idx: int = args.find("--port")
	if idx >= 0 and idx + 1 < args.size():
		return int(args[idx + 1])
	return default_port


static func _has_flag(flag: String) -> bool:
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	return args.has(flag)


static func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"
