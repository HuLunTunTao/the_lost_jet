extends MissileSimulation

## 实验批量导弹：状态/RID由原生管理，规则与特效在即时引爆事件中接回现有系统。
const _Roster := preload("res://scripts/ground/combat_roster.gd")
const _Probe := preload("res://scripts/debug/perf_probe.gd")
const TEXTURE: Texture2D = preload("res://resource/sprite/weapon/klaed_torpedo.png")


func _ready() -> void:
	add_to_group(&"missile_batch")
	var meshes: Array = []
	for frame in 3:
		# MultiMesh不使用AtlasTexture的子区域；直接写图集UV，保持11x22三帧的裁切。
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(-12.1, -24.2, 0), Vector3(12.1, -24.2, 0),
			Vector3(12.1, 24.2, 0), Vector3(-12.1, 24.2, 0)])
		var u0 := float(frame * 11) / TEXTURE.get_width()
		var u1 := float((frame + 1) * 11) / TEXTURE.get_width()
		var v1 := 22.0 / TEXTURE.get_height()
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
			Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, v1), Vector2(u0, v1)])
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
		var quad := ArrayMesh.new()
		quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_2D
		mesh.mesh = quad
		var instance := MultiMeshInstance2D.new()
		instance.multimesh = mesh
		instance.texture = TEXTURE
		add_child(instance)
		meshes.append(mesh)
	configure_draw(meshes)
	detonated.connect(_on_detonated)
	set_physics_process(true)
	set_process(true)


func launch(origin: Vector2, direction: Vector2, team: int, damage: int, speed: float,
		damage_type: CombatDamage.Type, radius: float, target: Combatant, owner_ship: Node) -> bool:
	var facing := direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	var handle := spawn({"position": origin, "velocity": facing * speed, "speed": speed,
		"rotation": facing.angle(), "team": team, "damage": damage, "damage_type": damage_type,
		"radius": radius, "target": target, "owner": owner_ship, "life": 3.5, "turn": 5.5, "padding": 28.0})
	if handle == 0:
		push_error("missile batch rejected spawn")
		return false
	_Probe.bump(&"missile.spawn.batch")
	return true


func _on_detonated(event: Dictionary) -> void:
	_Probe.bump(&"missile.detonate.batch")
	var position: Vector2 = event.position
	var radius: float = event.radius
	var team: int = event.team
	if multiplayer.multiplayer_peer == null or is_multiplayer_authority():
		var roster = _Roster.from_node(self)
		if roster:
			roster.for_each_missile_hostile_ship(position, team, radius + 128.0, func(other: Ship) -> void:
				if position.distance_to(other.global_position) <= radius + other.hull_radius():
					CombatDamage.apply_to(other, event.damage, event.damage_type)
			)
		else:
			for node in get_tree().get_nodes_in_group(&"plane"):
				if is_instance_valid(node) and node is Ship and not node.is_dead and node.team_id != team:
					if position.distance_to(node.global_position) <= radius + node.hull_radius():
						CombatDamage.apply_to(node, event.damage, event.damage_type)
	var host := get_tree().current_scene
	if host == null:
		host = get_tree().root
	ExplosionFx.play_at(host, position, 0.15, 1.0, true, 3.5)
