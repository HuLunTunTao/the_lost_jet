class_name NpcPilot
extends Pilot

## 空闲 NPC：不推进、不开火、不改朝向。
func poll_command(ship: Node2D) -> ShipCommand:
	if ship.has_method("facing_direction"):
		command.aim_direction = ship.facing_direction()
	else:
		command.aim_direction = Vector2.RIGHT
	command.thrusting = false
	for i in 4:
		command.fire_slots[i] = false
	return command
