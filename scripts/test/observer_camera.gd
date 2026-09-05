class_name ObserverCamera
extends Camera2D

## 调试观测者：不跟船、不写 ShipCommand。滚轮平滑缩放，方向键平移，连按加速。

const ARROWS: Array[Key] = [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]
const DIR_OF: Dictionary = {
	KEY_LEFT: Vector2.LEFT,
	KEY_RIGHT: Vector2.RIGHT,
	KEY_UP: Vector2.UP,
	KEY_DOWN: Vector2.DOWN,
}

@export var move_speed: float = 520.0
@export var sprint_multiplier: float = 2.6
@export var double_tap_ms: int = 280
@export var zoom_step: float = 1.14
@export var zoom_min: float = 0.18
@export var zoom_max: float = 2.8
@export var zoom_smooth: float = 10.0

var _target_zoom: float = 0.5
var _last_press_ms: Dictionary = {}
var _sprint: Dictionary = {}


func _ready() -> void:
	_target_zoom = clampf(zoom.x, zoom_min, zoom_max)
	zoom = Vector2(_target_zoom, _target_zoom)
	make_current()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
			_nudge_zoom(true)
			get_viewport().set_input_as_handled()
		elif mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_nudge_zoom(false)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed:
		var key := event as InputEventKey
		if _is_zoom_in_key(key):
			_nudge_zoom(true)
			get_viewport().set_input_as_handled()
		elif _is_zoom_out_key(key):
			_nudge_zoom(false)
			get_viewport().set_input_as_handled()


func _nudge_zoom(zoom_in: bool) -> void:
	if zoom_in:
		_target_zoom = clampf(_target_zoom * zoom_step, zoom_min, zoom_max)
	else:
		_target_zoom = clampf(_target_zoom / zoom_step, zoom_min, zoom_max)


func _is_zoom_in_key(key: InputEventKey) -> bool:
	return key.keycode == KEY_EQUAL or key.keycode == KEY_PLUS or key.keycode == KEY_KP_ADD


func _is_zoom_out_key(key: InputEventKey) -> bool:
	return key.keycode == KEY_MINUS or key.keycode == KEY_KP_SUBTRACT


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if key.echo or not ARROWS.has(key.keycode):
		return
	if key.pressed:
		var now := Time.get_ticks_msec()
		var prev: int = int(_last_press_ms.get(key.keycode, -99999))
		if now - prev <= double_tap_ms:
			_sprint[key.keycode] = true
		_last_press_ms[key.keycode] = now
	else:
		_sprint[key.keycode] = false
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	var z := lerpf(zoom.x, _target_zoom, 1.0 - exp(-zoom_smooth * delta))
	zoom = Vector2(z, z)
	var motion := Vector2.ZERO
	var sprinting := false
	for key in ARROWS:
		if not Input.is_physical_key_pressed(key):
			_sprint[key] = false
			continue
		motion += DIR_OF[key]
		if _sprint.get(key, false):
			sprinting = true
	if motion == Vector2.ZERO:
		return
	var speed := move_speed * (sprint_multiplier if sprinting else 1.0)
	# 世界速度随缩放加大，拉远时扫图不会变肉。
	global_position += motion.normalized() * (speed / maxf(z, 0.05)) * delta
