class_name ProjectilePool
extends Node2D

## Ground 上的弹体池。无 Ground 的验收场景仍 instantiate / queue_free。
## 不设同时存活上限：池空则 instantiate，用空闲缓存策略。按场景身份分类。
## 池内弹体隐藏 AnimatedSprite，由本节点 MultiMesh 一次提交。

const GROUND_GROUP := &"ground"
const _Probe := preload("res://scripts/debug/perf_probe.gd")
const BULLET_SHEET: Texture2D = preload("res://resource/img/blue bullet sprite sheet .png")
const SPRITE_OFFSET := Vector2(23, 0.5)
const SPRITE_SIZE := Vector2(64, 32)
const MAX_SPRITES := 2048

var _inactive_by_scene: Dictionary = {}
var _live: Array = []
var _live_count: int = 0
var _mesh_inst: MultiMeshInstance2D
var _multimesh: MultiMesh


func _ready() -> void:
	z_index = 8
	_mesh_inst = MultiMeshInstance2D.new()
	_mesh_inst.name = "ProjectileSprites"
	var atlas := AtlasTexture.new()
	atlas.atlas = BULLET_SHEET
	atlas.region = Rect2(0, 0, SPRITE_SIZE.x, SPRITE_SIZE.y)
	_mesh_inst.texture = atlas
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_2D
	_multimesh.use_colors = true
	var quad := QuadMesh.new()
	quad.size = SPRITE_SIZE
	_multimesh.mesh = quad
	_multimesh.instance_count = MAX_SPRITES
	_multimesh.visible_instance_count = 0
	_mesh_inst.multimesh = _multimesh
	add_child(_mesh_inst)


func idle_count() -> int:
	var n := 0
	for key in _inactive_by_scene.keys():
		n += (_inactive_by_scene[key] as Array).size()
	return n


func live_count() -> int:
	return _live_count


func acquire(scene: PackedScene) -> Node:
	if scene == null:
		return null
	var key := scene.resource_path
	if key.is_empty():
		key = str(scene.get_instance_id())
	var idle: Array = _inactive_by_scene.get(key, [])
	var bullet: Node = null
	while not idle.is_empty() and bullet == null:
		var candidate = idle.pop_back()
		if is_instance_valid(candidate):
			bullet = candidate
	_inactive_by_scene[key] = idle
	if bullet == null:
		bullet = scene.instantiate()
		bullet.set_meta(&"pool_scene_key", key)
		_Probe.bump(&"projectile.alloc")
	else:
		_Probe.bump(&"projectile.reuse")
	bullet.set_meta(&"projectile_pool", self)
	_live_count += 1
	_live.append(bullet)
	_Probe.bump(&"projectile.acquire")
	_Probe.note_peak(&"projectile.live", float(_live_count))
	_Probe.note_peak(&"projectile.idle", float(idle_count()))
	if bullet.has_method("prepare_pooled"):
		bullet.call("prepare_pooled")
	else:
		bullet.set_process(false)
	return bullet


func tick(delta: float) -> void:
	var write := 0
	for i in _live.size():
		var bullet = _live[i]
		if not is_instance_valid(bullet):
			continue
		if bullet.get_parent() != null and bullet.has_method("batch_tick"):
			bullet.call("batch_tick", delta)
		if is_instance_valid(bullet) and bullet.get_parent() != null:
			_live[write] = bullet
			write += 1
	if write != _live.size():
		_live.resize(write)
	var upload_started := _Probe.begin()
	_upload_sprites()
	_Probe.end(&"ProjectilePool.upload", upload_started)


func _upload_sprites() -> void:
	if _multimesh == null:
		return
	var xf := global_transform.affine_inverse()
	var live_n := _live.size()
	if live_n > MAX_SPRITES:
		_Probe.note_peak(&"projectile.sprite_cap", float(live_n))
	var n := mini(live_n, MAX_SPRITES)
	for i in n:
		var bullet = _live[i]
		if not (bullet is Node2D):
			continue
		var node := bullet as Node2D
		var origin := xf * node.to_global(SPRITE_OFFSET)
		var basis := xf.basis_xform(Vector2.RIGHT.rotated(node.global_rotation))
		var t := Transform2D(basis, Vector2(-basis.y, basis.x), origin)
		_multimesh.set_instance_transform_2d(i, t)
		_multimesh.set_instance_color(i, node.modulate)
	_multimesh.visible_instance_count = n


func release(bullet: Node) -> void:
	if not is_instance_valid(bullet):
		return
	_live_count = maxi(0, _live_count - 1)
	var parent := bullet.get_parent()
	if parent:
		parent.remove_child(bullet)
	if bullet.has_method("set_process"):
		bullet.set_process(false)
	if bullet is CharacterBody2D:
		(bullet as CharacterBody2D).velocity = Vector2.ZERO
	var key := String(bullet.get_meta(&"pool_scene_key", ""))
	if key.is_empty() and bullet.scene_file_path:
		key = bullet.scene_file_path
	if not _inactive_by_scene.has(key):
		_inactive_by_scene[key] = []
	(_inactive_by_scene[key] as Array).append(bullet)
	_Probe.bump(&"projectile.release")
	_Probe.note_peak(&"projectile.idle", float(idle_count()))


func _exit_tree() -> void:
	for bullet in _live:
		if is_instance_valid(bullet) and bullet.get_parent() == null:
			bullet.free()
	_live.clear()
	for key in _inactive_by_scene.keys():
		for bullet in _inactive_by_scene[key]:
			if is_instance_valid(bullet):
				bullet.free()
	_inactive_by_scene.clear()
	_live_count = 0


static func from_node(node: Node):
	if node == null:
		return null
	var cached = node.get_meta(&"projectile_pool", null)
	if cached != null and is_instance_valid(cached):
		return cached
	if not node.is_inside_tree():
		return null
	var walk: Node = node
	while walk:
		if walk.is_in_group(GROUND_GROUP) and walk.get("projectile_pool") != null:
			return walk.get("projectile_pool")
		walk = walk.get_parent()
	var ground := node.get_tree().get_first_node_in_group(GROUND_GROUP)
	if ground != null and ground.get("projectile_pool") != null:
		return ground.get("projectile_pool")
	return null
