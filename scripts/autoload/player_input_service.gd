extends Node

## 用 GUIDE 采集键鼠和手柄输入，再为受控飞船写入 ShipCommand。

const STICK_DEADZONE: float = 0.22
const MOUSE_SWITCH_DISTANCE_SQUARED: float = 0.25
const THROTTLE_DEADZONE: float = 0.05
const FIRE_ACTIONS: Array[StringName] = [
	&"ship_fire_slot_0",
	&"ship_fire_slot_1",
	&"ship_fire_slot_2",
	&"ship_fire_slot_3",
]

var _gameplay_context: GUIDEMappingContext
var _actions: Dictionary[StringName, GUIDEAction] = {}
var _joy_inputs: Array[GUIDEInputJoyBase] = []
var _press_generations: Dictionary[StringName, int] = {}
var _seen_press_generations: Dictionary[int, Dictionary] = {}
var _mapped_joy_index: int = -1
var _last_mouse_position: Vector2 = Vector2.ZERO
var _has_mouse_position: bool = false
var _controller_aim_active: bool = false
var _controller_aim_direction: Vector2 = Vector2.RIGHT


func _ready() -> void:
	_build_gameplay_context()
	_last_mouse_position = _actions[&"aim_mouse"].value_axis_2d
	_has_mouse_position = true
	_refresh_selected_joy_index()
	GUIDE.enable_mapping_context(_gameplay_context)


func _process(_delta: float) -> void:
	_refresh_selected_joy_index()


func write_command(ship: Node2D, command: ShipCommand, allow_space_fire: bool = false) -> ShipCommand:
	command.thrusting = false
	command.fire_slots.resize(4)
	command.fire_held.resize(4)
	command.fire_slots.fill(false)
	command.fire_held.fill(false)
	if not ship.get_window().has_focus():
		_discard_pending_just_presses(ship)
		command.aim_direction = ship.facing_direction() if ship.has_method("facing_direction") else Vector2.RIGHT
		return command

	command.aim_direction = _current_aim_direction(ship)
	command.thrust_strength = throttle_strength()
	command.thrusting = command.thrust_strength > 0.0
	for i in FIRE_ACTIONS.size():
		var action := FIRE_ACTIONS[i]
		command.fire_slots[i] = _consume_just_pressed(ship, action)
		command.fire_held[i] = _actions[action].is_triggered()
	var space_just_pressed := _consume_just_pressed(ship, &"ship_fire_slot_0_space")
	if allow_space_fire and space_just_pressed:
		command.fire_slots[0] = true
	return command


func aim_stick_vector() -> Vector2:
	return _actions[&"aim_stick"].value_axis_2d


func is_throttle_active() -> bool:
	return throttle_strength() > 0.0


func throttle_strength() -> float:
	if _actions[&"throttle_mouse"].is_triggered():
		return 1.0
	var raw_strength := clampf(absf(_actions[&"throttle_joy"].value_axis_1d), 0.0, 1.0)
	if raw_strength <= THROTTLE_DEADZONE:
		return 0.0
	return (raw_strength - THROTTLE_DEADZONE) / (1.0 - THROTTLE_DEADZONE)


func fire_slot_zero_held() -> bool:
	return _actions[FIRE_ACTIONS[0]].is_triggered()


## 每个消费者各自记按键代数，炮台和飞船不会抢走对方的这一下。
func consume_fire_slot(consumer: Node2D, slot: int) -> bool:
	if consumer == null or slot < 0 or slot >= FIRE_ACTIONS.size():
		return false
	return _consume_just_pressed(consumer, FIRE_ACTIONS[slot])


func _current_aim_direction(ship: Node2D) -> Vector2:
	var mouse_position: Vector2 = _actions[&"aim_mouse"].value_axis_2d
	if _has_mouse_position and mouse_position.distance_squared_to(_last_mouse_position) > MOUSE_SWITCH_DISTANCE_SQUARED:
		_controller_aim_active = false
	_last_mouse_position = mouse_position
	_has_mouse_position = true

	var stick := aim_stick_vector()
	if stick.length() >= STICK_DEADZONE:
		_controller_aim_direction = stick.normalized()
		_controller_aim_active = true
	if _controller_aim_active:
		return _controller_aim_direction

	var viewport := ship.get_viewport()
	var mouse_global := viewport.get_canvas_transform().affine_inverse() * mouse_position
	var to_mouse := mouse_global - ship.global_position
	if to_mouse.length_squared() > 0.0001:
		return to_mouse.normalized()
	if ship.has_method("facing_direction"):
		return ship.facing_direction()
	return Vector2.RIGHT


