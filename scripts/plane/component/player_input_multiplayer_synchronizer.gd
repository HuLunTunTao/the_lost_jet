extends MultiplayerSynchronizer
# --- 类型显式声明 ---
var stick_cache: Dictionary = {}        # { int: Vector2 }
var trigger_cache: Dictionary = {}      # { int: float }

var toward_direction: Vector2 = Vector2.RIGHT
var is_thrusting: bool = false
var is_player_firing: bool = false

const DEADZONE: float = 0.20
const TURN_SMOOTH: float = 0.25
const FIRE_THRESHOLD: float = 0.5


func _ready() -> void:
	# 初始化缓存，确保Global.joy_id已存在
	if not stick_cache.has(Global.joy_id):
		stick_cache[Global.joy_id] = Vector2.ZERO
	if not trigger_cache.has(Global.joy_id):
		trigger_cache[Global.joy_id] = 0.0


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		var did: int = event.device

		# 左摇杆 X/Y
		if event.axis == JOY_AXIS_LEFT_X:
			var prev: Vector2 = stick_cache.get(did, Vector2.ZERO)
			stick_cache[did] = Vector2(event.axis_value, prev.y)
		elif event.axis == JOY_AXIS_LEFT_Y:
			var prev: Vector2 = stick_cache.get(did, Vector2.ZERO)
			# 注意Godot坐标系：Y轴向下，这里取反保持“上正下负”
			stick_cache[did] = Vector2(prev.x, -event.axis_value)

		# 触发器（LT/RT）
		elif event.axis == JOY_AXIS_TRIGGER_LEFT:
			trigger_cache[did] = event.axis_value
		elif event.axis == JOY_AXIS_TRIGGER_RIGHT:
			var v: float = event.axis_value
			var old: float = trigger_cache.get(did, 0.0)
			if absf(v) > absf(old):
				trigger_cache[did] = v


func _process(_dt: float) -> void:
	var did: int = Global.joy_id
	var player_suffix: String = str(did)

	# 手柄方向
	var stick: Vector2 = stick_cache.get(did, Vector2.ZERO)
	if stick.length() < DEADZONE:
		stick = Vector2.ZERO

	if stick != Vector2.ZERO:
		var target: Vector2 = stick.normalized()
		toward_direction = toward_direction.lerp(target, TURN_SMOOTH)
		is_thrusting = true
	else:
		is_thrusting = false

	# 手柄开火
	var tval: float = trigger_cache.get(did, 0.0)
	var fire_from_trigger: bool = absf(tval) > FIRE_THRESHOLD

	# 保留键鼠逻辑，但仅在窗口聚焦时生效
	if get_window().has_focus():
		if stick == Vector2.ZERO:
			# 鼠标朝向
			var mouse_pos: Vector2 = get_parent().get_global_mouse_position()
			toward_direction = (mouse_pos - get_parent().position).normalized()

			# 键盘推进
			is_thrusting = Input.is_action_pressed("move_forward")

		# 键鼠开火
		var fire_from_mouse: bool = Input.is_action_pressed("fire")
		var fire_from_keymap: bool = Input.is_action_pressed("fire_" + player_suffix)
		is_player_firing = fire_from_trigger or fire_from_mouse or fire_from_keymap
	else:
		# 窗口失焦时，仅响应手柄输入
		is_player_firing = fire_from_trigger