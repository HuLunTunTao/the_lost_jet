class_name InputPrompt
extends RefCounted

## 槽位提示跟最近一次输入设备走：键盘显示 QWER，手柄显示 XYAB。

enum Device { KEYBOARD, JOY }

const SLOT_ACTIONS: PackedStringArray = [
	"fire_slot_0",
	"fire_slot_1",
	"fire_slot_2",
	"fire_slot_3",
]
const JOY_SLOT_LABELS: PackedStringArray = ["X", "Y", "A", "B"]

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
	if last_device == Device.JOY:
		return JOY_SLOT_LABELS[index]
	var action := SLOT_ACTIONS[index]
	if not InputMap.has_action(action):
		return "?"
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key := event as InputEventKey
			var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
			var text := OS.get_keycode_string(code)
			if not text.is_empty():
				return text
	return "?"
