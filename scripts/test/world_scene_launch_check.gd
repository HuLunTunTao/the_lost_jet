extends SceneTree

## 在独立 Godot 进程经正式 .tscn 路径启动，无已有会话；用应用正常退出路径收尾。
func _initialize() -> void:
	_launch.call_deferred()


func _launch() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Usage: -- <well_id>")
		quit(2)
		return
	var id := StringName(args[0])
	var path := RpgCatalog.scene_path_for(id)
	if path.is_empty() or change_scene_to_file(path) != OK:
		push_error("无法打开正式井场景 "+str(id))
		quit(1)
		return
	for frame in 30: await process_frame
	var ground := current_scene as GravityWellGround
	var ready := ground != null and ground.scene_file_path == path and ground._well != null and ground._well.well_id == id and ground._jump_gate != null and ground._player != null
	if ready: print("world_scene_launch OK: "+path)
	else: push_error("直接启动未进入目标重力井 "+str(id))
	await SceneManager.request_quit(0 if ready else 1)
