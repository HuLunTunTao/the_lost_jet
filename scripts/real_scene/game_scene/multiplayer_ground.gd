extends Node2D

@onready var multiplayer_spawner:MultiplayerSpawner=$MultiplayerSpawner


# 地图范围
var min_x=50
var max_x=300
var min_y=50
var max_y=300

@onready var danger_area: ColorRect = $DangerArea
@onready var target_safe_area: ColorRect = $TargetSafeArea

@onready var safe_area: Area2D = $SafeArea
@onready var safe_area_collision_shape=$SafeArea/CollisionShape2D


var player_scene:PackedScene=preload("res://scene/plane/multiplayer_plane.tscn")

# var rock_scene:PackedScene=preload("res://scene/obstacle/rock.tscn")
# var fuel_scene:PackedScene=preload("res://scene/obstacle/fuel.tscn")

var rock_scene:PackedScene=preload("res://scene/obstacle/rock_with_gravity.tscn")
var fuel_scene:PackedScene=preload("res://scene/item/fuel.tscn")

func _ready():
	

	multiplayer_spawner.spawn_function=func(data):
		var player=player_scene.instantiate()
		player.is_game_started=true
		player.name=str(data.peer_id)
		player.input_multiplayer_authority=data.peer_id
		player.owner_peer_id=data.peer_id
		return player

	peer_ready.rpc_id(1)

	# 初始化HUD

	var plane_hud_scene=preload("res://scene/ui_component/plane_hud.tscn")
	Global.hud=plane_hud_scene.instantiate()
	get_tree().current_scene.add_child(Global.hud)
	

	# if multiplayer.get_unique_id()==1:
	# 	generate(30,rock_scene)
	# 	generate(10,fuel_scene)

func _process(delta):
	if Input.is_action_just_pressed("p"):
		adjust_target_safe_area.rpc(Vector2(10,10),Vector2(500,500),5)
		await get_tree().create_timer(5).timeout
		adjust_safe_area_rect.rpc(Vector2(10,10),Vector2(500,500),5)
		await get_tree().create_timer(5).timeout
		print("finished")
	

@rpc("any_peer","call_local","reliable") #call_local表示可在本地或远程调用
func peer_ready():
	var sender_id=multiplayer.get_remote_sender_id()
	multiplayer_spawner.spawn({"peer_id":sender_id})



func generate(num: int, what: PackedScene)->void:
	for i in range(num):
		var node=what.instantiate()
		var random_x=randf_range(min_x,max_x)
		var random_y=randf_range(min_y,max_y)
		node.position=Vector2(random_x,random_y)
		add_child(node,true)

func get_black_holes():
	return $BlackHoles.get_children()


# var target_safe_area_pos:Vector2:
# 	get:
# 		return target_safe_area.material.get("shader_parameter/rect_global_pos")
# 	set(value):
# 		target_safe_area.material.set("shader_parameter/rect_global_pos",value)

# var target_safe_area_size:Vector2:
# 	get:
# 		return target_safe_area.material.get("shader_parameter/rect_global_size")
# 	set(value):
# 		target_safe_area.material.set("shader_parameter/rect_global_size",value)


@rpc("authority","call_local")
func adjust_target_safe_area(new_pos:Vector2,new_size:Vector2,total_time:float):
	# if !is_multiplayer_authority():return

	var tween=get_tree().create_tween()
	# tween.parallel().tween_property(self,"target_safe_area_pos",new_pos,total_time)
	# tween.parallel().tween_property(self,"target_safe_area_size",new_size,total_time)
	tween.parallel().tween_property(target_safe_area.material,"shader_parameter/rect_global_pos",new_pos,total_time)
	tween.parallel().tween_property(target_safe_area.material,"shader_parameter/rect_global_size",new_size,total_time)
	# return tween.finished



# func adjust_safe_area_rect(new_pos: Vector2, new_size: Vector2, total_time: float):
# 	if !is_multiplayer_authority():return

# 	var tween = get_tree().create_tween()
# 	var shape := safe_area_collision_shape.shape as RectangleShape2D
# 	if shape:
# 		var current_size = shape.extents * 2.0
# 		var current_pos = safe_area_collision_shape.position - current_size * 0.5

# 		tween.parallel().tween_method(
# 			func(p):
# 				safe_area_collision_shape.position = p + current_size * 0.5,
# 			current_pos, new_pos, total_time
# 		)

# 		tween.parallel().tween_method(
# 			func(s):
# 				shape.extents = s * 0.5
# 				safe_area_collision_shape.position = new_pos + s * 0.5,
# 			current_size, new_size, total_time
# 		)

# 		tween.parallel().tween_property(danger_area.material, "shader_parameter/rect_global_pos", new_pos, total_time)
# 		tween.parallel().tween_property(danger_area.material, "shader_parameter/rect_global_size", new_size, total_time)

# 	await tween.finished

@rpc("authority","call_local")
func adjust_safe_area_rect(new_pos: Vector2, new_size: Vector2, total_time: float):
	# if !is_multiplayer_authority(): return
	
	var tween = get_tree().create_tween()
	tween.parallel().tween_property(self, "safe_area_pos", new_pos, total_time)
	tween.parallel().tween_property(self, "safe_area_size", new_size, total_time)
	# await tween.finished



var safe_area_pos: Vector2:
	set(pos):
		if safe_area_collision_shape.shape is RectangleShape2D:
			var shape := safe_area_collision_shape.shape as RectangleShape2D
			var size = shape.extents * 2.0
			safe_area_collision_shape.position = pos + size * 0.5

		if danger_area and danger_area.material:
			danger_area.material.set("shader_parameter/rect_global_pos", pos)
	get:
		if safe_area_collision_shape.shape is RectangleShape2D:
			var shape := safe_area_collision_shape.shape as RectangleShape2D
			var size = shape.extents * 2.0
			return safe_area_collision_shape.position - size * 0.5
		return Vector2.ZERO

var safe_area_size: Vector2:
	set(size):
		if safe_area_collision_shape.shape is RectangleShape2D:
			var shape := safe_area_collision_shape.shape as RectangleShape2D
			shape.extents = size * 0.5
			safe_area_collision_shape.position = safe_area_pos + size * 0.5

		if danger_area and danger_area.material:
			danger_area.material.set("shader_parameter/rect_global_size", size)
	get:
		if safe_area_collision_shape.shape is RectangleShape2D:
			var shape := safe_area_collision_shape.shape as RectangleShape2D
			return shape.extents * 2.0
		return Vector2.ZERO



func _on_safe_area_body_exited(body: Node2D) -> void:
	if !is_multiplayer_authority():return
	if body is multiplayer_plane:
		body.on_safe_area=false
		body.danger_area_hit(5)

func _on_safe_area_body_entered(body: Node2D) -> void:
	if !is_multiplayer_authority():return
	if body is multiplayer_plane:
		body.on_safe_area=true
