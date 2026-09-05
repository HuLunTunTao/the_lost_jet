extends MultiplayerSynchronizer

## 把本机 Pilot 的 ShipCommand 复制到可同步字段；手柄在此合并进同一份命令。
## 输入权威在拥有该舰的 peer 上；服务器只读这些字段，不在非权威端跑物理。

# === 手柄缓存 ===
var stick_cache: Dictionary[int, Vector2] = {}
var trigger_cache: Dictionary[int, Dictionary] = {}  # { id: { "lt": float, "rt": float } }

# === 网络同步变量（ShipCommand 的扁平形态）===
@export var toward_direction: Vector2 = Vector2.RIGHT
@export var is_thrusting: bool = false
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
const DEADZONE: float = 0.20
const TURN_SMOOTH: float = 0.25
const FIRE_THRESHOLD: float = 0.5
const RELEASE_THRESHOLD: float = 0.15  # 小于此认为松开
const AXIS_X_INVERT: float = 1.0
const AXIS_Y_INVERT: float = 1.0
const FIRE_LATCH_SEC: float = 0.12

# 内部状态
var prev_rt_val: float = 0.0
var _fire_latch_until: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _wrote_command: bool = false


func _ready() -> void:
	_initialize_device(Global.joy_id)


func _initialize_device(did: int) -> void:
	if not stick_cache.has(did):
		stick_cache[did] = Vector2.ZERO
	if not trigger_cache.has(did):
		trigger_cache[did] = {"lt": 0.0, "rt": 0.0}


func _input(event: InputEvent) -> void:
	# 仅响应当前玩家的手柄输入
	if not (event is InputEventJoypadMotion):
		return
	if event.device != Global.joy_id:
		return

	var did: int = event.device
	_initialize_device(did)

	match event.axis:
		JOY_AXIS_LEFT_X:
			var prev: Vector2 = stick_cache[did]
			stick_cache[did] = Vector2(event.axis_value, prev.y)
		JOY_AXIS_LEFT_Y:
			var prev: Vector2 = stick_cache[did]
			stick_cache[did] = Vector2(prev.x, event.axis_value)

		# XInput 共轴模式：LT = -1，RT = +1
		JOY_AXIS_TRIGGER_LEFT:
			trigger_cache[did]["lt"] = clampf(-event.axis_value, 0.0, 1.0)
			trigger_cache[did]["rt"] = clampf(event.axis_value, 0.0, 1.0)

		# 分轴模式：某些驱动下 RT = 5
		JOY_AXIS_TRIGGER_RIGHT:
			trigger_cache[did]["rt"] = clampf(event.axis_value, 0.0, 1.0)


func write_command(cmd: ShipCommand) -> void:
	_wrote_command = true
	toward_direction = cmd.aim_direction
	is_thrusting = cmd.thrusting
	_merge_gamepad()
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
	# 扳机按住视为持续开火（slot 0）；键盘 just_pressed 锁存一小段以免 50ms 同步丢帧
	if _trigger_firing():
		pressed[0] = true
		held[0] = true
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


func _trigger_firing() -> bool:
	var did: int = Global.joy_id
	_initialize_device(did)
	_decay_stuck_trigger(did)
	return trigger_cache[did]["rt"] > FIRE_THRESHOLD


func _stick_vector() -> Vector2:
	var did: int = Global.joy_id
	_initialize_device(did)
	var raw: Vector2 = stick_cache.get(did, Vector2.ZERO)
	var stick: Vector2 = Vector2(raw.x * AXIS_X_INVERT, raw.y * AXIS_Y_INVERT)
	if stick.length() < DEADZONE:
		stick_cache[did] = Vector2.ZERO
		return Vector2.ZERO
	return stick


func _merge_gamepad() -> void:
	var stick := _stick_vector()
	if stick != Vector2.ZERO:
		var target: Vector2 = stick.normalized()
		toward_direction = toward_direction.lerp(target, TURN_SMOOTH)
		is_thrusting = true


func _decay_stuck_trigger(did: int) -> void:
	var rt_val: float = trigger_cache[did]["rt"]
	if rt_val > RELEASE_THRESHOLD and Input.get_joy_axis(did, JOY_AXIS_TRIGGER_RIGHT) == 0.0:
		rt_val = lerpf(rt_val, 0.0, 0.15)
		trigger_cache[did]["rt"] = rt_val
	prev_rt_val = rt_val


func _process(_delta: float) -> void:
	# 非本机 authority 的对象不处理输入
	if not is_multiplayer_authority():
		return

	# MultiplayerShip 每帧 write_command；旧 MultiplayerPlane 走下面的手柄-only 回退
	if _wrote_command:
		_wrote_command = false
		return

	var did: int = Global.joy_id
	_initialize_device(did)
	_merge_gamepad()
	if _stick_vector() == Vector2.ZERO:
		is_thrusting = false
	is_player_firing = _trigger_firing()
	fire_slot_0 = is_player_firing
	prev_rt_val = trigger_cache[did]["rt"]
