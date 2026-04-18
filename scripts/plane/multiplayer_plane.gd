class_name multiplayer_plane 
extends "res://scripts/plane/plane.gd"


@onready var player_input_multiplayer_synchronizer:MultiplayerSynchronizer=$PlayerInputMultiplayerSynchronizer



# var camera:Camera2D

var owner_peer_id: int = -1
# var input_multiplayer_authority:int


func _ready() -> void:
	player_input_multiplayer_synchronizer.set_multiplayer_authority(input_multiplayer_authority)

	_apply_team_color(team_id)

	if input_multiplayer_authority==multiplayer.get_unique_id(): # 在本机上
		camera=Camera2D.new()
		add_child(camera)
		await get_tree().process_frame
		if Session.hud != null and Session.hud.has_node("LevelUp"):
			Session.hud.level_up_node.level_up_choice.connect(on_level_up_choice)
		elif Global.hud != null:
			# Legacy 单机 / 旧多人通道
			Global.hud.level_up_node.level_up_choice.connect(on_level_up_choice)

	weapon.setup(team_id) # 初始化武器的team_id


func _apply_team_color(tid: int) -> void:
	var sprite_node: AnimatedSprite2D = $RotationNode/AnimatedSprite2D
	if sprite_node.material is ShaderMaterial:
		var mat: ShaderMaterial = sprite_node.material
		mat.set_shader_parameter("team_color", NetConstants.team_color(tid))



func _process(delta: float) -> void:
	

	if input_multiplayer_authority==multiplayer.get_unique_id(): #本机处理
		show_info()
		if Global.hud is PlaneHud:
			Global.hud.show_fuel(fuel_amount_max, fuel_amount, delta)
			Global.hud.show_hp(hp_max,hp,delta)
			Global.hud.set_speed(speed())
			Global.hud.set_fuel_value(fuel_amount)
			Global.hud.set_exp_value(exp_value)

			Global.hud.set_level(level)
			
			Global.hud.set_hp_level(hp_level)		
			Global.hud.set_power_level(power_level)		
			Global.hud.set_engine_level(engine_level)
	
	if is_multiplayer_authority(): # 服务器处理
		toward_direction=player_input_multiplayer_synchronizer.toward_direction
		is_player_firing=player_input_multiplayer_synchronizer.is_player_firing
		is_thrusting=player_input_multiplayer_synchronizer.is_thrusting
		if not is_game_over and is_game_started:
			toward_mouse(delta)
			weapon_fire()
			move(delta) 
			damp(delta)
			
func _on_area_2d_body_entered(body: Node2D) -> void:
	if multiplayer.get_unique_id()==1:
		super._on_area_2d_body_entered(body)


func get_level_upgrade_choice():
	on_level_up.rpc_id(input_multiplayer_authority) # 在client上获取升级方向

# server 远程调用在 client上的
@rpc("authority","call_local","reliable")
func on_level_up():
	Global.hud.set_level(level)
	Global.hud.level_to_upgrade+=1
	Global.hud.on_level_up(self)

# 在client上执行
func on_level_up_choice(choice:String):
	server_process_level_update.rpc_id(1,choice) #在主机上调用

# server上运行
@rpc("any_peer","call_local","reliable")
func server_process_level_update(choice):
	match choice:
		"hp":
			hp_level+=1
		"power":
			power_level+=1
		"engine":
			engine_level+=1
				
				
			if engine_level==2:
				sprite.animation="jet2"
			elif engine_level==3:
				sprite.animation="jet3"
			elif engine_level==4:
				sprite.animation="jet4"

@rpc("authority","call_local")
func start_flash_rpc():
	start_flash()
	if Session.input_method == Session.InputMethod.GAMEPAD:
		Input.start_joy_vibration(Session.joy_id, 0.8, 0.8, 0.5)

# @rpc("authority","call_local")
# func multiplayer_game_over(is_win:bool):
# 	Global.is_last_game_win=is_win
# 	Global.win_or_lose(is_win)

var has_multiplayer_game_over_called:bool=false
@rpc("authority","call_local")
func multiplayer_game_over(win_team_id:int):
	# Global.is_last_game_win=is_win
	# Global.win_or_lose(is_win)
	if !has_multiplayer_game_over_called:
		has_multiplayer_game_over_called=true
		Global.is_last_game_win=(team_id==win_team_id)
		Global.win_or_lose(team_id==win_team_id)


var num_of_team_player:Dictionary={}

func hit(value):
	hp=max(0,hp-value)
	start_flash_rpc.rpc_id(input_multiplayer_authority)
	# print("I am hit! I am %d and my input_multiplayer_authority=%d"%[multiplayer.get_unique_id(),input_multiplayer_authority])

	if hp<=0:
		multiplayer_game_over.rpc_id(get_other_peer_id(),true)
		multiplayer_game_over.rpc_id(input_multiplayer_authority,false)
		# print("someone lose")


func get_other_peer_id() -> int:
	var all_peers := multiplayer.get_peers()  # 获取所有客户端ID
	# 若本机是服务器，也包含服务器ID
	for id in all_peers:
		if id != input_multiplayer_authority:
			return id
	return 1  # 或返回默认值（例如服务器ID=1）

# func set_hp(value):
# 	hp=value
# 	if input_multiplayer_authority==multiplayer.get_unique_id() and Global.hud:
# 		Global.hud.show_hp(hp_max,hp)


var on_safe_area:bool=true

func danger_area_hit(value):
	while !on_safe_area:
		hit(value)
		await get_tree().create_timer(0.3).timeout

