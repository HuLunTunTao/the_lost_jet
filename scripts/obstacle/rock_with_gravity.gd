extends CharacterBody2D

var max_life_value:int=100
var life_value:int=100

@onready var life_progress_bar:TextureProgressBar=$LifeProgressBarParent/LifeProgressBar
@onready var sprite:Sprite2D=$Sprite2D


@onready var exp_orb_scene:PackedScene=preload("uid://caycrfmlouyk")



func _ready():
	life_progress_bar.visible=false
	life_progress_bar.max_value=max_life_value
	life_progress_bar.value=life_value

func _process(_delta):


	if multiplayer.get_unique_id()!=1: # 非主机时 不处理物理
			process_mode=PROCESS_MODE_DISABLED
	else:
		move_and_slide()


func hit(damage:int):
	if multiplayer.get_unique_id()==1:
		# print("rock %s was hit"%name)
		life_progress_bar.visible=true
		life_value-=damage
		life_progress_bar.value=life_value
		if life_value<=0:
			var num:int = randi_range(1, 2)
			for i in range(num):
				var exp_orb_node=exp_orb_scene.instantiate()
				exp_orb_node.global_position=global_position
				var parent_node: Node = _find_world_parent()
				parent_node.add_child(exp_orb_node,true)

			queue_free()


func _find_world_parent() -> Node:
	var n: Node = self
	while n != null:
		if n.has_method("get_black_holes"):
			return n
		n = n.get_parent()
	return get_tree().current_scene

# 实现石头碰撞时旋转，但实际效果不好
# 为了避免碰撞过于激烈，只旋转sprite
# 但是仍然是石头会疯狂抖动
# 考虑到这个效果呈现不佳 且疑似有较大开销 建议不使用
# 若要使用 在_process替换move_and_slide() 并传入_delta

# 石头当前角度
var target_rotation = 0.0
var rotating = false
var rotation_progress = 0.0  # 0 到 1 之间
var rotation_duration = 0.5  # 旋转总时长

func sprite_roating(delta:float):
	if rotating:
		rotation_progress += delta / rotation_duration
		rotation_progress = clamp(rotation_progress, 0, 1)

		var t = rotation_progress
		t = 1.0 - pow(1.0 - t, 2)  # 可用 easing 曲线，比如 EaseOutQuad

		sprite.rotation = lerp_angle(rotation, target_rotation, t)

		if rotation_progress >= 1.0 or abs(angle_difference(sprite.rotation, target_rotation)) < 0.01:
			sprite.rotation = target_rotation
			rotating = false
			rotation_progress = 0.0

	var collision=move_and_collide(velocity*delta)
	if collision:
		var collider=collision.get_collider()
			# 根据碰撞方向决定目标旋转方向（可改为更复杂逻辑）
		var angle_to_roll
		if collider is CharacterBody2D:
			angle_to_roll=collider.velocity.length()*0.5
		else:
			angle_to_roll=30
		
		if angle_to_roll>=30:
			print(angle_to_roll)


			var angle_offset = deg_to_rad(angle_to_roll)  # 每次滚动90度
			if randf() < 0.5:
				angle_offset *= -1  # 有时逆时针

			target_rotation = rotation + angle_offset
			rotation_progress = 0.0
			rotating = true
