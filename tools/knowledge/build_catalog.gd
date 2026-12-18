extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["--check","--build"]:
		printerr("Usage: godot --headless --path . -s res://tools/knowledge/build_catalog.gd -- --build|--check")
		quit(2)
		return
	var script := load("res://addons/world_catalog/builder.gd") as GDScript
	if not script or not script.can_instantiate():
		printerr("Cannot load world catalog builder")
		quit(1)
		return
	var builder: RefCounted = script.new()
	var ok: bool = builder.run(args[0] == "--check")
	for error in builder.errors: printerr(error)
	if ok: print("World catalog ", "current" if args[0] == "--check" else "built")
	quit(0 if ok else 1)
