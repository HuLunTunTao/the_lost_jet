extends "res://scripts/test/enterprise_checks.gd"

func _loaded(paths: Array) -> int:
	var n := 0
	for p in paths:
		if ResourceLoader.has_cached(p): n += 1
	return n

func _run() -> void:
	var sources := ["res://scene/world/wells/qiming_hub.tscn","res://scene/world/wells/red_iron_belt.tscn","res://scene/world/wells/shattered_rim.tscn"]
	var art := ["res://resource/ui/starmap/qiming.png","res://resource/ui/starmap/iron.png","res://resource/ui/starmap/rim.png","res://resource/sprite/station/station_twin_tower.png"]
	check(sources.all(func(path: String) -> bool: return ResourceLoader.exists(path,"PackedScene")),"冷启动检测使用实际可玩井场景")
	var scenes_before := _loaded(sources)
	check(scenes_before==0,"进入知识库前未缓存真实井场景")
	var art_before := _loaded(art)
	var s := KnowledgeFixtures.large()
	var kb := s.knowledge()
	var mem_before := OS.get_static_memory_usage()
	var keys := kb.search("",[],0,4000)
	print("knowledge cold-index memory delta=",OS.get_static_memory_usage()-mem_before," source scenes=",_loaded(sources)," known-media delta=",_loaded(art)-art_before)
	check(_loaded(sources)==scenes_before and _loaded(art)==art_before,"目录不实例化井场景或加载正式井贴图")
	check(keys.size()>=2000,"2000 条以上公开实体")
	check(kb.can_open("planet/red_iron_belt/planet") and kb.can_open("planet/qiming_hub/planet"),"跨井同名实体")
	check(kb.search("伴星",["planet"],40).size()==40,"分页")
	check(KnowledgeRef.parse(KnowledgeRef.key("station","x/y%20"))[-1]=="x/y%20","规范键单次解码")
	for bad in ["station//x","planet/planet","res://abc","well/","station/a%2"]: check(KnowledgeRef.parse(bad).is_empty(),"拒绝 "+bad)
	var timings := PackedInt64Array()
	for i in 32:
		var t := Time.get_ticks_usec()
		kb.search("伴星 3")
		timings.append(Time.get_ticks_usec()-t)
	timings.sort()
	print("knowledge_index samples=32 entities=",keys.size()," hot_search_us_p95=",timings[30]," rebuilds=",kb.builds)
	done("knowledge_index")
