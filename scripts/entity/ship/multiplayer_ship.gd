class_name MultiplayerShip
extends Ship

## 联机舰：本机 Pilot 写命令 → 同步器复制到服务器 → 服务器做物理/开火。
## 非权威端不跑完整物理，只接收位置 / 血 / 油 / 弹药。

@onready var player_input_multiplayer_synchronizer: MultiplayerSynchronizer = $PlayerInputMultiplayerSynchronizer

var owner_peer_id: int = -1
var input_multiplayer_authority: int = 1
var has_multiplayer_game_over_called: bool = false


func _ready() -> void:
	if player_input_multiplayer_synchronizer:
		player_input_multiplayer_synchronizer.set_multiplayer_authority(input_multiplayer_authority)
	super._ready()
	if _is_local_input():
		_ensure_local_camera()


func _setup_pilot() -> void:
	if _is_local_input():
		_pilot = LocalPlayerPilot.new()
	else:
		_pilot = Pilot.new()
	_pilot.name = "Pilot"
	add_child(_pilot)


func _process(delta: float) -> void:
	if is_dead:
		return
	var input_sync := player_input_multiplayer_synchronizer
	if input_sync and input_sync.has_method("write_command") and input_sync.is_multiplayer_authority():
		var local_cmd := _pilot.poll_command(self) if _pilot else ShipCommand.new()
		input_sync.write_command(local_cmd)
	if not is_multiplayer_authority():
		return
	var cmd := ShipCommand.new()
	if input_sync and input_sync.has_method("to_command"):
		cmd = input_sync.to_command()
	toward_direction = cmd.aim_direction
	is_thrusting = cmd.thrusting
	thrust_strength = cmd.thrust_strength
	_toward_aim(delta)
	_try_fire(cmd)
	_move(delta)
	_damp(delta)


func _is_local_input() -> bool:
	return input_multiplayer_authority == multiplayer.get_unique_id()


func _ensure_local_camera() -> void:
	if get_node_or_null("Camera2D") != null:
		return
	var camera := Camera2D.new()
	camera.name = "Camera2D"
	add_child(camera)
	camera.make_current()


func hit(value, damage_type: CombatDamage.Type = CombatDamage.Type.UNTYPED) -> void:
	if is_dead or invincible:
		return
	hp = max(0, hp - CombatDamage.mitigated(float(value), damage_type, loadout))
	start_flash_rpc.rpc()
	if hp <= 0:
		is_dead = true
		_notify_combat_state_changed()
		set_process(false)
		multiplayer_game_over.rpc_id(get_other_peer_id(), true)
		multiplayer_game_over.rpc_id(input_multiplayer_authority, false)


@rpc("authority", "call_local")
func start_flash_rpc() -> void:
	_flash()
	if _is_local_input():
		Input.start_joy_vibration(Global.joy_id, 0.8, 0.8, 0.5)


@rpc("authority", "call_local")
func multiplayer_game_over(is_win: bool) -> void:
	if has_multiplayer_game_over_called:
		return
	has_multiplayer_game_over_called = true
	Global.is_last_game_win = is_win
	Global.win_or_lose(is_win)


func get_other_peer_id() -> int:
	var all_peers := multiplayer.get_peers()
	for id in all_peers:
		if id != input_multiplayer_authority:
			return id
	return 1
