extends MultiplayerSynchronizer

var stick_cache: Dictionary[int, Vector2] = {}
var trigger_cache: Dictionary[int, Dictionary] = {}  # {id: {"lt": float, "rt": float}}

@export var toward_direction: Vector2 = Vector2.RIGHT
@export var is_thrusting: bool = false
@export var is_player_firing: bool = false

const DEADZONE: float = 0.20
const TURN_SMOOTH: float = 0.25
const FIRE_THRESHOLD: float = 0.5
const AXIS_X_INVERT: float = 1.0
const AXIS_Y_INVERT: float = -1.0

var prev_fire_state: bool = false


func _ready() -> void:
	var did: int = Global.joy_id
	stick_cache[did] = Vector2.ZERO
	trigger_cache[did] = {"lt": 0.0, "rt": 0.0}


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		var did: int = event.device
		match event.axis:
			JOY_AXIS_LEFT_X:
				var prev: Vector2 = stick_cache.get(did, Vector2.ZERO)
				stick_cache[did] = Vector2(event.axis_value, prev.y)
			JOY_AXIS_LEFT_Y:
				var prev: Vector2 = stick_cache.get(did, Vector2.ZERO)
				stick_cache[did] = Vector2(prev.x, event.axis_value)
			JOY_AXIS_TRIGGER_LEFT:
				# Xbox: LT/RT 共轴模式
				trigger_cache[did]["lt"] = clampf(-event.axis_value, 0.0, 1.0)
				trigger_cache[did]["rt"] = clampf(event.axis_value, 0.0, 1.0)
			JOY_AXIS_TRIGGER_RIGHT:
				# 分轴模式
				trigger_cache[did]["rt"] = clampf(event.axis_value, 0.0, 1.0)
			_:
				pass


func _process(_delta: float) -> void:
	var did: int = Global.joy_id

	# === 方向输入 ===
	var raw: Vector2 = stick_cache.get(did, Vector2.ZERO)
	var stick: Vector2 = Vector2(raw.x * AXIS_X_INVERT, -raw.y * AXIS_Y_INVERT)

	if stick.length() < DEADZONE:
		stick = Vector2.ZERO
		stick_cache[did] = Vector2.ZERO

	if stick != Vector2.ZERO:
		var target: Vector2 = stick.normalized()
		toward_direction = toward_direction.lerp(target, TURN_SMOOTH)
		is_thrusting = true
	else:
		is_thrusting = false

	# === 触发器输入 ===
	var lt_val: float = trigger_cache[did]["lt"]
	var rt_val: float = trigger_cache[did]["rt"]

	# 若 RT 卡住高值，则逐帧衰减
	if rt_val > 0.05 and Input.get_joy_axis(did, JOY_AXIS_TRIGGER_RIGHT) == 0.0:
		rt_val = lerpf(rt_val, 0.0, 0.2)
		trigger_cache[did]["rt"] = rt_val

	var fire_now: bool = rt_val > FIRE_THRESHOLD

	# === 持续射击模式（松开立即停） ===
	is_player_firing = fire_now
