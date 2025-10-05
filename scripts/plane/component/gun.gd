extends Node2D

@export var bullet_scene:PackedScene
# @export var bullet_owner:Node2D
var team_id:int #队伍id，决定了射出的子弹的队伍id

var can_fire:bool=true
var weapon_cd:float=0.5 #冷却时间

func setup(new_team_id:int):
	team_id=new_team_id

func weapon_fire(direction:Vector2):
	if bullet_scene and can_fire:
		# var bullet=bullet_scene.instantiate() as Node2D
		# bullet.start(direction)
		# bullet.global_position=global_position
		# bullet.bullet_owner=bullet_owner
		# get_tree().current_scene.add_child(bullet,true)

		var bullet=bullet_scene.instantiate() as Node2D
		bullet.setup(global_position,direction,team_id)
		get_tree().current_scene.add_child(bullet,true)

		can_fire=false
		await get_tree().create_timer(weapon_cd).timeout
		can_fire=true
