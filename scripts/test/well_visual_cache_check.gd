extends "res://scripts/test/enterprise_checks.gd"


func _run() -> void:
	var state := WellTestFixtures.multi()
	var w := state.current_well()
	var service := WellVisualService.new()
	root.add_child(service)
	service.bind(state)
	service.attach_consumer(root)
	service.clear_test_cache()
	var id := w.well_id
	var original_key: String = service._slot(id,&"preview").key
	var icon_key: String = service._slot(id,&"icon").key
	service.request_preview(id)
	service.request_preview(id)
	check(service._queue.size()==1,"重复请求合并")
	var data := service.descriptor(id,&"preview")
	var ids := []
	for d in data.layers: ids.append(d.id)
	check(ids.size() <= 5 and ids.has(w.visual.preview_focus_id) and ids.has(w.station_id),"预览来自实际目标，限制构图层数")
	var renderer := WellVisualService.RENDERER.instantiate() as WellPreviewRenderer
	root.add_child(renderer)
	renderer.configure(data,Vector2i(1024,512))
	check(Array(renderer.ids)==ids,"实际预览组件和解析层 ID 一致")
	for n in renderer.get_node("Layers").get_children():
		if n is SpacePlanet:
			check(n.ocean_color == w.planets[0].appearance.ocean_color and n.animation_speed == 0,"预览冻结外观且复用战场参数")
	w.planets.reverse()
	w.summary += " 变更"
	service.invalidate(id,UniverseState.Change.INFO)
	check(service._slot(id,&"preview").key==original_key,"改名/信息不重烘焙")
	service.invalidate(id,UniverseState.Change.PREVIEW)
	check(service._slot(id,&"preview").key==original_key,"调整数组顺序不变更主体")
	w.ambient_tint = Color.FUCHSIA
	state.well_changed.emit(id,UniverseState.Change.PREVIEW)
	check(service._slot(id,&"preview").key!=original_key and service._slot(id,&"icon").key==icon_key,"环境只影响预览")
	var previous: Dictionary = service._slot(id,&"icon")
	state.remove_station(w.primary_station_id)
	check(not service._current(previous) and service._slot(id,&"icon").snap.focus!=previous.snap.focus,"移除主体使旧回调无效")
	var clean := WellTestFixtures.multi()
	clean.universe_key = "fixture/cache-independent"
	var gen := service.generation
	service.bind(clean)
	check(service.generation!=gen and service._slot(id,&"icon").key!=icon_key,"不同世界不混用")
	service.clear_test_cache()
	var d := service._slot(id,&"preview")
	var image := Image.create_empty(1024,512,false,Image.FORMAT_RGBA8)
	image.fill(Color.REBECCA_PURPLE)
	var path: String = service._folder() + d.key + ".png"
	DirAccess.make_dir_recursive_absolute(service._folder())
	image.save_png(path)
	service._touch(d,path,FileAccess.get_sha256(path))
	service.request_preview(id)
	await process_frame
	await process_frame
	check(service.stats.disk==1 and service.stats.renders==0 and service.get_preview(id)!=null,"匹配文件/校验和后零重烘焙")
	service.bind(null)
	service.bind(clean)
	var f := FileAccess.open(path,FileAccess.WRITE)
	f.store_string("broken")
	f.close()
	service.request_preview(id)
	await process_frame
	await process_frame
	if DisplayServer.get_name()=="headless":
		check(service.stats.headless==1 and service.stats.renders==0 and FileAccess.get_sha256(path)=="broken".sha256_text(),"损坏缓存不接受，headless 不写黑图")
	service.limits[&"icon"] = 128*128*4
	for key: StringName in [&"qiming_hub",&"red_iron_belt",&"shattered_rim"]:
		service._install(service._slot(key,&"icon"),clean.get_well(key).planets[0].still,Vector2i(128,128))
	check(service.stats.evictions>=2,"低预算按最近使用淘汰")
	gen = service.generation
	var old := service._slot(id,&"preview")
	service.request_icon(id)
	service.bind(state)
	check(not service._current(old) and service._queue.is_empty() and service.generation>gen,"切换会话取消迟到任务")
	for i in 20:
		service.attach_consumer(renderer)
		service.detach_consumer(renderer)
	check(service._consumers.size()==1,"20次开关没有遗留订阅")
	service.detach_consumer(root)
	check(service._queue.is_empty() and not service.is_processing(),"隐藏后停止消费")
	renderer.queue_free()
	service.queue_free()
	await process_frame
	done("well_visual_cache")
