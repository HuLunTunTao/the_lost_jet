extends SceneTree

## godot --path . -s scripts/test/deferred_check_runner.gd -- --mode=all|stale|well --well=qiming_hub
## 由 CPP_DRAW_TEST_SCRIPT=res://tools/bake_well_visuals.gd 延迟加载；仅在真实渲染器运行。
func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("需要可绘制窗口，headless 不写入发布资源")
		quit(2)
		return
	var options := {"mode":"stale","well":"","output":"user://well_baked"}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=",true,1)
		if pair.size()==2 and options.has(pair[0]): options[pair[0]]=pair[1]
	var state := UniverseState.create_new()
	if options.mode not in ["well","all","stale"] or (options.mode=="well" and not state.get_well(options.well)):
		printerr("无效模式或井 ID");quit(2);return
	var service := WellVisualService.new()
	root.add_child(service)
	service.bind(state)
	service.attach_consumer(root)
	var out: String = options.output
	if DirAccess.make_dir_recursive_absolute(out) != OK: quit(2);return
	var manifest := {}
	var count := 0
	for id: StringName in state.wells:
		if options.mode=="well" and id!=options.well: continue
		for kind: StringName in [&"icon",&"preview"]:
			var d:=service._slot(id,kind)
			if d.override: continue
			var path:=out.path_join(str(d.key)+".png")
			if options.mode!="stale" or not FileAccess.file_exists(path) or not service._valid(Image.load_from_file(path),WellVisualService.SIZE[kind],kind):
				service.request(id,kind)
				for frame in 600:
					await process_frame
					if service._memory.has(d.key) or d.failed: break
				if not service._memory.has(d.key):
					printerr("烘焙失败: ",id,"/",kind);quit(1);return
				var tex: Texture2D=service._memory[d.key].tex
				if tex.get_image().save_png(path)!=OK: quit(1);return
				count+=1
			manifest[d.key]={"id":id,"kind":kind,"file":path.get_file(),"sha256":FileAccess.get_sha256(path)}
	var file:=FileAccess.open(out.path_join("baked.json"),FileAccess.WRITE)
	if not file: quit(1);return
	file.store_string(JSON.stringify(manifest,"\t"));file.close()
	print("well_visuals baked=",count," manifest=",out.path_join("baked.json"))
	quit(0)
