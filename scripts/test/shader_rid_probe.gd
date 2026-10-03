extends SceneTree

## 退出时 DummyShader RID 的缩小复现。不进入 check.py 门禁。
## SHADER_RID_MODE：
##   showcase                         完整综合场景（Ground 脚本会创建激光合批）
##   ready:batch,fleet                激光合批 + 场景内舰队生成
##   ready:batch,station              激光合批 + 6 座空间站
##   ready:batch,fleet,station        上面两项叠加，对应综合场景的 4 个 DummyShader
##   quadstation                      QuadMesh/MultiMesh + 一座空间站
## 仅在预加载 ASan 运行时的官方 Godot 上观察到泄漏；同一命令不预加载则没有这些 RID。


func _initialize() -> void:
	var mode := OS.get_environment("SHADER_RID_MODE")
	print("shader_rid_probe mode=%s class_npc=%s" % [mode, ClassDB.class_exists("NpcController")])
	_go.bind(mode).call_deferred()


func _go(mode: String) -> void:
	if mode == "autoload" or mode == "":
		pass
	elif mode == "showcase":
		await _instance_scene("res://scene/test/space_showcase_test.tscn")
	elif mode.begins_with("scene:"):
		await _instance_scene(mode.substr(6))
	elif mode.begins_with("shader:"):
		await _use_shader(mode.substr(7))
	elif mode.begins_with("drop:"):
		await _showcase_filtered(mode.substr(5).split(","), false)
	elif mode.begins_with("plain:"):
		await _plain_scenes(mode.substr(6).split(","))
	elif mode == "noscript":
		await _showcase_noscript(PackedStringArray())
	elif mode.begins_with("ready:"):
		await _ready_bits(mode.substr(6))
	elif mode == "quadstation":
		await _quad_station()
	else:
		push_error("shader_rid_probe unknown mode %s" % mode)
		quit(2)
		return
	print("shader_rid_probe done")
	quit(0)


func _instance_scene(path: String) -> void:
	var packed := load(path) as PackedScene
	print("shader_rid_probe scene %s loaded=%s" % [path, packed != null])
	if packed == null:
		return
	var node := packed.instantiate()
	root.add_child(node)
	await process_frame
	node.free()
	await process_frame


func _use_shader(path: String) -> void:
	var shader := load(path) as Shader
	print("shader_rid_probe shader %s loaded=%s" % [path, shader != null])
	if shader == null:
		return
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var rect := ColorRect.new()
	rect.material = mat
	root.add_child(rect)
	await process_frame
	rect.free()
	await process_frame


func _plain_scenes(paths: PackedStringArray) -> void:
	var host := Node2D.new()
	root.add_child(host)
	for path in paths:
		var packed := load(path) as PackedScene
		print("shader_rid_probe plain %s loaded=%s" % [path, packed != null])
		if packed == null:
			continue
		host.add_child(packed.instantiate())
	await process_frame
	host.free()
	await process_frame


func _fleet_scale(spec: String) -> void:
	var parts := spec.split(",")
	var fighters := int(parts[0]) if parts.size() > 0 else 0
	var cruisers := int(parts[1]) if parts.size() > 1 else 0
	var stations := int(parts[2]) if parts.size() > 2 else 0
	var host := Node2D.new()
	root.add_child(host)
	var arena := Node2D.new()
	arena.name = "Arena"
	host.add_child(arena)
	var packed := load("res://scene/ground/fleet_spawner.tscn") as PackedScene
	var fleet: Node = packed.instantiate()
	fleet.name = "FleetSpawner"
	fleet.set("initial_fighters", fighters)
	fleet.set("initial_cruisers", cruisers)
	fleet.set("spawn_infinite_fuel", true)
	fleet.set("spawn_infinite_ammo", true)
	host.add_child(fleet)
	fleet.call("spawn_initial")
	var station_scene := load("res://scene/entity/building/space_station.tscn") as PackedScene
	for i in stations:
		arena.add_child(station_scene.instantiate())
	print("shader_rid_probe fleet fighters=%s cruisers=%s stations=%s ships=%s" % [
		fighters, cruisers, stations, fleet.get("spawned_ships")
	])
	await process_frame
	host.free()
	await process_frame


func _showcase_noscript(drop_names: PackedStringArray) -> void:
	var packed := load("res://scene/test/space_showcase_test.tscn") as PackedScene
	var node := packed.instantiate()
	node.set_script(null)
	var removed: PackedStringArray = []
	for child in node.get_children():
		if drop_names.has(child.name):
			removed.append(child.name)
			node.remove_child(child)
			child.free()
	print("shader_rid_probe noscript removed=%s" % ",".join(removed))
	root.add_child(node)
	await process_frame
	node.free()
	await process_frame


func _quad_station() -> void:
	var host := Node2D.new()
	root.add_child(host)
	var mesh_instance := MultiMeshInstance2D.new()
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	var quad := QuadMesh.new()
	quad.size = Vector2(32, 32)
	multimesh.mesh = quad
	multimesh.instance_count = 1
	mesh_instance.multimesh = multimesh
	host.add_child(mesh_instance)
	var station := (load("res://scene/entity/building/space_station.tscn") as PackedScene).instantiate()
	host.add_child(station)
	print("shader_rid_probe quadstation")
	await process_frame
	host.free()
	await process_frame


func _ready_bits(flags: String) -> void:
	var packed := load("res://scene/test/space_showcase_test.tscn") as PackedScene
	var node := packed.instantiate()
	node.set_script(null)
	root.add_child(node)
	if flags.contains("pool"):
		var pool_script: GDScript = load("res://scripts/entity/ship/projectile_pool.gd")
		var pool: Node = pool_script.new()
		node.add_child(pool)
	if flags.contains("batch"):
		var batch_script: GDScript = load("res://scripts/vfx/laser_vfx_batch.gd")
		node.add_child(batch_script.new())
	if flags.contains("camera"):
		var camera := node.get_node("ObserverCamera") as Camera2D
		camera.make_current()
	if flags.contains("nav"):
		var grid := NpcNavGrid.new()
		grid.bounds = Rect2(-2400, -2400, 4800, 4800)
		node.add_child(grid)
	if flags.contains("parallax"):
		var bg: Node = node.get_node("BackgroundLayer/SpaceBackground")
		var mat := bg.material as ShaderMaterial
		if mat:
			mat.set_shader_parameter("offset", Vector2(10, 10))
		bg.call("request_bake")
	if flags.contains("fleet"):
		node.get_node("FleetSpawner").call("spawn_initial")
	if flags.contains("station"):
		var station_scene := load("res://scene/entity/building/space_station.tscn") as PackedScene
		var arena := node.get_node("Arena")
		for _i in 6:
			arena.add_child(station_scene.instantiate())
	print("shader_rid_probe ready %s" % flags)
	await process_frame
	node.free()
	await process_frame


func _showcase_filtered(names: PackedStringArray, keep_listed: bool) -> void:
	var packed := load("res://scene/test/space_showcase_test.tscn") as PackedScene
	if packed == null:
		push_error("shader_rid_probe missing showcase")
		return
	var node := packed.instantiate()
	var removed: PackedStringArray = []
	for child in node.get_children():
		var listed := names.has(child.name)
		if listed == keep_listed:
			continue
		removed.append(child.name)
		node.remove_child(child)
		child.free()
	print("shader_rid_probe showcase filter keep=%s removed=%s" % [keep_listed, ",".join(removed)])
	root.add_child(node)
	await process_frame
	node.free()
	await process_frame
