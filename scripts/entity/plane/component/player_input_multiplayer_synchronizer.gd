extends MultiplayerSynchronizer

## 将本机 Pilot 的 ShipCommand 复制到可同步字段；旧飞机路径仍从 PlayerInputService 读取回退输入。
## 输入权威在拥有该舰的 peer 上；服务器只读这些字段，不在非权威端跑物理。

# === 网络同步变量（ShipCommand 的扁平形态）===
@export var toward_direction: Vector2 = Vector2.RIGHT
@export var is_thrusting: bool = false
@export var thrust_strength: float = 1.0
## 由服务器根据实际速度决定制动或倒车。
@export var brake_strength: float = 0.0
@export var fire_slot_0: bool = false
@export var fire_slot_1: bool = false
@export var fire_slot_2: bool = false
@export var fire_slot_3: bool = false
@export var fire_held_0: bool = false
@export var fire_held_1: bool = false
@export var fire_held_2: bool = false
@export var fire_held_3: bool = false
## 旧 MultiplayerPlane 仍读这个字段；与 slot 0 同值。
@export var is_player_firing: bool = false

# === 参数设置 ===
const TURN_SMOOTH: float = 0.25
const AXIS_X_INVERT: float = 1.0
const AXIS_Y_INVERT: float = 1.0
const FIRE_LATCH_SEC: float = 0.12

# 内部状态
var _fire_latch_until: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _wrote_command: bool = false


func write_command(cmd: ShipCommand) -> void:
	_wrote_command = true
	toward_direction = cmd.aim_direction
	is_thrusting = cmd.thrusting
	thrust_strength = cmd.thrust_strength
	brake_strength = cmd.brake_strength
	var now := Time.get_ticks_msec() * 0.001
	var pressed: Array[bool] = [
		cmd.fire_slots[0] if cmd.fire_slots.size() > 0 else false,
		cmd.fire_slots[1] if cmd.fire_slots.size() > 1 else false,
		cmd.fire_slots[2] if cmd.fire_slots.size() > 2 else false,
		cmd.fire_slots[3] if cmd.fire_slots.size() > 3 else false,
	]
	var held: Array[bool] = [
		cmd.fire_held[0] if cmd.fire_held.size() > 0 else false,
		cmd.fire_held[1] if cmd.fire_held.size() > 1 else false,
		cmd.fire_held[2] if cmd.fire_held.size() > 2 else false,
		cmd.fire_held[3] if cmd.fire_held.size() > 3 else false,
	]
	for i in 4:
		if pressed[i]:
			_fire_latch_until[i] = now + FIRE_LATCH_SEC
		var on := now < _fire_latch_until[i]
		_set_fire_slot(i, on)
		_set_fire_held(i, held[i])
	is_player_firing = fire_slot_0


func to_command() -> ShipCommand:
	var cmd := ShipCommand.new()
	cmd.aim_direction = toward_direction
	cmd.thrusting = is_thrusting
	cmd.thrust_strength = thrust_strength
	cmd.brake_strength = brake_strength
	cmd.fire_slots[0] = fire_slot_0
	cmd.fire_slots[1] = fire_slot_1
	cmd.fire_slots[2] = fire_slot_2
	cmd.fire_slots[3] = fire_slot_3
	cmd.fire_held[0] = fire_held_0
	cmd.fire_held[1] = fire_held_1
	cmd.fire_held[2] = fire_held_2
	cmd.fire_held[3] = fire_held_3
	return cmd


func _set_fire_slot(index: int, on: bool) -> void:
	match index:
		0:
			fire_slot_0 = on
		1:
			fire_slot_1 = on
		2:
			fire_slot_2 = on
		3:
			fire_slot_3 = on


func _set_fire_held(index: int, on: bool) -> void:
	match index:
		0:
			fire_held_0 = on
		1:
			fire_held_1 = on
		2:
			fire_held_2 = on
		3:
			fire_held_3 = on


func _stick_vector() -> Vector2:
	var raw := PlayerInputService.aim_stick_vector()
	var stick: Vector2 = Vector2(raw.x * AXIS_X_INVERT, raw.y * AXIS_Y_INVERT)
	if stick.length() < 0.22:
		return Vector2.ZERO
	return stick


func _merge_gamepad() -> void:
	var stick := _stick_vector()
	if stick != Vector2.ZERO:
		var target: Vector2 = stick.normalized()
		toward_direction = toward_direction.lerp(target, TURN_SMOOTH)
		is_thrusting = true


func _process(_delta: float) -> void:
	# 非本机 authority 的对象不处理输入
	if not is_multiplayer_authority():
		return

	# MultiplayerShip 每帧 write_command；旧 MultiplayerPlane 走下面的手柄-only 回退
	if _wrote_command:
		_wrote_command = false
		return

	_merge_gamepad()
	is_thrusting = PlayerInputService.is_throttle_active()
	is_player_firing = PlayerInputService.fire_slot_zero_held()
	fire_slot_0 = is_player_firing
