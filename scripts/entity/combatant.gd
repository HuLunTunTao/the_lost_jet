class_name Combatant
extends RefCounted

## 可被瞄准/开火/受击的单位视图。舰是 CharacterBody2D，建筑是 StaticBody2D，
## 不能共用一个节点基类；AI 只拿这个句柄，不要再对节点 `is Ship` 分叉。

const GROUP := &"combatant"

var node: CollisionObject2D


static func live(from) -> Combatant:
	var body := _body_of(from)
	if body == null:
		return null
	if body.has_method("is_combat_dead") and body.is_combat_dead():
		return null
	var wrapped := Combatant.new()
	wrapped.node = body
	return wrapped


static func _body_of(from) -> CollisionObject2D:
	if from is Combatant:
		from = (from as Combatant).node
	if not is_instance_valid(from) or not (from is CollisionObject2D):
		return null
	if not from.is_in_group(GROUP):
		return null
	return from as CollisionObject2D


var global_position: Vector2:
	get:
		if not is_instance_valid(node):
			return Vector2.ZERO
		return node.global_position


var team_id: int:
	get:
		if not is_instance_valid(node):
			return 0
		var raw: Variant = node.get("team_id")
		if raw == null:
			return 0
		return raw as int


func is_same_node(other: Object) -> bool:
	return is_instance_valid(node) and node == other


func combat_velocity() -> Vector2:
	if not is_instance_valid(node):
		return Vector2.ZERO
	if node.has_method("combat_velocity"):
		return node.combat_velocity()
	return Vector2.ZERO
