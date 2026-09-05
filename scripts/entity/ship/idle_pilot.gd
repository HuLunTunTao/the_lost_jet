class_name IdlePilot
extends Pilot

## 空闲驾驶员：不推进、不开火、不改朝向。无 npc_profile 的船沿用此桩。
func poll_command(ship: Node2D) -> ShipCommand:
	if ship.has_method("facing_direction"):
		command.aim_direction = ship.facing_direction()
	else:
		command.aim_direction = Vector2.RIGHT
	command.thrusting = false
	for i in 4:
		command.fire_slots[i] = false
		command.fire_held[i] = false
	return command
