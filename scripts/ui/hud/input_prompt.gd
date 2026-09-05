class_name InputPrompt
extends RefCounted

## 槽位提示跟最近一次输入走：键鼠读按键，手柄读肩键/扳机。

enum Device { KEYBOARD, JOY }

const SLOT_ACTIONS: PackedStringArray = [
	"fire_slot_0",
	"fire_slot_1",
	"fire_slot_2",
	"fire_slot_3",
]

static var last_device: Device = Device.KEYBOARD


static func note(event: InputEvent) -> void:
	if event == null:
		return
	if event is InputEventKey and event.is_pressed():
		last_device = Device.KEYBOARD
	elif event is InputEventJoypadButton and event.is_pressed():
		last_device = Device.JOY
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) >= 0.5:
		last_device = Device.JOY


static func slot_label(index: int) -> String:
	if index < 0 or index >= SLOT_ACTIONS.size():
		return "?"
	var action := SLOT_ACTIONS[index]
	if not InputMap.has_action(action):
		return "?"
	for event in InputMap.action_get_events(action):
		if last_device == Device.KEYBOARD and event is InputEventKey:
			var key := event as InputEventKey
			var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
			var text := OS.get_keycode_string(code)
			if not text.is_empty():
				return text
		elif last_device == Device.JOY:
			var joy := _joy_label(event)
			if not joy.is_empty():
				return joy
	return "?"


static func _joy_label(event: InputEvent) -> String:
	if event is InputEventJoypadButton:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER:
				return "LB"
			JOY_BUTTON_RIGHT_SHOULDER:
				return "RB"
			_:
				return ""
	if event is InputEventJoypadMotion:
		match (event as InputEventJoypadMotion).axis:
			JOY_AXIS_TRIGGER_LEFT:
				return "LT"
			JOY_AXIS_TRIGGER_RIGHT:
				return "RT"
			_:
				return ""
	return ""
