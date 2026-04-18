extends MultiplayerSynchronizer

# === 缓存结构 ===
var stick_cache: Dictionary[int, Vector2] = {}
var trigger_cache: Dictionary[int, Dictionary] = {}  # { id: { "lt": float, "rt": float } }

# === 网络同步变量 ===
@export var toward_direction: Vector2 = Vector2.RIGHT
@export var is_thrusting: bool = false
@export var is_player_firing: bool = false

# === 参数设置 ===
const DEADZONE: float = 0.20
const TURN_SMOOTH: float = 0.25
const FIRE_THRESHOLD: float = 0.5
const RELEASE_THRESHOLD: float = 0.15  # 小于此认为松开
const AXIS_X_INVERT: float = 1.0
const AXIS_Y_INVERT: float = 1.0

# 内部状态
var prev_rt_val: float = 0.0


func _ready() -> void:
	_initialize_device(Global.joy_id)


func _initialize_device(did: int) -> void:
	if not stick_cache.has(did):
		stick_cache[did] = Vector2.ZERO
	if not trigger_cache.has(did):
		trigger_cache[did] = {"lt": 0.0, "rt": 0.0}


func _input(event: InputEvent) -> void:
	# 键鼠模式由 _process 轮询，不走事件通道
	if Global.input_method != Global.InputMethod.GAMEPAD:
		return

	# 🚫 仅响应当前玩家的手柄输入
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


func _process(_delta: float) -> void:
	# 🚫 非本机 authority 的对象不处理输入
	if not is_multiplayer_authority():
		return

	match Global.input_method:
		Global.InputMethod.KEYBOARD_MOUSE:
			_process_keyboard_mouse()
		_:
			_process_gamepad()


func _process_gamepad() -> void:
	var did: int = Global.joy_id
	_initialize_device(did)

	# === 左摇杆方向 ===
	var raw: Vector2 = stick_cache.get(did, Vector2.ZERO)
	var stick: Vector2 = Vector2(raw.x * AXIS_X_INVERT, raw.y * AXIS_Y_INVERT)

	if stick.length() < DEADZONE:
		stick = Vector2.ZERO
		stick_cache[did] = Vector2.ZERO

	if stick != Vector2.ZERO:
		var target: Vector2 = stick.normalized()
		toward_direction = toward_direction.lerp(target, TURN_SMOOTH)
		is_thrusting = true
	else:
		is_thrusting = false

	# === 触发器处理 ===
	var lt_val: float = trigger_cache[did]["lt"]
	var rt_val: float = trigger_cache[did]["rt"]

	# ⏬ 修正：若RT卡住高值，自动衰减
	if rt_val > RELEASE_THRESHOLD and Input.get_joy_axis(did, JOY_AXIS_TRIGGER_RIGHT) == 0.0:
		rt_val = lerpf(rt_val, 0.0, 0.15)
		trigger_cache[did]["rt"] = rt_val

	# === 发射逻辑 ===
	is_player_firing = rt_val > FIRE_THRESHOLD

	prev_rt_val = rt_val


func _process_keyboard_mouse() -> void:
	# 窗口失焦时停止推进与开火，避免后台乱操作
	if not get_window().has_focus():
		is_thrusting = false
		is_player_firing = false
		return

	var plane := get_parent() as Node2D
	if plane != null:
		var dir: Vector2 = plane.get_global_mouse_position() - plane.global_position
		if dir.length() > 0.0:
			toward_direction = dir.normalized()

	is_thrusting = Input.is_action_pressed("move_forward")
	is_player_firing = Input.is_action_pressed("fire")
