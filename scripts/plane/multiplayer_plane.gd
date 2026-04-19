class_name multiplayer_plane
extends "res://scripts/plane/plane.gd"


const EXPLOSION_SCENE: PackedScene = preload("res://scene/Explosion/Explosion.tscn")

@onready var player_input_multiplayer_synchronizer:MultiplayerSynchronizer=$PlayerInputMultiplayerSynchronizer



# var camera:Camera2D

var owner_peer_id: int = -1
# var input_multiplayer_authority:int


func _ready() -> void:
	# 多人 plane 场景里 explosion 属性被置空；这里兜底注入
	if explosion == null:
		explosion = EXPLOSION_SCENE

	player_input_multiplayer_synchronizer.set_multiplayer_authority(input_multiplayer_authority)

	_apply_team_color(team_id)

	if input_multiplayer_authority==multiplayer.get_unique_id(): # 在本机上
		camera=Camera2D.new()
		add_child(camera)
		await get_tree().process_frame
		if Session.hud != null and Session.hud.has_node("LevelUp"):
			Session.hud.level_up_node.level_up_choice.connect(on_level_up_choice)

	weapon.setup(team_id) # 初始化武器的team_id


func _apply_team_color(tid: int) -> void:
	var sprite_node: AnimatedSprite2D = $RotationNode/AnimatedSprite2D
	if sprite_node.material is ShaderMaterial:
		var mat: ShaderMaterial = sprite_node.material
		mat.set_shader_parameter("team_color", NetConstants.team_color(tid))



func _process(delta: float) -> void:


	if input_multiplayer_authority==multiplayer.get_unique_id(): #本机处理
		show_info()
		if Session.hud is PlaneHud:
			Session.hud.show_fuel(fuel_amount_max, fuel_amount, delta)
			Session.hud.show_hp(hp_max,hp,delta)
			Session.hud.set_speed(speed())
			Session.hud.set_fuel_value(fuel_amount)
			Session.hud.set_exp_value(exp_value)

			Session.hud.set_level(level)

			Session.hud.set_hp_level(hp_level)
			Session.hud.set_power_level(power_level)
			Session.hud.set_engine_level(engine_level)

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
	if multiplayer.is_server():
		super._on_area_2d_body_entered(body)


func get_level_upgrade_choice():
	on_level_up.rpc_id(input_multiplayer_authority) # 在client上获取升级方向

# server 远程调用在 client上的
@rpc("authority","call_local","reliable")
func on_level_up():
	if Session.hud == null: return
	Session.hud.set_level(level)
	Session.hud.level_to_upgrade+=1
	Session.hud.on_level_up(self)

# 在client上执行
func on_level_up_choice(choice:String):
	server_process_level_update.rpc_id(NetConstants.SERVER_PEER, choice)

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


var _death_reported: bool = false


func hit(value):
	if is_game_over:
		return
	hp=max(0,hp-value)
	start_flash_rpc.rpc_id(input_multiplayer_authority)

	if hp<=0 and multiplayer.is_server() and not _death_reported:
		_death_reported = true
		GameLog.info("world", "plane peer=%d hp<=0 (team %d); exploding & reporting" % [input_multiplayer_authority, team_id])
		# 所有端都执行 game_over（爆炸 / 藏精灵 / 置 is_game_over）
		rpc_explode.rpc()
		# 上报死亡，交给 LobbyServer 判胜负
		if has_node("/root/LobbyServer"):
			LobbyServer.on_player_died(input_multiplayer_authority)
		else:
			GameLog.warn("world", "LobbyServer autoload missing; cannot trigger game over")


# 由服务器广播；每个 peer 本地执行一次 game_over（爆炸特效不走网络，保证每端都看到一次）
@rpc("authority", "call_local", "reliable")
func rpc_explode():
	game_over()


var on_safe_area:bool=true

func danger_area_hit(value):
	while !on_safe_area and not is_game_over:
		hit(value)
		await get_tree().create_timer(0.3).timeout

