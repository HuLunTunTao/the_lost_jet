class_name ProjectilePool
extends Node

## Ground 上的弹体池。无 Ground 的验收场景仍 instantiate / queue_free。
## 不设同时存活上限：池空则 instantiate，用完再收回。

const GROUND_GROUP := &"ground"

var _inactive: Array = []
var _live_count: int = 0


func acquire(scene: PackedScene) -> Node:
	if scene == null:
		return null
	var bullet: Node = null
	while not _inactive.is_empty() and bullet == null:
		var candidate = _inactive.pop_back()
		if is_instance_valid(candidate):
			bullet = candidate
	if bullet == null:
		bullet = scene.instantiate()
	_live_count += 1
	if bullet.has_method("set_process"):
		bullet.set_process(true)
	return bullet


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
	_inactive.append(bullet)


func _exit_tree() -> void:
	for bullet in _inactive:
		if is_instance_valid(bullet):
			bullet.free()
	_inactive.clear()
	_live_count = 0


static func from_node(node: Node):
	if node == null or not node.is_inside_tree():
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
