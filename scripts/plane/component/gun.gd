extends Node2D

@export var bullet_scene:PackedScene
# @export var bullet_owner:Node2D
var team_id:int #队伍id，决定了射出的子弹的队伍id

var can_fire:bool=true
var weapon_cd:float=0.5 #冷却时间

func setup(new_team_id:int):
	team_id=new_team_id


# 找到承载本局游戏的 world 节点（multiplayer_ground 实例）
# Phase 3 之后 world 挂在 /root/NetRoot/Rooms/Room_<id>/World，不再是 current_scene
func _find_world() -> Node:
	var n: Node = self
	while n != null:
		if n.has_method("get_black_holes"):
			return n
		n = n.get_parent()
	var cs = get_tree().current_scene
	if cs != null and cs.has_method("get_black_holes"):
		return cs
	return cs  # 最后兜底


func weapon_fire(direction:Vector2):
	if bullet_scene and can_fire:
		var bullet=bullet_scene.instantiate() as Node2D
		bullet.setup(global_position,direction,team_id)
		var parent_node: Node = _find_world()
		if parent_node == null:
			parent_node = get_tree().current_scene
		parent_node.add_child(bullet, true)

		can_fire=false
		await get_tree().create_timer(weapon_cd).timeout
		can_fire=true
