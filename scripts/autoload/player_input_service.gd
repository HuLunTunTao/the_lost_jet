extends Node

## 集中采集本机玩家输入，并为受控飞船写入统一的 ShipCommand。

const SLOT_ACTIONS: PackedStringArray = [
	"fire_slot_0",
	"fire_slot_1",
	"fire_slot_2",
	"fire_slot_3",
]

const DEADZONE: float = 0.20
const FIRE_THRESHOLD: float = 0.5
const RELEASE_THRESHOLD: float = 0.15

var stick_cache: Dictionary[int, Vector2] = {}
var trigger_cache: Dictionary[int, Dictionary] = {}


func _ready() -> void:
	_initialize_device(Global.joy_id)


func _input(event: InputEvent) -> void:
	if not (event is InputEventJoypadMotion):
		return
	var motion := event as InputEventJoypadMotion
	if motion.device != Global.joy_id:
		return
	_initialize_device(motion.device)
	var stick: Vector2 = stick_cache[motion.device]
	match motion.axis:
		JOY_AXIS_LEFT_X:
			stick.x = motion.axis_value
		JOY_AXIS_LEFT_Y:
			stick.y = motion.axis_value
		# 保留旧控制器驱动将 LT/RT 合并到同一轴的兼容处理。
		JOY_AXIS_TRIGGER_LEFT:
			trigger_cache[motion.device]["lt"] = clampf(-motion.axis_value, 0.0, 1.0)
			trigger_cache[motion.device]["rt"] = clampf(motion.axis_value, 0.0, 1.0)
		JOY_AXIS_TRIGGER_RIGHT:
			trigger_cache[motion.device]["rt"] = clampf(motion.axis_value, 0.0, 1.0)
	stick_cache[motion.device] = stick


func selected_stick_vector() -> Vector2:
	_initialize_device(Global.joy_id)
	var stick: Vector2 = stick_cache[Global.joy_id]
	if stick.length() < DEADZONE:
		stick_cache[Global.joy_id] = Vector2.ZERO
		return Vector2.ZERO
	return stick


func selected_trigger_firing() -> bool:
	_initialize_device(Global.joy_id)
	var trigger: float = trigger_cache[Global.joy_id]["rt"]
	if trigger > RELEASE_THRESHOLD and Input.get_joy_axis(Global.joy_id, JOY_AXIS_TRIGGER_RIGHT) == 0.0:
		trigger = lerpf(trigger, 0.0, 0.15)
		trigger_cache[Global.joy_id]["rt"] = trigger
	return trigger > FIRE_THRESHOLD


func _initialize_device(device_id: int) -> void:
	if not stick_cache.has(device_id):
		stick_cache[device_id] = Vector2.ZERO
	if not trigger_cache.has(device_id):
		trigger_cache[device_id] = {"lt": 0.0, "rt": 0.0}


func write_command(ship: Node2D, command: ShipCommand, allow_space_fire: bool = false) -> ShipCommand:
	var facing := Vector2.RIGHT
	if ship.has_method("facing_direction"):
		facing = ship.facing_direction()
	command.aim_direction = facing
	command.thrusting = false
	command.fire_slots.resize(4)
	command.fire_held.resize(4)
	command.fire_slots.fill(false)
	command.fire_held.fill(false)

	if not ship.get_window().has_focus():
		return command

	var to_mouse := ship.get_global_mouse_position() - ship.global_position
	if to_mouse.length_squared() > 0.0001:
		command.aim_direction = to_mouse.normalized()
	command.thrusting = Input.is_action_pressed("move_forward")
	for i in SLOT_ACTIONS.size():
		var action := SLOT_ACTIONS[i]
		command.fire_slots[i] = Input.is_action_just_pressed(action)
		command.fire_held[i] = Input.is_action_pressed(action)
	if allow_space_fire and Input.is_action_just_pressed("fire"):
		command.fire_slots[0] = true
	return command
