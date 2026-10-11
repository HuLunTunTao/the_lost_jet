class_name PlayerMousePilot
extends Pilot

## 招新模式可持续发射主炮；输入仍统一从 PlayerInputService 写入 ShipCommand。
var auto_fire_slot_zero: bool = false

func poll_command(ship: Node2D) -> ShipCommand:
	PlayerInputService.write_command(ship, command)
	if auto_fire_slot_zero and ship.get_window().has_focus():
		command.fire_slots[0] = true
	return command