func _build_gameplay_context() -> void:
	_gameplay_context = GUIDEMappingContext.new()
	_gameplay_context.display_name = "飞船控制"

	_add_action(&"aim_mouse", GUIDEAction.GUIDEActionValueType.AXIS_2D, [_mouse_position_input()])
	_add_action(&"aim_stick", GUIDEAction.GUIDEActionValueType.AXIS_2D, [_left_stick_input()])
	_add_action(&"throttle_mouse", GUIDEAction.GUIDEActionValueType.BOOL, [_mouse_button_input(MOUSE_BUTTON_LEFT)])
	_add_action(&"throttle_joy", GUIDEAction.GUIDEActionValueType.AXIS_1D, [_left_trigger_input()])

	var keyboard_keys: Array[Key] = [KEY_Q, KEY_W, KEY_E, KEY_R]
	var joy_buttons: Array[JoyButton] = [JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_A, JOY_BUTTON_B]
	for i in FIRE_ACTIONS.size():
		var inputs: Array[GUIDEInput] = [_key_input(keyboard_keys[i]), _joy_button_input(joy_buttons[i])]
		if i == 3:
			inputs.append(_key_input(KEY_B))
		_add_action(FIRE_ACTIONS[i], GUIDEAction.GUIDEActionValueType.BOOL, inputs, true)

	# LocalPlayerPilot 原先额外支持空格开 slot 0；独立 action 保留单机/联机差异。
	_add_action(&"ship_fire_slot_0_space", GUIDEAction.GUIDEActionValueType.BOOL, [_key_input(KEY_SPACE)], true)


func _add_action(action_name: StringName, value_type: GUIDEAction.GUIDEActionValueType, inputs: Array, track_just_pressed: bool = false) -> void:
	var action := GUIDEAction.new()
	action.name = action_name
	action.action_value_type = value_type
	action.is_remappable = true
	action.display_name = String(action_name)
	action.display_category = "飞船"
	_actions[action_name] = action
	if track_just_pressed:
		_press_generations[action_name] = 0
		action.just_triggered.connect(_record_just_pressed.bind(action_name))

	var action_mapping := GUIDEActionMapping.new()
	action_mapping.action = action
	for untyped_input in inputs:
		var input := untyped_input as GUIDEInput
		var input_mapping := GUIDEInputMapping.new()
		input_mapping.input = input
		input_mapping.is_remappable = true
		action_mapping.input_mappings.append(input_mapping)
	_gameplay_context.mappings.append(action_mapping)


func _record_just_pressed(action_name: StringName) -> void:
	_press_generations[action_name] = int(_press_generations.get(action_name, 0)) + 1


func _consume_just_pressed(ship: Node2D, action_name: StringName) -> bool:
	var seen := _press_cursor_for(ship)
	var generation := int(_press_generations.get(action_name, 0))
	var was_pressed := generation > int(seen.get(action_name, 0))
	seen[action_name] = generation
	return was_pressed


func _discard_pending_just_presses(ship: Node2D) -> void:
	var seen := _press_cursor_for(ship)
	for action_name in _press_generations:
		seen[action_name] = _press_generations[action_name]


func _press_cursor_for(ship: Node2D) -> Dictionary:
	var ship_id := ship.get_instance_id()
	if not _seen_press_generations.has(ship_id):
		_seen_press_generations[ship_id] = {}
		ship.tree_exiting.connect(_forget_press_consumer.bind(ship_id), CONNECT_ONE_SHOT)
	return _seen_press_generations[ship_id]


func _forget_press_consumer(ship_id: int) -> void:
	_seen_press_generations.erase(ship_id)


func _mouse_position_input() -> GUIDEInputMousePosition:
	return GUIDEInputMousePosition.new()


func _mouse_button_input(button: MouseButton) -> GUIDEInputMouseButton:
	var input := GUIDEInputMouseButton.new()
	input.button = button
	return input


func _key_input(key: Key) -> GUIDEInputKey:
	var input := GUIDEInputKey.new()
	input.key = key
	return input


func _joy_button_input(button: JoyButton) -> GUIDEInputJoyButton:
	var input := GUIDEInputJoyButton.new()
	input.button = button
	_joy_inputs.append(input)
	return input


func _left_stick_input() -> GUIDEInputJoyAxis2D:
	var input := GUIDEInputJoyAxis2D.new()
	input.x = JOY_AXIS_LEFT_X
	input.y = JOY_AXIS_LEFT_Y
	_joy_inputs.append(input)
	return input


func _left_trigger_input() -> GUIDEInputJoyAxis1D:
	var input := GUIDEInputJoyAxis1D.new()
	input.axis = JOY_AXIS_TRIGGER_LEFT
	_joy_inputs.append(input)
	return input


func _refresh_selected_joy_index() -> void:
	var connected_joys := Input.get_connected_joypads()
	var selected_index := connected_joys.find(Global.joy_id)
	if selected_index < 0:
		# 使用连接数作为无效索引，避免 GUIDE 的 -1“任意手柄”默认值。
		selected_index = connected_joys.size()
	if selected_index == _mapped_joy_index:
		return

	_mapped_joy_index = selected_index
	for input in _joy_inputs:
		input.joy_index = _mapped_joy_index
	if _gameplay_context and GUIDE.is_mapping_context_enabled(_gameplay_context):
		GUIDE.disable_mapping_context(_gameplay_context)
		GUIDE.enable_mapping_context(_gameplay_context)
